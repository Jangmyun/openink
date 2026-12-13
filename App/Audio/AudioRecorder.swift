import AVFoundation
import Foundation
import Observation
import OpenInkCore

/// Records audio for a note (decision 0031): AAC, mono, ~64 kbit/s, into a
/// temporary file that becomes a note attachment when a part ends. Pausing
/// ends the part and resuming starts a new one, so each part's audio time
/// matches the clock and the ink drawn meanwhile.
@Observable @MainActor
final class AudioRecorder {
    enum State: Equatable { case idle, recording, paused }

    private(set) var state: State = .idle
    /// Seconds recorded in this session, across pauses.
    private(set) var elapsed: TimeInterval = 0
    /// Shown when recording couldn't start (no permission, no microphone).
    var problem: String?

    /// Called with each finished part and its temporary audio file.
    @ObservationIgnored var onFinish: (Recording, URL) -> Void = { _, _ in }

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var part: (id: UUID, start: Date, url: URL)?
    @ObservationIgnored private var recordedBefore: TimeInterval = 0
    @ObservationIgnored private var ticker: Task<Void, Never>?

    static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 44_100,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 64_000,
        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
    ]

    /// Asks for the microphone if needed, then starts a new session.
    func start() async {
        guard state == .idle else { return }
        recordedBefore = 0
        elapsed = 0
        guard await Self.microphoneAllowed() else {
            problem = String(localized: "마이크 접근이 허용되지 않았습니다. 설정 앱에서 OpenInk의 마이크 접근을 켜 주세요.")
            return
        }
        beginPart()
    }

    func pause() {
        guard state == .recording else { return }
        finishPart()
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        beginPart()
    }

    func stop() {
        if state == .recording { finishPart() }
        state = .idle
        ticker?.cancel()
        ticker = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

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
        let id = UUID()
        let url = URL.temporaryDirectory.appending(path: Recording.fileNames(for: id).audio)
        do {
            try Self.activateSession()
            let recorder = try AVAudioRecorder(url: url, settings: Self.settings)
            guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
            self.recorder = recorder
            part = (id, Date(), url)
            state = .recording
            startTicking()
        } catch {
            problem = String(localized: "녹음을 시작할 수 없습니다.") + " " + error.localizedDescription
            state = .idle
        }
    }

    private func finishPart() {
        guard let recorder, let part else { return }
        let duration = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        self.part = nil
        recordedBefore += duration
        elapsed = recordedBefore
        // A tap on record then stop right away leaves nothing worth keeping.
        guard duration >= 0.5 else {
            try? FileManager.default.removeItem(at: part.url)
            return
        }
        let names = Recording.fileNames(for: part.id)
        onFinish(Recording(id: part.id, file: names.audio, start: part.start, duration: duration), part.url)
    }

    private func startTicking() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let recorder = self.recorder { self.elapsed = self.recordedBefore + recorder.currentTime }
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
