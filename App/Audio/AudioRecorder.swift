import AVFoundation
import Foundation
import Observation
import OpenInkCore
import UIKit

/// Where a part's audio comes from: the microphone, or (in debug checks) a
/// synthetic tone, since a permission prompt can't be answered from a console.
@MainActor
protocol RecordingSink: AnyObject {
    /// Starts writing; false if it couldn't.
    func record() throws -> Bool
    /// Seconds written so far.
    var currentTime: TimeInterval { get }
    func stop()
}

/// The microphone, through `AVAudioRecorder`, writing PCM into a CAF file.
@MainActor
final class MicrophoneSink: RecordingSink {
    private let recorder: AVAudioRecorder

    init(url: URL) throws {
        recorder = try AVAudioRecorder(url: url, settings: PendingRecordings.pcmSettings)
    }

    func record() throws -> Bool {
        try AudioRecorder.activateSession()
        return recorder.record()
    }

    var currentTime: TimeInterval { recorder.currentTime }
    func stop() { recorder.stop() }
}

/// Records audio for a note (decision 0031). Each part is written to a
/// pending file outside the note (`PendingRecordings`), so a part survives
/// the app being terminated; when it ends it is encoded to AAC and added to
/// the note. Pausing ends the part and resuming starts a new one, so each
/// part's audio time matches the clock and the ink drawn meanwhile. A phone
/// call, Siri, another app taking the audio or the microphone going away
/// (headphones unplugged) pauses the same way.
@Observable @MainActor
final class AudioRecorder {
    enum State: Equatable { case idle, recording, paused }

    private(set) var state: State = .idle
    /// Seconds recorded in this session, across pauses.
    private(set) var elapsed: TimeInterval = 0
    /// The last pause came from the system (a call, Siri, a route change).
    private(set) var wasInterrupted = false
    /// Shown when recording couldn't start (no permission, no microphone).
    var problem: String?

    /// The note new parts belong to.
    @ObservationIgnored var noteID: UUID?
    /// Called with each finished part (its pending id and start).
    @ObservationIgnored var onFinish: (PendingRecording) -> Void = { _ in }
    /// Makes the sink for a part writing to a URL; the microphone unless a debug check swaps it.
    @ObservationIgnored var makeSink: (URL) throws -> any RecordingSink = { try MicrophoneSink(url: $0) }
    /// Free bytes on the device (a debug check injects a value).
    @ObservationIgnored var freeSpace: () -> Int64? = { AudioRecorder.availableBytes() }
    /// Recording PCM takes about 230 MB an hour before it is encoded: stop
    /// with room to spare for the encoded copy and the rest of the app.
    static let minimumFreeBytes: Int64 = 500_000_000

    static func availableBytes() -> Int64? {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private var hasRoom: Bool { (freeSpace() ?? .max) >= Self.minimumFreeBytes }

    /// Whether recording goes on in the background (a debug check injects a value).
    @ObservationIgnored var keepsRecordingInBackground: () -> Bool = { AppSettings.shared.keepRecordingWhenLocked }

    /// Marks pending parts as written by a debug run.
    @ObservationIgnored var debugParts = false

    @ObservationIgnored private var sink: (any RecordingSink)?
    @ObservationIgnored private var part: PendingRecording?
    /// The pending part being written now.
    var currentPartID: UUID? { part?.id }
    @ObservationIgnored private var recordedBefore: TimeInterval = 0
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated { if began { self?.interrupt() } }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.interrupt() }
            }
        })
        // With "keep recording when locked" off, leaving the foreground pauses like an interruption.
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self, !self.keepsRecordingInBackground() { self.interrupt() }
            }
        })
    }

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Asks for the microphone if needed, then starts a new session.
    func start() async {
        guard state == .idle else { return }
        guard await Self.microphoneAllowed() else {
            problem = String(localized: "마이크 접근이 허용되지 않았습니다. 설정 앱에서 OpenInk의 마이크 접근을 켜 주세요.")
            return
        }
        startSession()
    }

    /// Starts recording without asking for the microphone (the sink decides).
    func startSession() {
        guard state == .idle else { return }
        // A refused start (no room, no microphone) leaves the last session's time shown.
        let previous = (recordedBefore, elapsed, wasInterrupted)
        recordedBefore = 0
        elapsed = 0
        wasInterrupted = false
        beginPart()
        if state == .idle { (recordedBefore, elapsed, wasInterrupted) = previous }
    }

    func pause() {
        guard state == .recording else { return }
        finishPart()
        state = .paused
        wasInterrupted = false
    }

    func resume() {
        guard state == .paused else { return }
        wasInterrupted = false
        beginPart()
    }

    func stop() {
        if state == .recording { finishPart() }
        state = .idle
        wasInterrupted = false
        ticker?.cancel()
        ticker = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The system took the audio away: keep what was recorded and wait for resume.
    private func interrupt() {
        guard state == .recording else { return }
        finishPart()
        state = .paused
        wasInterrupted = true
    }

    #if DEBUG
    /// Forgets the part being written as if the app had been terminated:
    /// it stays pending, nothing is added (debug checks).
    func debugAbandon() -> PendingRecording? {
        guard let part, let sink else { return nil }
        sink.stop()
        self.sink = nil
        self.part = nil
        PendingRecordings.recording.remove(part.id)
        ticker?.cancel()
        ticker = nil
        state = .idle
        wasInterrupted = false
        return part
    }
    #endif

    private static func microphoneAllowed() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    /// Recording goes on with the screen locked: the session plays and
    /// records, and the app declares the `audio` background mode.
    static func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
    }

    private func beginPart() {
        guard let noteID else { return }
        guard hasRoom else {
            problem = String(localized: "저장 공간이 부족해 녹음할 수 없습니다. 500MB 이상 비워 주세요.")
            return
        }
        let pending = PendingRecording(id: UUID(), noteID: noteID, start: Date(), debugOrphan: debugParts ? true : nil)
        do {
            let url = try PendingRecordings.begin(pending)
            let sink = try makeSink(url)
            guard try sink.record() else { throw CocoaError(.fileWriteUnknown) }
            self.sink = sink
            part = pending
            PendingRecordings.recording.insert(pending.id)
            state = .recording
            startTicking()
        } catch {
            PendingRecordings.remove(pending.id)
            problem = String(localized: "녹음을 시작할 수 없습니다.") + " " + error.localizedDescription
            state = recordedBefore > 0 ? .paused : .idle
        }
    }

    private func finishPart() {
        guard let sink, let part else { return }
        let reported = sink.currentTime
        sink.stop()
        self.sink = nil
        self.part = nil
        PendingRecordings.recording.remove(part.id)
        // After an interruption the system has already paused the recorder
        // and may report 0: the file says how much was recorded.
        let layout = try? PendingRecordings.readLayout(PendingRecordings.audioURL(part.id))
        let written = layout.map { Double($0.frames) / $0.rate } ?? 0
        recordedBefore += max(reported, written)
        elapsed = recordedBefore
        // Only a part without any audio is dropped.
        guard written > 0 else {
            PendingRecordings.remove(part.id)
            return
        }
        onFinish(part)
    }

    private func startTicking() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                guard let self else { return }
                if let sink = self.sink { self.elapsed = self.recordedBefore + sink.currentTime }
                // Once a second: stop cleanly before the disk fills up.
                ticks += 1
                if ticks % 4 == 0, self.state == .recording, !self.hasRoom {
                    self.stop()
                    self.problem = String(localized: "저장 공간이 부족해 녹음을 멈췄습니다. 그때까지 녹음된 부분은 노트에 저장됩니다.")
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}

/// "1:05" or "1:02:03".
func formatDuration(_ seconds: TimeInterval) -> String {
    let total = max(Int(seconds.rounded(.down)), 0)
    let h = total / 3600, m = total / 60 % 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
