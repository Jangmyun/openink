#if DEBUG
import AVFoundation
import OpenInkCore
import os
import PencilKit
import Speech
import UIKit

/// `-debugUI audioSync` / `audioPanel` and the self test's recording checks
/// (decision 0031). A synthetic recording (spoken by the speech synthesizer,
/// or a tone if that yields nothing) stands in for the microphone, whose
/// permission prompt can't be answered from a console. Use with
/// `-sampleLibrary` (a throwaway library).
@MainActor
enum DebugAudio {
    static let script = "오늘은 행렬식을 배웁니다. 행렬식은 정사각 행렬에서만 정의됩니다."

    /// Writes a spoken `script` (or a tone) to an AAC file at `url`; returns its length in seconds.
    static func makeAudio(at url: URL, speech: Bool = true) async -> TimeInterval {
        if speech {
            let spoken = await synthesize(script, to: url)
            if spoken > 0.5 { return spoken }
        }
        return (try? tone(to: url)) ?? 0
    }

    private nonisolated static func aacSettings(sampleRate: Double) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000]
    }

    /// Two seconds of 440 Hz then four of 660 Hz.
    nonisolated static func tone(to url: URL, seconds: Double = 6) throws -> TimeInterval {
        try? FileManager.default.removeItem(at: url)
        let rate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: aacSettings(sampleRate: rate),
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = AVAudioFrameCount(rate * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            samples[i] = Float(0.3 * sin(2 * .pi * (t < 2 ? 440 : 660) * t))
        }
        try file.write(from: buffer)
        return seconds
    }

    /// Speaks `text` in Korean into an AAC file. Returns 0 if nothing came out.
    private nonisolated static func synthesize(_ text: String, to url: URL) async -> TimeInterval {
        try? FileManager.default.removeItem(at: url)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "ko-KR")
        let synthesizer = AVSpeechSynthesizer()
        let state = OSAllocatedUnfairLock<(frames: Double, rate: Double, done: Bool)>(initialState: (0, 0, false))
        // The callback runs on the synthesizer's queue; the file is only touched there.
        nonisolated(unsafe) var file: AVAudioFile?
        let finished: Bool = await withCheckedContinuation { continuation in
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    file = nil   // closes it
                    let first = state.withLock { s in defer { s.done = true }; return !s.done }
                    if first { continuation.resume(returning: true) }
                    return
                }
                if file == nil {
                    file = try? AVAudioFile(forWriting: url, settings: aacSettings(sampleRate: pcm.format.sampleRate),
                                            commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
                }
                try? file?.write(from: pcm)
                let frames = Double(pcm.frameLength), rate = pcm.format.sampleRate
                state.withLock { $0.frames += frames; $0.rate = rate }
            }
            Task {
                try? await Task.sleep(for: .seconds(15))
                let first = state.withLock { s in defer { s.done = true }; return !s.done }
                if first { continuation.resume(returning: false) }
            }
        }
        _ = synthesizer
        let result = state.withLock { $0 }
        guard finished, result.rate > 0 else { return 0 }
        return result.frames / result.rate
    }

    /// Strokes at `center`, drawn at `dates` (one short line each).
    static func strokes(at center: CGPoint, dates: [Date]) -> [PKStroke] {
        dates.enumerated().map { index, date in
            let y: CGFloat = center.y - 120 + CGFloat(index) * 60
            let points: [PKStrokePoint] = (0..<20).map { (j: Int) -> PKStrokePoint in
                let x: CGFloat = center.x - 150 + CGFloat(j) * 15
                let location = CGPoint(x: x, y: y + CGFloat(j % 3) * 4)
                return PKStrokePoint(location: location, timeOffset: Double(j) * 0.02, size: CGSize(width: 4, height: 4),
                                     opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .systemBlue), path: PKStrokePath(controlPoints: points, creationDate: date))
        }
    }

    /// Adds a synthetic recording made "ten minutes ago" and four strokes:
    /// three drawn during it and one before. Returns the recording, the
    /// strokes' dates and the strokes.
    static func attachSample(document: NoteDocument, canvas: PKCanvasView) async -> (Recording, [Date], [PKStroke])? {
        let id = UUID()
        let url = URL.temporaryDirectory.appending(path: Recording.fileNames(for: id).audio)
        let duration = await makeAudio(at: url)
        guard duration > 0 else { return nil }
        // Well before the sample library's own strokes (drawn at launch).
        let start = Date().addingTimeInterval(-600)
        let dates = [start.addingTimeInterval(1.0), start.addingTimeInterval(duration * 0.5),
                     start.addingTimeInterval(duration - 0.5), start.addingTimeInterval(-30)]
        let added = strokes(at: canvas.visibleCenter, dates: dates)
        var drawing = canvas.drawing
        drawing.strokes += added
        canvas.drawing = drawing
        document.drawingChanged(drawing)
        let recording = Recording(id: id, file: Recording.fileNames(for: id).audio, start: start, duration: duration)
        do { try document.addRecording(recording, audio: url) } catch { return nil }
        return (recording, dates, added)
    }

    /// `-debugUI audioSync`.
    static func run(document: NoteDocument, audio: NoteAudio, tools: ToolController, store: NoteStore) async {
        try? await Task.sleep(for: .milliseconds(1500))
        guard let canvas = tools.canvas else { print("[OpenInk] audio FAIL: no canvas"); return }
        guard let sample = await attachSample(document: document, canvas: canvas) else {
            print("[OpenInk] audio FAIL: no synthetic audio")
            return
        }
        let (recording, dates, added) = sample
        var problems: [String] = []
        document.saveNow()
        await document.waitForWrites()

        // Save → reload keeps the recording, the stroke dates and format 8.
        let loaded = try? store.load(document.note.id)
        if loaded?.recordings != [recording] { problems.append("saved recordings \(loaded?.recordings.count ?? -1)") }
        let savedDates = loaded?.canvasInk().compactMap(\.createdAt) ?? []
        let kept = dates.filter { date in savedDates.contains { abs($0.timeIntervalSince(date)) < 0.001 } }.count
        if kept != dates.count { problems.append("stroke dates kept \(kept)/\(dates.count)") }
        let format = loaded?.formatVersion ?? 0
        let meta = (try? store.list())?.first { $0.id == document.note.id }?.formatVersion ?? 0
        if format != 8 || meta != 8 { problems.append("format \(format) meta \(meta)") }
        let fileExists = FileManager.default.fileExists(atPath: document.recordingURL(recording).path(percentEncoded: false))
        if !fileExists { problems.append("audio file missing") }

        // Time → strokes: just after the second stroke, the first two are
        // recent (or written), the third upcoming; the fourth isn't related.
        audio.showsPanel = true
        audio.select(recording.id)
        let playhead = recording.duration * 0.5 + 0.2
        audio.seek(to: playhead)
        let expected = AudioSync.phases(of: dates, in: recording, at: playhead)
        let counts = audio.overlayCounts
        let wantUpcoming = expected.filter { $0 == .upcoming }.count, wantRecent = expected.filter { $0 == .recent }.count
        if counts.upcoming != wantUpcoming || counts.recent != wantRecent || expected[3] != .unrelated {
            problems.append("overlay upcoming \(counts.upcoming)/\(wantUpcoming) recent \(counts.recent)/\(wantRecent)")
        }
        let overlayShown = (canvas.superview as? CanvasContainerView)?.audioLayer.isShowing ?? false
        if !overlayShown { problems.append("overlay not shown") }
        // The overlay paints over the upcoming stroke only, never over unrelated ink.
        let layerView = (canvas.superview as? CanvasContainerView)?.audioLayer
        await waitFor { layerView?.isUpToDate ?? true }
        // Only the strokes being played are highlighted: none over upcoming or unrelated ink.
        let painted = paintedPixels(canvas: canvas, strokes: [added[1], added[2], added[3]])
        if painted.count != 3 || painted[0] < 20 { problems.append("overlay pixels \(painted)") }
        let upcomingClear = painted.count == 3 && paintedPixels(canvas: canvas, strokes: [added[2]], core: true)[0] == 0
            && paintedPixels(canvas: canvas, strokes: [added[3]], core: true)[0] == 0
        if !upcomingClear { problems.append("upcoming or unrelated ink touched") }

        // Seek from ink: a tap on the third stroke plays from just before it.
        let third = added[2]
        let tapPoint = third.path[10].location
        let jumped = audio.jump(at: tapPoint)
        let wantTime = max(dates[2].timeIntervalSince(recording.start) + third.path[10].timeOffset - 1, 0)
        let gotTime = audio.time
        audio.pause()
        if !jumped || audio.selected != recording.id || abs(gotTime - wantTime) > 0.25 {
            problems.append("jump \(jumped) time \(String(format: "%.2f", gotTime)) want \(String(format: "%.2f", wantTime))")
        }
        // A tap on the stroke drawn before the recording finds nothing.
        if audio.jump(at: added[3].path[5].location) { problems.append("jump on unrelated ink") }
        audio.pause()

        // Dictation (only if this device already allows it: no prompts here).
        var dictation = "not verified (speech recognition \(SFAuthorizationText.current), on-device ko-KR \(Dictation.isAvailableOnDevice(Locale(identifier: "ko-KR"))))"
        if Dictation.isAuthorized {
            switch await Dictation.transcribe(document.recordingURL(recording), locale: Locale(identifier: "ko-KR")) {
            case .success(let transcript):
                try? document.setTranscript(transcript, for: recording.id)
                document.saveNow()
                await document.waitForWrites()
                let searchable = (try? store.list())?.first { $0.id == document.note.id }?.transcriptText ?? ""
                dictation = "\(transcript.segments.count) segment(s) '\(transcript.text)', searchable \(!searchable.isEmpty)"
                if transcript.segments.isEmpty || searchable.isEmpty { problems.append("dictation empty") }
            case .failure(let failure):
                dictation = "not verified (\(failure))"
            }
        }
        print("[OpenInk] audio \(problems.isEmpty ? "PASS" : "FAIL"): duration \(String(format: "%.1f", recording.duration)) s, format \(format) meta \(meta), "
              + "dates kept \(kept)/\(dates.count), overlay upcoming \(counts.upcoming) recent \(counts.recent) px \(painted), jump \(String(format: "%.2f", gotTime)) s"
              + (problems.isEmpty ? "" : " — " + problems.joined(separator: "; ")))
        print("[OpenInk] audio dictation: \(dictation)")
    }

    /// Non-transparent overlay pixels over each stroke's bounds.
    /// `core`: only the middle of each stroke's bounds (away from a neighbor's glow).
    private static func paintedPixels(canvas: PKCanvasView, strokes: [PKStroke], core: Bool = false) -> [Int] {
        guard let layerView = (canvas.superview as? CanvasContainerView)?.audioLayer else { return [] }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: layerView.bounds, format: format).image { layerView.layer.render(in: $0.cgContext) }
        guard let pixels = Pixels(image) else { return [] }
        return strokes.map { stroke in
            let b = core ? stroke.renderBounds.insetBy(dx: stroke.renderBounds.width * 0.3, dy: 0) : stroke.renderBounds
            let zoom = canvas.zoomScale
            let rect = CGRect(x: b.minX * zoom - canvas.contentOffset.x, y: b.minY * zoom - canvas.contentOffset.y,
                              width: b.width * zoom, height: b.height * zoom).integral
            var count = 0
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in Int(rect.minX)..<Int(rect.maxX) where x >= 0 && y >= 0 && x < pixels.width && y < pixels.height {
                    if pixels.bytes[(y * pixels.width + x) * 4 + 3] > 0 { count += 1 }
                }
            }
            return count
        }
    }

    /// `-debugUI audioPanel`: a sample recording with a transcript, the player
    /// open and paused halfway.
    static func openPanel(document: NoteDocument, audio: NoteAudio, tools: ToolController) async {
        try? await Task.sleep(for: .milliseconds(1500))
        guard let canvas = tools.canvas else { return }
        if document.recordings.isEmpty {
            guard let recording = await attachSample(document: document, canvas: canvas)?.0 else { return }
            // A stand-in transcript when dictation isn't allowed on this device.
            let d = recording.duration
            let transcript = Transcript(locale: "ko-KR", segments: [
                TranscriptSegment(start: 0.2, end: d * 0.45, text: "오늘은 행렬식을 배웁니다."),
                TranscriptSegment(start: d * 0.5, end: d - 0.2, text: "행렬식은 정사각 행렬에서만 정의됩니다."),
            ])
            try? document.setTranscript(transcript, for: recording.id)
        }
        audio.showsPanel = true
        if let last = document.recordings.last {
            audio.select(last.id)
            audio.seek(to: last.duration * 0.5 + 0.2)
        }
        let titles = [String(localized: "녹음"), String(localized: "녹음 목록"), String(localized: "필기로 이동"), String(localized: "받아쓰기"),
                      String(localized: "오디오 공유"), String(localized: "녹음 삭제"), String(localized: "재생 속도"),
                      String(localized: "받아쓰기에서 찾기"), String(localized: "이 녹음을 삭제할까요?")]
        print("[OpenInk] audio panel open: \(titles.joined(separator: " | "))")
    }

    // MARK: Self test

    /// An older note without recordings loads and saves unchanged; a note
    /// with a recording and transcript round-trips as format 8, and deleting
    /// the recording removes its files.
    static func selfTestCore() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-audio-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            // 1. Without recordings: the JSON written is the JSON read.
            var plain = Note(title: "plain", kind: .infinite)
            try plain.setCanvasInk(InkContent(PKDrawing(strokes: strokes(at: CGPoint(x: 500, y: 500), dates: [.now]))).strokes)
            try store.save(plain)
            let noteFile = store.folder(for: plain.id).appending(path: "note.json")
            let before = try Data(contentsOf: noteFile)
            let reloaded = try store.load(plain.id)
            try store.save(reloaded)
            let after = try Data(contentsOf: noteFile)
            let unchanged = before == after && !String(decoding: after, as: UTF8.self).contains("recordings") && reloaded.formatVersion < 8

            // 2. With a recording, through the editor's document.
            var note = Note(title: "lecture", kind: .infinite)
            try note.setCanvasInk(InkContent(PKDrawing(strokes: strokes(at: CGPoint(x: 500, y: 500), dates: [.now]))).strokes)
            try store.save(note)
            var saved = 0
            let document = NoteDocument(note: note, store: store) { _ in saved += 1 }
            let id = UUID()
            let url = URL.temporaryDirectory.appending(path: Recording.fileNames(for: id).audio)
            let duration = await makeAudio(at: url, speech: false)
            let recording = Recording(id: id, file: Recording.fileNames(for: id).audio, start: .now.addingTimeInterval(-duration), duration: duration)
            try document.addRecording(recording, audio: url)
            try document.setTranscript(Transcript(locale: "ko-KR", segments: [TranscriptSegment(start: 0, end: 2, text: "행렬식")]), for: id)
            await document.waitForWrites()
            let loaded = try store.load(note.id)
            let meta = try store.list().first { $0.id == note.id }
            let files = loaded.recordingFiles.allSatisfy {
                FileManager.default.fileExists(atPath: store.attachmentURL($0, of: note.id).path(percentEncoded: false))
            }
            let roundTrip = loaded.recordings == [document.recordings[0]] && loaded.formatVersion == 8 && meta?.formatVersion == 8
                && meta?.transcriptText == "행렬식" && files && loaded.recordingFiles.count == 2
            let playable = (try? AVAudioPlayer(contentsOf: store.attachmentURL(recording.file, of: note.id)))?.duration ?? 0

            // 3. Deleting removes the entry now and the files on close.
            document.deleteRecording(id)
            document.close()
            await document.waitForWrites()
            let afterDelete = try store.load(note.id)
            let filesGone = !FileManager.default.fileExists(atPath: store.attachmentURL(recording.file, of: note.id).path(percentEncoded: false))
            let deleted = afterDelete.recordings.isEmpty && afterDelete.formatVersion < 8 && afterDelete.transcriptText == nil && filesGone

            // 4. Text a merge left behind (its recording deleted on another device) is rebuilt and saved on open.
            var stale = afterDelete
            stale.recordings = [Recording(id: UUID(), file: recording.file, start: .now, duration: 1)]
            stale.transcriptText = "삭제된 녹음"
            try store.save(stale)
            let reopened = NoteDocument(note: stale, store: store) { _ in }
            reopened.close()
            await reopened.waitForWrites()
            let rebuilt = try store.load(note.id).transcriptText == nil

            let ok = unchanged && roundTrip && playable > 1 && deleted && rebuilt
            print("[OpenInk] selftest audio \(ok ? "PASS" : "FAIL"): old note unchanged \(unchanged), round trip \(roundTrip) (format \(loaded.formatVersion), files \(files)), "
                  + "playable \(String(format: "%.1f", playable)) s, delete \(deleted), stale transcript text rebuilt \(rebuilt)")
        } catch {
            print("[OpenInk] selftest audio FAIL: \(error)")
        }
    }
}

private enum SFAuthorizationText {
    static var current: String {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: "authorized"
        case .denied: "denied"
        case .restricted: "restricted"
        case .notDetermined: "not asked"
        @unknown default: "unknown"
        }
    }
}
#endif
