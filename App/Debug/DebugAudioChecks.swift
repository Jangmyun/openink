#if DEBUG
import AVFoundation
import OpenInkCore
import PencilKit
import UIKit

/// A synthetic microphone: writes a tone into the pending CAF, in the same
/// format the microphone uses, as time passes.
@MainActor
final class ToneSink: RecordingSink {
    private var file: AVAudioFile?
    private var started: Date?
    private var frames: AVAudioFramePosition = 0
    private var ticker: Task<Void, Never>?
    private let rate = PendingRecordings.sampleRate

    init(url: URL) throws {
        file = try AVAudioFile(forWriting: url, settings: PendingRecordings.pcmSettings, commonFormat: .pcmFormatInt16, interleaved: true)
    }

    func record() throws -> Bool {
        started = Date()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                self?.catchUp()
            }
        }
        return true
    }

    var currentTime: TimeInterval { Double(frames) / rate }

    /// Writes `seconds` of tone at once (for checks that don't wait).
    func write(seconds: Double) {
        append(AVAudioFrameCount(seconds * rate))
    }

    private func catchUp() {
        guard let started else { return }
        let due = AVAudioFramePosition(Date().timeIntervalSince(started) * rate)
        if due > frames { append(AVAudioFrameCount(due - frames)) }
    }

    private func append(_ count: AVAudioFrameCount) {
        guard let file, count > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else { return }
        buffer.frameLength = count
        let samples = buffer.int16ChannelData![0]
        for i in 0..<Int(count) {
            let t = Double(frames + AVAudioFramePosition(i)) / rate
            samples[i] = Int16(9_000 * sin(2 * .pi * 440 * t))
        }
        try? file.write(from: buffer)
        frames += AVAudioFramePosition(count)
    }

    func stop() {
        catchUp()
        ticker?.cancel()
        ticker = nil
        file?.close()
        file = nil
    }
}

/// Checks for recording robustness (decision 0031): interruptions, route
/// changes, termination mid-recording and overlay cost on a dense note.
extension DebugAudio {
    static func selfTest() async {
        await selfTestRecovery()
        await selfTestCore()
    }

    /// A pending part's CAF cut off mid-recording (never closed, a stray
    /// byte at the end) still encodes up to its last whole sample.
    static func selfTestRecovery() async {
        let id = UUID()
        let caf = URL.temporaryDirectory.appending(path: "selftest-\(id.uuidString).caf")
        let cut = URL.temporaryDirectory.appending(path: "selftest-\(id.uuidString)-cut.caf")
        let m4a = URL.temporaryDirectory.appending(path: "selftest-\(id.uuidString).m4a")
        defer { for url in [caf, cut, m4a] { try? FileManager.default.removeItem(at: url) } }
        do {
            let sink = try ToneSink(url: caf)
            sink.write(seconds: 2)
            sink.stop()
            let full = try Data(contentsOf: caf)
            let layout = try PendingRecordings.readLayout(caf)
            let keep = Int(layout.dataOffset) + Int(Double(layout.frames) * 0.6) * layout.bytesPerFrame + 1
            try full.prefix(keep).write(to: cut)
            let complete = try PendingRecordings.encode(caf, to: m4a)
            let recovered = try PendingRecordings.encode(cut, to: m4a)
            let playable = (try? AVAudioPlayer(contentsOf: m4a))?.duration ?? 0
            let ok = abs(complete - 2) < 0.01 && abs(recovered - 1.2) < 0.01 && abs(playable - 1.2) < 0.1
            print("[OpenInk] selftest audio recovery \(ok ? "PASS" : "FAIL"): complete \(String(format: "%.2f", complete)) s, "
                  + "cut off \(String(format: "%.2f", recovered)) s, playable \(String(format: "%.2f", playable)) s")
        } catch {
            print("[OpenInk] selftest audio recovery FAIL: \(error)")
        }
    }

    private static func post(interruption: Bool) {
        if interruption {
            NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        } else {
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
                                            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        }
    }

    static func waitFor(_ condition: () -> Bool, seconds: Double = 5) async {
        for _ in 0..<Int(seconds * 20) where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private static func useTone(_ audio: NoteAudio) {
        audio.recorder.makeSink = { try ToneSink(url: $0) }
        audio.recorder.debugParts = true
        audio.autoTranscribe = false
    }

    private static func f(_ value: Double) -> String { String(format: "%.2f", value) }

    /// `-debugUI audioInterrupt`: records a synthetic tone, then posts an
    /// interruption and later a route change (headphones gone); each must
    /// end the part, add it to the note and leave the recorder paused with
    /// the elapsed time right. Playback must pause on both too.
    static func runInterruptions(document: NoteDocument, audio: NoteAudio) async {
        try? await Task.sleep(for: .milliseconds(1500))
        useTone(audio)
        var problems: [String] = []
        let before = document.recordings.count
        audio.recorder.startSession()
        try? await Task.sleep(for: .milliseconds(1500))
        post(interruption: true)
        let first = (state: audio.recorder.state, interrupted: audio.recorder.wasInterrupted, elapsed: audio.recorder.elapsed)
        await waitFor { document.recordings.count == before + 1 }
        if first.state != .paused || !first.interrupted || abs(first.elapsed - 1.5) > 0.3 { problems.append("interruption \(first)") }
        if document.recordings.count != before + 1 { problems.append("part 1 not added") }
        audio.recorder.resume()
        try? await Task.sleep(for: .milliseconds(1000))
        post(interruption: false)
        let second = (state: audio.recorder.state, interrupted: audio.recorder.wasInterrupted, elapsed: audio.recorder.elapsed)
        await waitFor { document.recordings.count == before + 2 }
        audio.recorder.stop()
        if second.state != .paused || !second.interrupted || abs(second.elapsed - 2.5) > 0.4 { problems.append("route change \(second)") }
        let parts = Array(document.recordings.suffix(2))
        let total = parts.reduce(0) { $0 + $1.duration }
        if parts.count != 2 || abs(total - second.elapsed) > 0.25 { problems.append("parts \(parts.map(\.duration)) vs elapsed \(second.elapsed)") }
        let pending = PendingRecordings.all().filter { $0.noteID == document.note.id }.count
        if pending != 0 { problems.append("\(pending) still pending") }

        // Playback pauses on both.
        var paused: [Bool] = []
        if let last = parts.last {
            audio.showsPanel = true
            audio.select(last.id)
            for interruption in [true, false] {
                audio.seek(to: 0)
                audio.play()
                try? await Task.sleep(for: .milliseconds(300))
                let wasPlaying = audio.isPlaying
                post(interruption: interruption)
                paused.append(wasPlaying && !audio.isPlaying)
            }
        }
        if paused != [true, true] { problems.append("playback paused \(paused)") }
        print("[OpenInk] audio interrupt \(problems.isEmpty ? "PASS" : "FAIL"): interruption → \(first.state) elapsed \(f(first.elapsed)), "
              + "route change → \(second.state) elapsed \(f(second.elapsed)), parts \(parts.map { f($0.duration) }), playback paused \(paused)"
              + (problems.isEmpty ? "" : " — " + problems.joined(separator: "; ")))
    }

    /// `-debugUI audioCrash`: records a synthetic tone for 2.5 s and
    /// terminates the app mid-recording. Run `audioRecover` next.
    static func runCrash(document: NoteDocument, audio: NoteAudio) async {
        try? await Task.sleep(for: .milliseconds(1500))
        useTone(audio)
        audio.recorder.startSession()
        try? await Task.sleep(for: .milliseconds(2500))
        print("[OpenInk] audio crash: recorded \(f(audio.recorder.elapsed)) s, part \(audio.recorder.currentPartID?.uuidString ?? "-"), terminating")
        exit(0)
    }

    /// `-debugUI audioRecover`: adds the parts a terminated debug run left
    /// pending to the open note and checks they play and save as format 8.
    static func runRecover(document: NoteDocument, audio: NoteAudio, store: NoteStore) async {
        try? await Task.sleep(for: .milliseconds(1500))
        audio.autoTranscribe = false
        let orphans = PendingRecordings.all().filter { $0.debugOrphan == true }
        guard !orphans.isEmpty else {
            print("[OpenInk] audio recover FAIL: nothing pending (run -debugUI audioCrash first)")
            return
        }
        // Sample libraries get new ids each launch: give the parts to this note.
        for var pending in orphans {
            pending.noteID = document.note.id
            _ = try? PendingRecordings.begin(pending)
        }
        let recovered = await audio.recoverPending()
        document.saveNow()
        await document.waitForWrites()
        let loaded = try? store.load(document.note.id)
        let durations = recovered.map(\.duration)
        let playable = recovered.map { (try? AVAudioPlayer(contentsOf: document.recordingURL($0)))?.duration ?? 0 }
        let ids = Set(orphans.map(\.id))
        let left = PendingRecordings.all().filter { ids.contains($0.id) }.count
        let saved = loaded?.recordings.filter { ids.contains($0.id) }.count ?? 0
        let ok = recovered.count == orphans.count && durations.allSatisfy { $0 > 1.5 && $0 < 3.5 }
            && zip(durations, playable).allSatisfy { abs($0 - $1) < 0.15 } && loaded?.formatVersion == 8 && left == 0 && saved == orphans.count
        print("[OpenInk] audio recover \(ok ? "PASS" : "FAIL"): \(recovered.count)/\(orphans.count) recovered, durations \(durations.map(f)) s, "
              + "playable \(playable.map(f)) s, saved \(saved), format \(loaded?.formatVersion ?? 0), left pending \(left)")
    }

    /// `-debugUI audioOverlay` (with `-debugStress <count> -debugOpen "스트레스 <count>"`):
    /// dates the stress strokes across a 30 s synthetic recording, then
    /// measures panning without and with playback, and the overlay's work.
    static func runOverlay(document: NoteDocument, audio: NoteAudio, tools: ToolController) async {
        try? await Task.sleep(for: .milliseconds(2500))
        guard let canvas = tools.canvas else { return }
        audio.autoTranscribe = false
        let id = UUID()
        let url = URL.temporaryDirectory.appending(path: Recording.fileNames(for: id).audio)
        guard let duration = try? tone(to: url, seconds: 30) else { return }
        let start = Date().addingTimeInterval(-600)
        let strokes = canvas.drawing.strokes
        let count = strokes.count
        var dated: [PKStroke] = []
        dated.reserveCapacity(count)
        for (index, stroke) in strokes.enumerated() {
            let date = start.addingTimeInterval(duration * Double(index) / Double(max(count, 1)))
            let path = PKStrokePath(controlPoints: Array(stroke.path), creationDate: date)
            dated.append(PKStroke(ink: stroke.ink, path: path, transform: stroke.transform, mask: stroke.mask))
        }
        canvas.drawing = PKDrawing(strokes: dated)
        try? document.addRecording(Recording(id: id, file: Recording.fileNames(for: id).audio, start: start, duration: duration), audio: url)
        try? await Task.sleep(for: .milliseconds(500))
        let origin = canvas.contentOffset

        func pan() async -> String {
            let recorder = FrameRecorder()
            canvas.contentOffset = origin
            recorder.start()
            for step in 0..<180 {
                canvas.contentOffset = CGPoint(x: origin.x, y: origin.y + CGFloat(step) * 10)
                try? await Task.sleep(for: .milliseconds(16))
            }
            return recorder.stop()
        }
        let baseline = await pan()
        audio.showsPanel = true
        audio.select(id)
        audio.seek(to: duration / 3)
        try? await Task.sleep(for: .milliseconds(300))
        let layer = (canvas.superview as? CanvasContainerView)?.audioLayer
        layer?.renderTimes = []
        audio.syncTimes = []
        audio.play()
        let playing = await pan()
        audio.pause()
        func stats(_ values: [Double]) -> String {
            guard !values.isEmpty else { return "none" }
            return String(format: "avg %.1f max %.1f ms ×%d", values.reduce(0, +) / Double(values.count), values.max() ?? 0, values.count)
        }
        print("[OpenInk] audio overlay: \(count) strokes; pan without playback \(baseline); while playing \(playing)")
        print("[OpenInk] audio overlay work: sync \(stats(audio.syncTimes)), render \(stats(layer?.renderTimes ?? []))")
    }
}
#endif
