#if DEBUG
import AVFoundation
import OpenInkCore
import PencilKit
import UIKit

/// `-debugFuzzAudio <seed> <steps>` (with `-sampleLibrary`, decision 0031):
/// drives the recorder, the player and the note through the editor's own code
/// paths with a synthetic tone in place of the microphone, mixing operations
/// at random, and checks invariants after every step. Logs
/// `[OpenInk] fuzz audio FAIL seed … step … op …` or a PASS summary.
/// `-debugFuzzSeeds <n>` runs n seeds from `<seed>` in one launch.
@MainActor
enum DebugFuzzAudio {
    /// Set by the library and the editor so the fuzz can open and close notes like the UI does.
    static var openNote: ((UUID) -> Void)?
    static var closeNotes: (() -> Void)?
    static var editor: (document: NoteDocument, audio: NoteAudio, tools: ToolController)?

    struct FuzzRng {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func int(_ n: Int) -> Int { Int(next() % UInt64(max(n, 1))) }
        mutating func double(_ range: ClosedRange<Double>) -> Double {
            range.lowerBound + Double(next() % 1_000_000) / 1_000_000 * (range.upperBound - range.lowerBound)
        }
        mutating func bool(_ p: Double = 0.5) -> Bool { double(0...1) < p }
        mutating func pick<T>(_ items: [T]) -> T? { items.isEmpty ? nil : items[int(items.count)] }
    }

    static func run(_ library: Library) async {
        guard let (seed, steps) = DebugLaunch.fuzzAudio else { return }
        guard DebugLaunch.sampleLibrary else {
            print("[OpenInk] fuzz audio FAIL: needs -sampleLibrary")
            return
        }
        // Parts a previous run left when it was terminated: the launch sweep makes them new notes.
        try? await Task.sleep(for: .milliseconds(3000))
        let orphaned = PendingRecordings.all().filter { part in !library.notes.contains { $0.id == part.noteID } }
        let recovered = library.notes.filter { $0.title.hasPrefix("복구된 녹음") || $0.title.hasPrefix("Recovered Recording") }
        let playable = recovered.allSatisfy { meta in
            guard let note = try? library.store.load(meta.id), let r = note.recordings.first else { return false }
            return abs(((try? AVAudioPlayer(contentsOf: library.store.attachmentURL(r.file, of: meta.id)))?.duration ?? 0) - r.duration) < 0.15
        }
        print("[OpenInk] fuzz audio \(orphaned.isEmpty && playable ? "launch" : "FAIL seed 0 step 0 op launchRecovery:") "
              + "\(recovered.count) recovered note(s), playable \(playable), \(orphaned.count) part(s) of missing notes still pending")
        let arguments = ProcessInfo.processInfo.arguments
        let seeds = arguments.firstIndex(of: "-debugFuzzSeeds").flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil } ?? 1
        var passed = 0, failed: [UInt64] = []
        for s in seed..<(seed + UInt64(max(seeds, 1))) {
            let fuzz = Fuzz(library: library, seed: s, steps: steps)
            if await fuzz.run() { passed += 1 } else { failed.append(s) }
        }
        print("[OpenInk] fuzz audio done: \(passed)/\(passed + failed.count) seeds passed\(failed.isEmpty ? "" : ", failed \(failed)")")
        if arguments.contains("-debugFuzzKill") { await kill(library) }
    }

    /// Terminates the app mid-recording in a new note; the next launch checks the part is recovered.
    private static func kill(_ library: Library) async {
        let note = Note(title: "Fuzz kill", kind: .infinite)
        guard (try? library.store.save(note)) != nil else { return }
        library.didSave(note.metadata)
        openNote?(note.id)
        for _ in 0..<100 where editor?.document.note.id != note.id { try? await Task.sleep(for: .milliseconds(50)) }
        guard let e = editor else { return }
        e.audio.recorder.makeSink = { try ToneSink(url: $0) }
        e.audio.recorder.debugParts = true
        e.audio.recorder.startSession()
        try? await Task.sleep(for: .milliseconds(1200))
        print("[OpenInk] fuzz audio kill: terminating mid-recording (\(String(format: "%.1f", e.audio.recorder.elapsed)) s)")
        exit(0)
    }

    @MainActor
    private final class Fuzz {
        let library: Library
        let seed: UInt64
        let steps: Int
        var rng: FuzzRng
        var store: NoteStore { library.store }
        var noteID = UUID()
        var step = 0
        var op = "setup"
        var trace: [String] = []
        var failures: [String] = []

        /// Parts the recorder started (pending ids), with their tone sinks.
        var sinks: [UUID: ToneSink] = [:]
        /// Parts recorded with no audio (dropped by design).
        var deleted: Set<UUID> = []
        /// Recordings added by "the other device".
        var remoteAdded: [UUID: Double] = [:]
        /// Parts that make up the current recording session, for the elapsed time.
        var sessionParts: [UUID] = []
        var lastElapsed: TimeInterval = 0
        var keepWhenLocked = true
        var free: Int64 = 2_000_000_000
        /// Strokes the fuzz drew, by position slot.
        var slot = 0
        var otherNotes: [UUID: Data] = [:]
        var trashed = false
        var copies: Set<UUID> = []
        var isPages = false
        let startedAt = Date()
        /// `-debugFuzzPace <f>` scales the waits between steps (long runs fit in one launch).
        let pace: Double = {
            let a = ProcessInfo.processInfo.arguments
            return a.firstIndex(of: "-debugFuzzPace").flatMap { a.indices.contains($0 + 1) ? Double(a[$0 + 1]) : nil } ?? 1
        }()
        let verbose = ProcessInfo.processInfo.arguments.contains("-debugFuzzVerbose")

        init(library: Library, seed: UInt64, steps: Int) {
            self.library = library
            self.seed = seed
            self.steps = steps
            rng = FuzzRng(state: seed &* 0x2545_F491_4F6C_DD1D &+ 1)
        }

        var editor: (document: NoteDocument, audio: NoteAudio, tools: ToolController)? {
            guard let e = DebugFuzzAudio.editor, e.document.note.id == noteID else { return nil }
            return e
        }

        func fail(_ message: String) {
            failures.append(message)
            print("[OpenInk] fuzz audio FAIL seed \(seed) step \(step) op \(op): \(message) | trace \(trace.suffix(10).joined(separator: ","))")
        }

        // MARK: Run

        func run() async -> Bool {
            // Other notes must never change.
            for meta in library.notes {
                if let data = try? Data(contentsOf: store.folder(for: meta.id).appending(path: "note.json")) { otherNotes[meta.id] = data }
            }
            // Odd seeds record into a page note, even ones into an infinite canvas.
            if seed % 2 == 1 {
                guard let id = library.createPageNote(size: PageLayout.a4, paper: .default, in: nil) else { fail("can't make page note"); return false }
                noteID = id
                isPages = true
            } else {
                var note = Note(title: "Fuzz \(seed)", kind: .infinite)
                note.updatedAt = .now
                do { try store.save(note) } catch { fail("can't make note: \(error)"); return false }
                library.didSave(note.metadata)
                noteID = note.id
            }
            guard await reopen() else { return false }
            for i in 0..<steps {
                step = i
                await randomStep()
                await check(deep: rng.bool(0.25) || ["reopen", "merge", "terminate", "trashRestore", "closeMidEncode", "closedMerge", "burst", "keptPartDeletedElsewhere"].contains(op))
                if failures.count >= 3 { break }
            }
            step = steps
            op = "final"
            await finish()
            if failures.isEmpty {
                print("[OpenInk] fuzz audio PASS seed \(seed): \(steps) steps, parts \(sinks.count), listed \(editor?.document.recordings.count ?? -1), "
                      + "remote \(remoteAdded.count), deleted \(deleted.count) | \(opCounts.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined(separator: " "))")
            }
            return failures.isEmpty
        }

        var opCounts: [String: Int] = [:]

        func finish() async {
            if let e = editor {
                e.audio.recorder.stop()
                await waitIdle()
            }
            await check(deep: true)
            // Old notes unchanged.
            for (id, data) in otherNotes where id != noteID {
                // Handwriting indexing at launch may fill in recognized text; nothing else may change.
                func content(_ data: Data?) -> Note? {
                    guard let data, var note = try? JSONDecoder().decode(Note.self, from: data) else { return nil }
                    note.recognizedText = nil
                    note.recognizedPages = nil
                    return note
                }
                let now = try? Data(contentsOf: store.folder(for: id).appending(path: "note.json"))
                if content(now) == nil || content(now) != content(data) { fail("other note \(id) changed") }
            }
            closeEditor()
            await waitClosed()
            // Leave nothing for the next seed: this note's parts that are still pending are cleared.
            for pending in PendingRecordings.all() where pending.noteID == noteID { PendingRecordings.remove(pending.id) }
        }

        // MARK: Editor

        func configure() {
            guard let e = editor else { return }
            e.audio.autoTranscribe = false
            e.audio.recorder.debugParts = true
            e.audio.recorder.makeSink = { [weak self] url in
                let sink = try ToneSink(url: url)
                if let id = UUID(uuidString: url.deletingLastPathComponent().lastPathComponent) { self?.sinks[id] = sink }
                return sink
            }
            e.audio.recorder.keepsRecordingInBackground = { [weak self] in self?.keepWhenLocked ?? true }
            e.audio.recorder.freeSpace = { [weak self] in self?.free }
        }

        func reopen() async -> Bool {
            await waitClosed()
            DebugFuzzAudio.openNote?(noteID)
            for _ in 0..<200 {
                if let e = editor, e.tools.canvas != nil { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard editor?.tools.canvas != nil else {
                fail("editor didn't open")
                return false
            }
            configure()
            if closeMayLoseEdits, let e = editor {
                deleted.subtract(e.document.recordings.map(\.id))
                closeMayLoseEdits = false
            }
            if verbose {
                print("[OpenInk] fuzz pending at reopen: \(PendingRecordings.all().filter { $0.noteID == noteID }.map { "\($0.id.uuidString.prefix(8)) att \($0.attachedAt != nil)" })")
            }
            if ProcessInfo.processInfo.arguments.contains("-debugFuzzVerbose"), let e = editor {
                let disk = try? store.load(noteID)
                print("[OpenInk] fuzz reopen step \(step): disk text \(disk?.transcriptText ?? "-") recs \(disk?.recordings.map { "\($0.id.uuidString.prefix(4)):\($0.transcriptFile != nil)" } ?? []) | doc text \(e.document.note.transcriptText ?? "-") dirty \(e.document.isDirtyForChecks) recs \(e.document.recordings.map { "\($0.id.uuidString.prefix(4)):\($0.transcriptFile != nil)" })")
            }
            sessionParts = []
            lastElapsed = 0
            // Let the editor's recovery run.
            try? await Task.sleep(for: .milliseconds(300))
            await waitIdle()
            return true
        }

        /// The note closed while saves were failing: its last edits (deletions too) may be lost, but never a recording's audio.
        var closeMayLoseEdits = false

        func closeEditor() {
            if let e = editor, e.document.debugFailSaves > 0 || e.document.isDirtyForChecks { closeMayLoseEdits = e.document.debugFailSaves > 0 }
            DebugFuzzAudio.closeNotes?()
        }

        func waitClosed() async {
            for _ in 0..<200 where editor != nil || library.openNotes.contains(noteID) {
                try? await Task.sleep(for: .milliseconds(50))
            }
            if library.openNotes.contains(noteID) { fail("note still open after close") }
        }

        /// Waits for encodes and saves in flight.
        func waitIdle() async {
            // Let tasks started by the last step (a part's encode) begin.
            try? await Task.sleep(for: .milliseconds(100))
            for _ in 0..<100 where !PendingRecordings.claimed.isEmpty {
                try? await Task.sleep(for: .milliseconds(50))
            }
            await editor?.document.waitForWrites()
        }

        func sleep(_ range: ClosedRange<Double>) async {
            try? await Task.sleep(for: .milliseconds(Int(rng.double(range) * 1000 * pace)))
        }

        // MARK: Steps

        /// Fixed steps run before the random ones: regressions found earlier.
        var script = ["recStart", "longPart", "closeMidEncode",   // seed 101: reopened while a long part was still encoding
                      "keptPartDeletedElsewhere"]                    // seeds 813, 814

        func randomStep() async {
            let ops: [(String, Int)] = [
                ("recStart", 10), ("longPart", 2), ("recPause", 5), ("recResume", 5), ("recStop", 6), ("wait", 6),
                ("interrupt", 3), ("interruptEnd", 2), ("route", 3), ("background", 3), ("lowSpace", 2), ("saveFail", 2),
                ("terminate", 2), ("play", 6), ("pausePlay", 3), ("seek", 4), ("scrub", 2), ("rate", 2), ("jump", 5),
                ("jumpOutside", 1), ("delete", 3), ("share", 1), ("draw", 6), ("drawOld", 2), ("erase", 3), ("undo", 2), ("redo", 1),
                ("reopen", 2), ("closeMidEncode", 2), ("duplicate", 1), ("trashRestore", 1), ("transcript", 2), ("merge", 3), ("sweep", 2), ("closedMerge", 2), ("burst", 2),
            ]
            var roll = rng.int(ops.reduce(0) { $0 + $1.1 })
            op = ops.first { roll -= $0.1; return roll < 0 }?.0 ?? "wait"
            if !script.isEmpty { op = script.removeFirst() }
            trace.append(op)
            opCounts[op, default: 0] += 1
            if verbose { print("[OpenInk] fuzz step \(step) t \(String(format: "%.1f", Date().timeIntervalSince(startedAt))) \(op) rec \(editor?.audio.recorder.state ?? .idle) claimed \(PendingRecordings.claimed.count)") }
            guard let e = editor else {
                if !(await reopen()) { return }
                return
            }
            let audio = e.audio, recorder = e.audio.recorder, document = e.document
            switch op {
            case "recStart":
                guard recorder.state == .idle else { break }
                audio.pause()
                recorder.problem = nil
                recorder.startSession()
                sessionParts = []
                lastElapsed = 0
                if let id = recorder.currentPartID { sessionParts.append(id) }
                await sleep(0.2...1.2)
            case "longPart":
                // Minutes of audio at once, so its encode takes a while (closing or reopening meanwhile).
                if recorder.state == .recording, let id = recorder.currentPartID, let sink = sinks[id] {
                    sink.write(seconds: rng.double(30...240))
                }
            case "recPause":
                recorder.pause()
            case "recResume":
                recorder.resume()
                if let id = recorder.currentPartID, !sessionParts.contains(id) { sessionParts.append(id) }
                await sleep(0.1...0.8)
            case "recStop":
                recorder.stop()
            case "wait":
                await sleep(0.2...1.0)
            case "interrupt":
                NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                                userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
            case "interruptEnd":
                NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                                userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                                                           AVAudioSessionInterruptionOptionKey: rng.bool() ? AVAudioSession.InterruptionOptions.shouldResume.rawValue : 0])
            case "route":
                let reasons: [AVAudioSession.RouteChangeReason] = [.oldDeviceUnavailable, .newDeviceAvailable, .categoryChange, .override]
                let reason = rng.pick(reasons) ?? .oldDeviceUnavailable
                NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
                                                userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
            case "background":
                keepWhenLocked = rng.bool()
                let wasRecording = recorder.state == .recording
                NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: UIApplication.shared)
                document.saveNow()   // the editor saves when the scene leaves .active
                if wasRecording, recorder.state != (keepWhenLocked ? .recording : .paused) {
                    fail("background keep \(keepWhenLocked): state \(recorder.state)")
                }
                await sleep(0.1...0.6)
                NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: UIApplication.shared)
            case "lowSpace":
                let wasRecording = recorder.state == .recording
                free = 400_000_000
                if wasRecording {
                    for _ in 0..<40 where recorder.state != .idle { try? await Task.sleep(for: .milliseconds(50)) }
                    if recorder.state != .idle || recorder.problem == nil { fail("low space: still \(recorder.state)") }
                } else if recorder.state == .idle {
                    let parts = PendingRecordings.all().count
                    recorder.startSession()
                    sessionParts = []
                    lastElapsed = 0
                    if recorder.state != .idle || PendingRecordings.all().count != parts { fail("started with low space") }
                }
                free = 2_000_000_000
                recorder.problem = nil
            case "saveFail":
                document.debugFailSaves = 1 + rng.int(2)
            case "terminate":
                await terminate()
            case "play":
                if let r = rng.pick(document.recordings) { audio.showsPanel = true; audio.select(r.id) }
                audio.play()
                await sleep(0.1...0.6)
            case "pausePlay":
                audio.pause()
            case "seek":
                audio.seek(to: rng.double(-1...(audio.duration + 1)))
            case "scrub":
                for _ in 0..<5 {
                    audio.seek(to: rng.double(0...max(audio.duration, 0.1)))
                    try? await Task.sleep(for: .milliseconds(30))
                }
            case "rate":
                audio.rate = rng.pick(NoteAudio.rates) ?? 1
            case "jump":
                jump(e)
            case "jumpOutside":
                if audio.jump(at: CGPoint(x: -5_000, y: -5_000)) { fail("jump on empty canvas") }
            case "delete":
                deleteRecording(e)
            case "share":
                if let r = rng.pick(document.recordings) {
                    let copy = URL.temporaryDirectory.appending(path: "fuzz-share.m4a")
                    try? FileManager.default.removeItem(at: copy)
                    do {
                        try FileManager.default.copyItem(at: document.recordingURL(r), to: copy)
                        let player = try AVAudioPlayer(contentsOf: copy)
                        if abs(player.duration - r.duration) > 0.15 { fail("shared file \(player.duration) vs \(r.duration)") }
                    } catch { fail("share: \(error.localizedDescription)") }
                }
            case "draw", "drawOld":
                draw(e, date: op == "draw" ? Date() : randomPastDate(document))
            case "erase":
                guard let canvas = e.tools.canvas, !canvas.drawing.strokes.isEmpty else { break }
                var drawing = canvas.drawing
                drawing.strokes.remove(at: rng.int(drawing.strokes.count))
                canvas.drawing = drawing
                document.drawingChanged(drawing)
            case "undo":
                e.tools.undo()
            case "redo":
                e.tools.redo()
            case "reopen":
                closeEditor()
                _ = await reopen()
            case "closeMidEncode":
                recorder.stop()
                await sleep(0...0.05)
                closeEditor()
                if rng.bool(0.3) {
                    await waitClosed()
                    // A launch a day later, before the note is opened again.
                    _ = await PendingRecovery.sweep(library, now: Date().addingTimeInterval(PendingRecovery.maxAge + 60))
                }
                _ = await reopen()
            case "keptPartDeletedElsewhere":
                // A part whose save failed stays pending, marked attached; a later save lists it.
                // Deleted on another device while the note is closed, it must stay deleted.
                document.debugFailSaves = 1
                audio.pause()
                recorder.startSession()
                sessionParts = recorder.currentPartID.map { [$0] } ?? []
                lastElapsed = 0
                try? await Task.sleep(for: .milliseconds(600))
                recorder.stop()
                await waitIdle()
                guard let id = sessionParts.first else { break }
                document.saveNow()
                await document.waitForWrites()
                closeEditor()
                await waitClosed()
                if var remote = try? store.load(noteID) {
                    remote.recordings.removeAll { $0.id == id }
                    remote.updatedAt = .now
                    try? store.save(remote)
                    deleted.insert(id)
                }
                _ = await reopen()
            case "closedMerge":
                // Another device changes the note while it is closed here.
                closeEditor()
                await waitClosed()
                // Known, not audio-specific: the closed editor's handwriting recognition writes the
                // note with a separate load and save, and a write landing between them is lost
                // (seed 402). The other device writes once that is done.
                try? await Task.sleep(for: .milliseconds(1500))
                await merge(nil)
                _ = await reopen()
            case "burst":
                // Taps in quick succession: start, pause, resume, stop with no time between.
                for _ in 0..<(2 + rng.int(4)) {
                    switch rng.int(4) {
                    case 0:
                        if recorder.state == .idle {
                            audio.pause()
                            recorder.startSession()
                            sessionParts = []
                            lastElapsed = 0
                            if let id = recorder.currentPartID { sessionParts.append(id) }
                        }
                    case 1: recorder.pause()
                    case 2:
                        recorder.resume()
                        if let id = recorder.currentPartID, !sessionParts.contains(id) { sessionParts.append(id) }
                    default: recorder.stop()
                    }
                    if rng.bool(0.3) { await Task.yield() }
                }
            case "duplicate":
                await duplicate()
            case "trashRestore":
                await trashRestore()
            case "transcript":
                if let r = rng.pick(document.recordings) {
                    let d = r.duration
                    let words = ["행렬", "벡터", "고유값", "lecture", "note"]
                    let t = Transcript(locale: "ko-KR", segments: [TranscriptSegment(start: 0, end: d / 2, text: rng.pick(words)! + " \(step)")])
                    try? document.setTranscript(t, for: r.id)
                }
            case "merge":
                await merge(document)
            case "sweep":
                // Like a launch sweep (the open note is skipped).
                _ = await PendingRecovery.sweep(library)
            default:
                break
            }
        }

        func randomPastDate(_ document: NoteDocument) -> Date {
            if let r = rng.pick(document.recordings), rng.bool(0.7) {
                return r.start.addingTimeInterval(rng.double(0...r.duration))
            }
            return Date().addingTimeInterval(-rng.double(1...3600))
        }

        /// A short stroke in its own slot, so taps find it alone.
        func draw(_ e: (document: NoteDocument, audio: NoteAudio, tools: ToolController), date: Date) {
            guard let canvas = e.tools.canvas else { return }
            let center = isPages ? CGPoint(x: 220 + CGFloat(slot % 2) * 320, y: 80 + CGFloat(slot / 2) * 70)
                : CGPoint(x: 2_000 + CGFloat(slot % 10) * 120, y: 2_000 + CGFloat(slot / 10) * 80)
            slot += 1
            let stroke = DebugAudio.strokes(at: CGPoint(x: center.x, y: center.y + 120), dates: [date])
            var drawing = canvas.drawing
            drawing.strokes += stroke
            canvas.drawing = drawing
            e.document.drawingChanged(drawing)
        }

        func jump(_ e: (document: NoteDocument, audio: NoteAudio, tools: ToolController)) {
            guard let canvas = e.tools.canvas, let stroke = rng.pick(canvas.drawing.strokes), stroke.path.count > 10 else { return }
            let k = rng.int(stroke.path.count)
            let point = stroke.path[k].location.applying(stroke.transform)
            // Nearest point of any stroke wins; only judge taps where this stroke is the only one nearby.
            let others = canvas.drawing.strokes.filter { $0.renderBounds.insetBy(dx: -20, dy: -20).contains(point) }
            let date = stroke.path.creationDate.addingTimeInterval(stroke.path[k].timeOffset)
            let want = AudioSync.seekTarget(for: date, in: e.document.recordings)
            let jumped = e.audio.jump(at: point)
            guard others.count == 1 else { return }
            if jumped != (want != nil) { fail("jump \(jumped) want \(want != nil)"); return }
            guard let want else { return }
            if e.audio.selected != want.recording { fail("jump selected other recording"); return }
            // A missing file can't seek; else the time must match.
            if !e.audio.fileIsMissing, abs(e.audio.time - min(want.time, e.audio.duration)) > 0.3 {
                fail("jump time \(e.audio.time) want \(want.time)")
            }
        }

        func deleteRecording(_ e: (document: NoteDocument, audio: NoteAudio, tools: ToolController)) {
            let recordings = e.document.recordings
            guard !recordings.isEmpty else { return }
            // The panel deletes the selected recording (maybe the one playing).
            let id: UUID
            if let selected = e.audio.selected, recordings.contains(where: { $0.id == selected }), rng.bool() {
                id = selected
            } else {
                id = recordings[rng.int(recordings.count)].id
                e.audio.select(id)
            }
            e.audio.close()
            e.audio.showsPanel = true
            e.document.deleteRecording(id)
            deleted.insert(id)
            if verbose {
                let p = PendingRecordings.all().first { $0.id == id }
                print("[OpenInk] fuzz delete \(id.uuidString.prefix(8)) pending \(p != nil) attached \(p?.attachedAt != nil) claimed \(PendingRecordings.claimed.contains(id)) sink \(sinks[id] != nil) remote \(remoteAdded[id] != nil)")
            }
        }

        /// The app is terminated mid-recording: the part's CAF is left unclosed, and the editor
        /// goes away; recovery is by reopening or by the launch sweep.
        func terminate() async {
            guard let e = editor else { return }
            if e.audio.recorder.state == .recording, let part = e.audio.recorder.debugAbandon() {
                // An unfinished CAF: the data chunk size not yet written, a stray byte at the end.
                let url = PendingRecordings.audioURL(part.id)
                if let layout = try? PendingRecordings.readLayout(url), let handle = try? FileHandle(forUpdating: url) {
                    try? handle.seek(toOffset: layout.dataOffset - 12 + 4)
                    try? handle.write(contentsOf: Data([0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]))
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: Data([0x7F]))
                    try? handle.close()
                }
            }
            closeEditor()
            await waitClosed()
            if rng.bool() {
                // A later launch: the sweep finds the part (a day old by then) and attaches it.
                _ = await PendingRecovery.sweep(library, now: Date().addingTimeInterval(PendingRecovery.maxAge + 60))
            }
            _ = await reopen()
        }

        func duplicate() async {
            await editor?.document.waitForWrites()
            let before = Set(library.notes.map(\.id))
            library.duplicate(noteID)
            guard let copy = library.notes.first(where: { !before.contains($0.id) }) else {
                fail("duplicate: no copy (\(library.errorMessage ?? "-"))")
                library.errorMessage = nil
                return
            }
            copies.insert(copy.id)
            guard let note = try? store.load(copy.id) else { fail("duplicate: can't load copy"); return }
            for r in note.recordings {
                let url = store.attachmentURL(r.file, of: copy.id)
                let d = (try? AVAudioPlayer(contentsOf: url))?.duration ?? -1
                if abs(d - r.duration) > 0.15 { fail("duplicate: \(r.id) plays \(d) of \(r.duration)") }
            }
            if (note.formatVersion == 8) == note.recordings.isEmpty { fail("duplicate: format \(note.formatVersion)") }
            library.delete(copy.id)
            library.deleteForever(copy.id)
        }

        func trashRestore() async {
            closeEditor()
            await waitClosed()
            library.delete(noteID)
            trashed = true
            if rng.bool() {
                // A launch while the note is in Recently Deleted.
                _ = await PendingRecovery.sweep(library)
            }
            library.restoreFromTrash(noteID)
            trashed = false
            _ = await reopen()
        }

        /// Another device saves the note: adds a recording, maybe deletes one, adds ink.
        func merge(_ document: NoteDocument?) async {
            // The other device reads and writes in one go, not across a write from here: a blind
            // write based on a version older than one just saved reads as deleting what that
            // save added (merges have no version history, 0016; seed 702).
            await document?.waitForWrites()
            guard var remote = try? store.load(noteID) else { return }
            if rng.bool(0.7) {
                let id = UUID()
                let file = Recording.fileNames(for: id).audio
                let temp = URL.temporaryDirectory.appending(path: "fuzz-remote-\(file)")
                guard let seconds = try? DebugAudio.tone(to: temp, seconds: rng.double(0.5...3)) else { return }
                let duration = (try? AVAudioPlayer(contentsOf: temp))?.duration ?? seconds
                do { try store.attach(temp, as: file, to: noteID) } catch { fail("remote attach: \(error)"); return }
                try? FileManager.default.removeItem(at: temp)
                remote.recordings.append(Recording(id: id, file: file, start: Date().addingTimeInterval(-rng.double(10...600)), duration: duration))
                remote.recordings.sort { $0.start < $1.start }
                remoteAdded[id] = duration
            }
            if rng.bool(0.3), let index = remote.recordings.indices.randomElementSeeded(&rng) {
                // The other device dictated one.
                let id = remote.recordings[index].id
                let file = Recording.fileNames(for: id).transcript
                let transcript = Transcript(locale: "en-US", segments: [TranscriptSegment(start: 0, end: 0.5, text: "remote \(step)")])
                if let data = try? JSONEncoder().encode(transcript), (try? store.attach(data, as: file, to: noteID)) != nil {
                    remote.recordings[index].transcriptFile = file
                    remote.transcriptText = [remote.transcriptText, transcript.text].compactMap { $0 }.joined(separator: "\n")
                }
            }
            if rng.bool(0.3), let r = rng.pick(remote.recordings) {
                remote.recordings.removeAll { $0.id == r.id }
                deleted.insert(r.id)
            }
            if !isPages, rng.bool(0.5) {
                // Ink written on the other device, during one of the recordings or not.
                let date = rng.pick(remote.recordings).map { $0.start.addingTimeInterval(rng.double(0...$0.duration)) } ?? Date().addingTimeInterval(-60)
                let center = CGPoint(x: 2_000 + CGFloat(slot % 10) * 120, y: 2_000 + CGFloat(slot / 10) * 80 + 120)
                slot += 1
                let added = InkContent(PKDrawing(strokes: DebugAudio.strokes(at: center, dates: [date]))).strokes
                _ = try? remote.setCanvasInk(remote.canvasInk() + added)
            }
            remote.updatedAt = .now
            do { try store.save(remote) } catch { fail("remote save: \(error)"); return }
            // The synced folder reports the change, now or a moment later.
            guard document != nil else { return }
            if rng.bool() { await sleep(0...0.5) }
            NotificationCenter.default.post(name: .openInkSyncedFilesChanged, object: nil)
            await sleep(0.1...0.4)
        }

        // MARK: Invariants

        func check(deep: Bool) async {
            guard !trashed else { return }
            guard let e = editor else { fail("no editor"); return }
            let document = e.document, recorder = e.audio.recorder
            // Elapsed time never goes back within a session, and matches the parts when not recording.
            if recorder.state != .idle || !sessionParts.isEmpty {
                if recorder.elapsed + 0.001 < lastElapsed { fail("elapsed went back \(lastElapsed) → \(recorder.elapsed)") }
                lastElapsed = recorder.elapsed
            }
            if recorder.state == .paused {
                let sum = sessionParts.compactMap { sinks[$0]?.currentTime }.reduce(0, +)
                if abs(sum - recorder.elapsed) > 0.15 { fail("elapsed \(recorder.elapsed) vs parts \(sum)") }
            }
            if deep {
                await waitIdle()
                // Pending saves (and injected failures) go through, as on close.
                for _ in 0..<4 where document.debugFailSaves > 0 {
                    document.saveNow()
                    await document.waitForWrites()
                }
                document.saveNow()
                await document.waitForWrites()
                await waitIdle()
                document.saveNow()
                await document.waitForWrites()
            }
            let recordings = document.recordings
            let ids = recordings.map(\.id)
            if Set(ids).count != ids.count { fail("recording listed twice") }
            for r in recordings {
                let url = document.recordingURL(r)
                guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { fail("file missing \(r.file)"); continue }
                let playable = (try? AVAudioPlayer(contentsOf: url))?.duration ?? -1
                if r.duration <= 0 { fail("\(r.id.uuidString.prefix(8)) listed with no audio") }
                if abs(playable - r.duration) > 0.15 { fail("\(r.id.uuidString.prefix(8)) plays \(playable) listed \(r.duration)") }
                if let sink = sinks[r.id], abs(sink.currentTime - r.duration) > 0.1 { fail("\(r.id.uuidString.prefix(8)) recorded \(sink.currentTime) listed \(r.duration)") }
                if let d = remoteAdded[r.id], abs(d - r.duration) > 0.05 { fail("remote \(d) listed \(r.duration)") }
            }
            // The searchable text is the listed recordings' transcripts.
            let text = recordings.compactMap { document.transcript(of: $0)?.text }.filter { !$0.isEmpty }.joined(separator: "\n")
            if document.note.transcriptText != (text.isEmpty ? nil : text) { fail("transcript text '\(document.note.transcriptText ?? "-")' want '\(text)'") }
            // Deleted recordings stay deleted.
            for id in ids where deleted.contains(id) { fail("deleted \(id.uuidString.prefix(8)) is back") }
            // Every part is listed once or still pending.
            let pending = Set(PendingRecordings.all().map(\.id))
            let recovered = recoveredParts()
            for (id, sink) in sinks where !deleted.contains(id) && id != recorder.currentPartID {
                let count = ids.filter { $0 == id }.count + (recovered[id] ?? 0)
                if count > 1 { fail("part \(id.uuidString.prefix(8)) listed \(count)×") }
                if count == 0, !pending.contains(id), sink.currentTime > 0 { fail("part \(id.uuidString.prefix(8)) (\(sink.currentTime) s) lost") }
            }
            if deep {
                // With the note open and nothing in flight, no part of it waits unlisted.
                for part in PendingRecordings.all() where part.noteID == noteID && part.id != recorder.currentPartID
                    && !PendingRecordings.claimed.contains(part.id) && !ids.contains(part.id) && !deleted.contains(part.id) {
                    let caf = (try? PendingRecordings.readLayout(PendingRecordings.audioURL(part.id))).map { Double($0.frames) / $0.rate } ?? -1
                    fail("part \(part.id.uuidString.prefix(8)) left pending while the note is open (attached \(part.attachedAt != nil), caf \(caf) s, "
                         + "sink \(sinks[part.id]?.currentTime ?? -1), problem \(recorder.problem ?? "-"))")
                }
                for id in remoteAdded.keys where !deleted.contains(id) && !ids.contains(id) { fail("remote recording \(id.uuidString.prefix(8)) lost") }
                // Save → reload.
                if !document.isDirtyForChecks {
                    if let disk = try? store.load(noteID) {
                        if disk.recordings != recordings { fail("disk recordings \(disk.recordings.count) vs \(recordings.count)") }
                        if (disk.formatVersion == 8) == disk.recordings.isEmpty { fail("format \(disk.formatVersion) with \(disk.recordings.count)") }
                        if disk.transcriptText != document.note.transcriptText { fail("transcript text on disk '\(disk.transcriptText ?? "-")' shown '\(document.note.transcriptText ?? "-")'") }
                        // Stroke dates (the ink ↔ time link) survive the save.
                        let saved = (isPages ? disk.pageInk.flatMap { $0 } : disk.canvasInk()).compactMap(\.createdAt).map(\.timeIntervalSinceReferenceDate).sorted()
                        let shown = (e.tools.canvas?.drawing.strokes ?? []).map(\.path.creationDate.timeIntervalSinceReferenceDate).sorted()
                        if saved.count != shown.count || zip(saved, shown).contains(where: { abs($0 - $1) > 0.001 }) {
                            fail("stroke dates saved \(saved.count) shown \(shown.count)")
                        }
                        let meta = try? store.list().first { $0.id == noteID }
                        if meta?.formatVersion != disk.formatVersion { fail("meta format \(meta?.formatVersion ?? -1)") }
                    } else {
                        fail("can't load note")
                    }
                }
            }
            checkOverlay(e)
        }

        /// The overlay highlights exactly the strokes of the selected recording drawn in the 3 s up to the playhead.
        func checkOverlay(_ e: (document: NoteDocument, audio: NoteAudio, tools: ToolController)) {
            guard let canvas = e.tools.canvas, let recording = e.audio.current else { return }
            e.audio.syncInk()
            let t = e.audio.time
            let want = canvas.drawing.strokes.filter { stroke in
                let date = stroke.path.creationDate
                guard date >= recording.start, date <= recording.end else { return false }
                let offset = date.timeIntervalSince(recording.start)
                return offset <= t && offset > t - AudioSync.recentWindow
            }.count
            let got = e.audio.overlayCounts.recent
            if got != want { fail("overlay highlights \(got), want \(want) at \(String(format: "%.2f", t))") }
        }

        /// Parts listed in notes the sweep made ("복구된 녹음").
        func recoveredParts() -> [UUID: Int] {
            var counts: [UUID: Int] = [:]
            for meta in library.notes where meta.id != noteID && !copies.contains(meta.id) && meta.formatVersion == 8 {
                guard let note = try? store.load(meta.id) else { continue }
                for r in note.recordings { counts[r.id, default: 0] += 1 }
            }
            return counts
        }
    }
}
extension Range<Int> {
    fileprivate func randomElementSeeded(_ rng: inout DebugFuzzAudio.FuzzRng) -> Int? {
        isEmpty ? nil : lowerBound + rng.int(count)
    }
}
#endif
