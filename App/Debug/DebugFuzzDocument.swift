#if DEBUG
import OpenInkCore
import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// `-sampleLibrary -debugFuzzDocument <seed> <steps>` (0033): random, interleaved edits of a
/// text document through its real text view and model — typing (emoji, Korean composed
/// through marked text, CJK, RTL, long paragraphs), pastes with line breaks, typed shortcuts,
/// marks and styles over random ranges, indents, checklists, sketch strips and tables
/// (inserted, deleted, drawn on, edited), undo/redo bursts, Writing Tools sessions, cut
/// attempts, saves mid-edit, a second store changing the note on disk, reopening, exports.
/// After every step: the view and the model hold the same blocks, the view reloads to the
/// same blocks (ids too), strips and tables are only gone when deleted. At random points all
/// is undone (back to where the stretch began) and redone; saved notes reload equal, format 9;
/// exports hold every paragraph. Logs `[OpenInk] fuzz document FAIL seed … step … op …` or
/// `PASS`. The note lives in its own temporary folder; nothing else is touched.
@MainActor
enum DebugFuzzDocument {
    private static var started = false

    static func run() async {
        // Once per launch, though every window's library starts it.
        guard !started, let (seed, steps) = DebugLaunch.fuzzDocument else { return }
        started = true
        FuzzWatchdog.start()
        if ProcessInfo.processInfo.arguments.contains("-debugFuzzUndoMemory") {
            await DocumentFuzz(seed: seed, steps: steps).undoMemory()
            FuzzWatchdog.stopped = true
            try? await Task.sleep(for: .seconds(1))
            exit(0)
        }
        var passed: [UInt64] = [], failed: [UInt64] = []
        for s in seed..<(seed + UInt64(max(DebugLaunch.fuzzSeeds, 1))) {
            let fuzz = DocumentFuzz(seed: s, steps: steps)
            if await fuzz.run() { passed.append(s) } else { failed.append(s) }
        }
        FuzzWatchdog.stopped = true
        print("[OpenInk] fuzz document DONE \(passed.count) pass, \(failed.count) fail \(failed), steps \(steps), memory \(memoryMB()) MB")
        // A throwaway run: quit, so the device is free again without waiting for a timeout.
        try? await Task.sleep(for: .seconds(1))
        exit(0)
    }

    static func memoryMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }
}

private struct FuzzFailure: Error { let message: String }

/// Prints where a run is stuck: when the main thread makes no progress for 20 s, the
/// current phase and the main thread's stack (taken by a signal sent to it).
final class FuzzWatchdog: @unchecked Sendable {
    nonisolated(unsafe) static var phase = "start"
    nonisolated(unsafe) static var beats = 0
    nonisolated(unsafe) static var stopped = false
    nonisolated(unsafe) private static var mainThread = pthread_self()

    static func mark(_ text: String) { phase = text; beats += 1 }

    @MainActor static func start() {
        mainThread = pthread_self()
        signal(SIGUSR1) { _ in
            print("[OpenInk] fuzz watchdog main stack:\n" + Thread.callStackSymbols.prefix(40).joined(separator: "\n"))
        }
        Thread.detachNewThread {
            var last = -1, stalled = 0
            while !stopped {
                Thread.sleep(forTimeInterval: 5)
                if beats == last { stalled += 5 } else { stalled = 0; last = beats }
                if stalled == 20 || stalled == 60 {
                    print("[OpenInk] fuzz watchdog: no progress for \(stalled) s in \(phase)")
                    pthread_kill(mainThread, SIGUSR1)
                }
            }
        }
    }
}

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// What a step may change: strips/tables it may remove or change, and whether the
/// checks of strips are skipped (undo/redo move them legitimately).
private struct StepEffects {
    var removable: Set<BlockID> = []
    var changeable: Set<BlockID> = []
    var anything = false
}

@MainActor
private final class DocumentFuzz {
    let seed: UInt64
    let steps: Int
    var rng: SplitMix
    var dir: URL!
    var store: NoteStore!
    var noteID = UUID()
    var model: TextDocumentModel!
    var host: UIHostingController<AnyView>?
    var firstHost: UIViewController?
    var coordinator: DocumentTextView.Coordinator?
    var heldTextView: UITextView?
    var textView: UITextView { heldTextView! }
    var trace: [String] = []
    var segmentStart: [DocumentItem] = []
    var segmentLength = 0
    var segmentOps = 0
    var remoteCount = 0
    var stats: [String: Int] = [:]
    let verbose = DebugLaunch.fuzzVerbose

    init(seed: UInt64, steps: Int) {
        self.seed = seed
        self.steps = steps
        rng = SplitMix(state: seed &* 0x2545_F491_4F6C_DD1D &+ 1)
    }

    // MARK: Running

    func run() async -> Bool {
        var step = 0, op = "setup"
        do {
            dir = URL.temporaryDirectory.appending(path: "FuzzDocument-\(seed)-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            store = try NoteStore(directory: dir, coordinated: true)
            let note = Note.textDocument(title: "fuzz \(seed)")
            noteID = note.id
            try store.save(note)
            try await open(note)
            await startSegment()
            for s in 1...steps {
                step = s
                op = pickOp()
                stats[op, default: 0] += 1
                if verbose { print("[OpenInk] fuzz step \(seed)/\(s) \(op) len \(textView.textStorage.length) canUndo \(textView.undoManager?.canUndo == true)") }
                if host?.viewIfLoaded?.window == nil { throw FuzzFailure(message: "editor left the window") }
                FuzzWatchdog.mark("\(seed)/\(s) \(op) undo-all")
                // (It first redoes what was undone last, which may delete strips again.)
                if Self.breakers.contains(op) { try await finishSegment() }
                let before = attachments()
                FuzzWatchdog.mark("\(seed)/\(s) \(op) perform")
                let effects = try await perform(op)
                FuzzWatchdog.mark("\(seed)/\(s) \(op) check")
                await settle()
                if verbose {
                    print("[OpenInk] fuzz state \(seed)/\(s) canUndo \(textView.undoManager?.canUndo == true) \(trace.last ?? "") view \(textView.textStorage.string.debugDescription) "
                          + "items \(model.note.documentItems.map { describe($0) }.joined(separator: " ¦ "))")
                }
                try check(before: before, effects: effects, op: op)
                if Self.breakers.contains(op) { await startSegment() } else {
                    segmentOps += 1
                    if segmentOps >= segmentLength { try await finishSegment(); await startSegment() }
                }
                if s % 25 == 0 { try await saveCheck() }
            }
            try await finishSegment()
            try await saveCheck()
            try exportCheck()
            await close(dismiss: true)
            let ops = stats.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined(separator: " ")
            print("[OpenInk] fuzz document PASS seed \(seed) steps \(steps) blocks \(model.note.documentItems.count) "
                  + "memory \(DebugFuzzDocument.memoryMB()) MB ops \(ops)")
            try? FileManager.default.removeItem(at: dir)
            return true
        } catch {
            let message = (error as? FuzzFailure)?.message ?? "\(error)"
            print("[OpenInk] fuzz document FAIL seed \(seed) step \(step) op \(op): \(message)")
            print("[OpenInk] fuzz trace: \(trace.suffix(8).joined(separator: " | "))")
            await close(dismiss: true)
            try? FileManager.default.removeItem(at: dir)
            return false
        }
    }

    /// Ops that change the document outside the undo stack (or reload it): the undo check
    /// runs before them and a new stretch starts after.
    static let breakers: Set<String> = ["draw", "writingTools", "remote", "reopen", "reload"]

    static let weights: [(String, Int)] = [
        ("type", 12), ("typeOver", 3), ("backspace", 8), ("deleteRange", 5), ("paste", 4), ("compose", 5),
        ("shortcut", 4), ("returnKey", 5), ("mark", 6), ("style", 5), ("indent", 3), ("check", 2),
        ("sketch", 3), ("table", 2), ("deleteBlock", 2), ("editTable", 2), ("draw", 2), ("undo", 4), ("redo", 2),
        ("writingTools", 2), ("cut", 1), ("selectAllDelete", 1), ("saveMidEdit", 3), ("remote", 2), ("reopen", 1),
        ("export", 1), ("long", 1), ("reload", 1),
    ]

    func pickOp() -> String {
        let total = Self.weights.reduce(0) { $0 + $1.1 }
        var roll = Int.random(in: 0..<total, using: &rng)
        for (name, weight) in Self.weights {
            if roll < weight { return name }
            roll -= weight
        }
        return "type"
    }

    func settle() async {
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(8))
    }

    // MARK: Editor

    func open(_ note: Note) async throws {
        model = TextDocumentModel(note: note, store: store) { _ in }
        coordinator = nil
        // One screen for the whole run; reopening puts a new editor in it.
        let view = AnyView(DocumentTextView(model: model) { [weak self] coordinator in
            MainActor.assumeIsolated { self?.coordinator = coordinator }
        }.id(UUID()))
        // Laid over the library as a child of the window's root controller.
        let controller = UIHostingController(rootView: view)
        guard let root = Self.topController() else { throw FuzzFailure(message: "no window") }
        root.addChild(controller)
        controller.view.frame = root.view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.view.addSubview(controller.view)
        controller.didMove(toParent: root)
        host = controller
        for _ in 0..<100 where coordinator?.textView == nil { try? await Task.sleep(for: .milliseconds(20)) }
        guard let view = coordinator?.textView else { throw FuzzFailure(message: "editor never appeared: in window \(host?.viewIfLoaded?.window != nil)") }
        heldTextView = view
        // Not first responder by default: with the system keyboard attached, driving marked
        // text from here makes UIKit wait on the keyboard's task queue on the main thread
        // (`UIKeyboardTaskQueue waitUntilAllTasksAreFinished`), which can hang the run.
        if ProcessInfo.processInfo.arguments.contains("-debugFuzzKeyboard") { textView.becomeFirstResponder() }
        try? await Task.sleep(for: .milliseconds(100))
    }

    /// Closes the editor (saving, as leaving it does); `dismiss` also takes the screen away.
    func close(dismiss: Bool = false) async {
        model?.saveEverything()
        await model?.waitForWrites()
        heldTextView?.resignFirstResponder()
        host?.willMove(toParent: nil)
        host?.view.removeFromSuperview()
        host?.removeFromParent()
        host = nil
        heldTextView = nil
        coordinator = nil
        _ = dismiss
        try? await Task.sleep(for: .milliseconds(100))
    }

    static func topController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    // MARK: Random choices

    static let pieces = ["a", "hello ", "world", "안녕", "한국어 문장 ", "👍🏽", "👨‍👩‍👧", "🇰🇷", "漢字", "かな", "مرحبا ", "שלום ",
                         "e\u{301}", "\t", "  ", "*", "#", "-", "1.", "[]", "> ", "```", "x", "\n", "\n", "\n\n"]

    func randomText(_ count: Int? = nil, newlines: Bool = true) -> String {
        let n = count ?? Int.random(in: 1...5, using: &rng)
        var text = ""
        for _ in 0..<n {
            var piece = Self.pieces.randomElement(using: &rng)!
            if !newlines { piece = piece.replacingOccurrences(of: "\n", with: " ") }
            text += piece
        }
        return text
    }

    var length: Int { textView.textStorage.length }

    /// A location on a character boundary.
    func snap(_ location: Int) -> Int {
        let string = textView.textStorage.string as NSString
        guard location > 0, location < string.length else { return max(0, min(location, string.length)) }
        return string.rangeOfComposedCharacterSequence(at: location).location
    }

    func randomLocation() -> Int {
        if Int.random(in: 0..<3, using: &rng) == 0 { return randomParagraphStart() }
        return snap(Int.random(in: 0...length, using: &rng))
    }

    func randomParagraphStart() -> Int {
        let string = textView.textStorage.string as NSString
        var starts = [0]
        for i in 0..<string.length where string.character(at: i) == 10 { starts.append(i + 1) }
        return starts.randomElement(using: &rng)!
    }

    func randomRange() -> NSRange {
        let start = randomLocation()
        let rest = length - start
        let span = Int.random(in: 0..<10, using: &rng) == 0 ? rest : min(rest, Int.random(in: 0...30, using: &rng))
        let end = snap(start + max(0, span))
        return NSRange(location: start, length: max(0, end - start))
    }

    // MARK: Attachments

    func attachments() -> [BlockID: BlockContent] {
        var result: [BlockID: BlockContent] = [:]
        let storage = textView.textStorage
        let string = storage.string as NSString
        // Only a placeholder character holding the attachment is a strip; the attribute
        // left on other characters is not.
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let block = value as? DocumentBlockAttachment else { return }
            for index in range.location..<NSMaxRange(range) where string.character(at: index) == 0xFFFC {
                result[block.blockID] = block.blockContent
            }
        }
        return result
    }

    func attachments(in range: NSRange) -> Set<BlockID> {
        var result: Set<BlockID> = []
        guard range.length > 0 else { return result }
        textView.textStorage.enumerateAttribute(.attachment, in: range) { value, _, _ in
            if let block = value as? DocumentBlockAttachment { result.insert(block.blockID) }
        }
        return result
    }

    func attachmentRanges<T>(_ type: T.Type) -> [(NSRange, T)] {
        var result: [(NSRange, T)] = []
        let storage = textView.textStorage
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if let value = value as? T { result.append((range, value)) }
        }
        return result
    }

    // MARK: Operations

    /// Backspace as the keyboard sends it: the delegate is asked first (the text view only
    /// asks it itself while it is first responder).
    func deleteBackward() {
        let range = textView.selectedRange
        var target = range
        if range.length == 0 {
            guard range.location > 0 else { return }
            target = (textView.textStorage.string as NSString).rangeOfComposedCharacterSequence(at: range.location - 1)
        }
        if !textView.isFirstResponder,
           textView.delegate?.textView?(textView, shouldChangeTextIn: target, replacementText: "") == false { return }
        textView.deleteBackward()
    }

    func perform(_ op: String) async throws -> StepEffects {
        var effects = StepEffects()
        let coordinator = coordinator!
        let textView = textView
        func note(_ text: String) { trace.append("\(op) \(text)") }
        switch op {
        case "type":
            let at = randomLocation(), text = randomText()
            note("@\(at) \(text.debugDescription)")
            textView.selectedRange = NSRange(location: at, length: 0)
            coordinator.type(text)
        case "typeOver":
            let range = randomRange(), text = randomText(newlines: Bool.random(using: &rng))
            note("\(range) \(text.debugDescription)")
            effects.removable = attachments(in: range)
            textView.selectedRange = range
            coordinator.type(text)
        case "backspace", "returnKey":
            let at = op == "returnKey" || Bool.random(using: &rng) ? randomParagraphStart() : randomLocation()
            let count = Int.random(in: 1...3, using: &rng)
            note("@\(at) x\(count)")
            textView.selectedRange = NSRange(location: at, length: 0)
            for _ in 0..<count {
                if op == "returnKey" {
                    coordinator.type("\n")
                } else {
                    let cursor = textView.selectedRange.location
                    if cursor > 0 {
                        let previous = (textView.textStorage.string as NSString).rangeOfComposedCharacterSequence(at: cursor - 1)
                        effects.removable.formUnion(attachments(in: previous))
                    }
                    deleteBackward()
                    coordinator.textViewDidChange(textView)
                }
            }
        case "deleteRange":
            let range = randomRange()
            note("\(range)")
            effects.removable = attachments(in: range)
            textView.selectedRange = range
            deleteBackward()
            coordinator.textViewDidChange(textView)
        case "paste":
            let range = randomRange()
            let breaks = ["\n", "\n", "\n\n", "\r\n", "\u{2029}", "\r", "\u{2028}"]
            let text = (0..<Int.random(in: 1...4, using: &rng)).map { _ in randomText(newlines: false) }
                .joined(separator: breaks.randomElement(using: &rng)!)
            note("\(range) \(text.debugDescription)")
            effects.removable = attachments(in: range)
            if let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
               let end = textView.position(from: start, offset: range.length),
               let textRange = textView.textRange(from: start, to: end),
               textView.delegate?.textView?(textView, shouldChangeTextIn: range, replacementText: text) != false {
                textView.replace(textRange, withText: text)
            }
            coordinator.textViewDidChange(textView)
        case "compose":
            let range = Int.random(in: 0..<4, using: &rng) == 0 ? randomRange() : NSRange(location: randomLocation(), length: 0)
            let syllables = [["ㅎ", "하", "한"], ["ㄱ", "그", "글"], ["ㅁ", "마", "말"], ["ㅇ", "아", "안", "앉"]]
            let flushBySave = Int.random(in: 0..<4, using: &rng) == 0
            note("\(range) save \(flushBySave)")
            effects.removable = attachments(in: range)
            textView.selectedRange = range
            for _ in 0..<Int.random(in: 1...3, using: &rng) {
                for stage in syllables.randomElement(using: &rng)! {
                    textView.setMarkedText(stage, selectedRange: NSRange(location: (stage as NSString).length, length: 0))
                    coordinator.textViewDidChange(textView)
                }
                if flushBySave { break }
                textView.unmarkText()
                coordinator.textViewDidChange(textView)
            }
            if flushBySave {
                model.saveEverything()
            }
        case "shortcut":
            let at = randomParagraphStart()
            let shortcut = ["# ", "## ", "### ", "- ", "* ", "1. ", "[] ", "[ ] ", "[x] ", "> ", "```"].randomElement(using: &rng)!
            let text = shortcut + randomText(2, newlines: false)
            note("@\(at) \(text.debugDescription)")
            textView.selectedRange = NSRange(location: at, length: 0)
            coordinator.type(text)
        case "mark":
            let range = randomRange()
            let mark = TextMark.allCases.randomElement(using: &rng)!
            note("\(range) \(mark)")
            textView.selectedRange = range
            coordinator.toggle(mark)
        case "style":
            let range = randomRange()
            let style = TextStyle.allCases.randomElement(using: &rng)!
            note("\(range) \(style)")
            textView.selectedRange = range
            coordinator.setStyle(style)
        case "indent":
            let at = randomLocation(), delta = Bool.random(using: &rng) ? 1 : -1
            note("@\(at) \(delta)")
            textView.selectedRange = NSRange(location: at, length: 0)
            coordinator.indent(by: delta)
        case "check":
            let at = randomLocation()
            note("@\(at)")
            textView.selectedRange = NSRange(location: at, length: 0)
            coordinator.toggleChecked()
        case "sketch":
            let at = randomLocation()
            note("@\(at)")
            textView.selectedRange = NSRange(location: at, length: 0)
            coordinator.insertSketch(height: Double(Int.random(in: 80...300, using: &rng)))
        case "table":
            let at = randomLocation()
            note("@\(at)")
            textView.selectedRange = NSRange(location: at, length: 0)
            coordinator.insertTable()
        case "deleteBlock":
            let blocks = attachmentRanges(DocumentBlockAttachment.self)
            guard let (range, block) = blocks.randomElement(using: &rng) else { note("none"); break }
            note("\(range)")
            effects.removable = [block.blockID]
            textView.selectedRange = range
            deleteBackward()
            coordinator.textViewDidChange(textView)
        case "editTable":
            let tables = attachmentRanges(TableAttachment.self)
            guard let (_, table) = tables.randomElement(using: &rng) else { note("none"); break }
            if Int.random(in: 0..<4, using: &rng) == 0 {
                note("delete")
                effects.removable = [table.blockID]
                coordinator.setTable(table.blockID, nil)
            } else {
                var content = table.table
                let row = Int.random(in: 0..<content.rows.count, using: &rng)
                let column = Int.random(in: 0..<content.rows[row].count, using: &rng)
                content.rows[row][column] = randomText(2, newlines: false)
                note("cell \(row),\(column)")
                effects.changeable = [table.blockID]
                coordinator.setTable(table.blockID, content)
            }
        case "draw":
            let strips = attachmentRanges(SketchAttachment.self)
            guard let (_, strip) = strips.randomElement(using: &rng) else { note("none"); break }
            note("strokes \(strip.sketch.ink.strokes.count)")
            effects.changeable = [strip.blockID]
            let x = Double.random(in: 10...600, using: &rng), y = Double.random(in: 10...max(11, strip.sketch.height - 10), using: &rng)
            let points = (0..<12).map { i in
                PKStrokePoint(location: CGPoint(x: x + Double(i) * 6, y: y + Double(i % 3) * 4), timeOffset: Double(i) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            var drawing = PKDrawing(strip.sketch.ink)
            drawing.strokes.append(PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now)))
            if let canvas = strip.canvas {
                canvas.drawing = drawing
                if strip.sketch.ink.strokes.count != drawing.strokes.count { canvas.delegate?.canvasViewDrawingDidChange?(canvas) }
            } else {
                strip.sketch.ink = InkContent(drawing)
                strip.onChange?(strip)
            }
        case "undo", "redo":
            let count = Int.random(in: 1...5, using: &rng)
            note("x\(count)")
            effects.anything = true
            for _ in 0..<count {
                if op == "undo" { textView.undoManager?.undo() } else { textView.undoManager?.redo() }
                await settle()
            }
        case "writingTools":
            let range = randomRange()
            let rewrite = randomText(newlines: Bool.random(using: &rng))
            note("\(range) \(rewrite.debugDescription)")
            let before = model.note.documentItems
            FuzzWatchdog.mark("writingTools begin")
            coordinator.textViewWritingToolsWillBegin(textView)
            let start = model.note.documentItems
            textView.textStorage.replaceCharacters(in: range, with: rewrite)
            coordinator.textViewDidChange(textView)
            await settle()
            if model.note.documentItems != start { throw FuzzFailure(message: "writing tools edit taken in mid-session") }
            FuzzWatchdog.mark("writingTools end")
            coordinator.textViewWritingToolsDidEnd(textView)
            _ = before
        case "cut":
            let strips = attachmentRanges(DocumentBlockAttachment.self)
            guard let (range, _) = strips.randomElement(using: &rng) else { note("none"); break }
            let selection = NSRange(location: max(0, range.location - 2), length: min(length - max(0, range.location - 2), 5))
            textView.selectedRange = NSRange(location: snap(selection.location), length: snap(NSMaxRange(selection)) - snap(selection.location))
            note("\(textView.selectedRange)")
            guard let view = textView as? DocumentUITextView, view.selectionHoldsSketch else { break }
            if view.canPerformAction(#selector(UIResponderStandardEditActions.cut(_:)), withSender: nil) {
                throw FuzzFailure(message: "cut offered over a strip")
            }
            let text = NSAttributedString(attributedString: textView.attributedText)
            view.cut(nil)       // refused: never reaches the pasteboard
            if !textView.attributedText.isEqual(to: text) { throw FuzzFailure(message: "refused cut changed the text") }
        case "selectAllDelete":
            note("")
            effects.removable = Set(attachments().keys)
            textView.selectedRange = NSRange(location: 0, length: length)
            deleteBackward()
            coordinator.textViewDidChange(textView)
        case "saveMidEdit":
            note("")
            model.saveNow()
        case "remote":
            try await remoteEdit()
        case "reopen":
            note("")
            let before = Self.encoded(model.note).documentItems
            await close()
            try await open(try store.load(noteID))
            if model.note.documentItems != before {
                throw FuzzFailure(message: "reopened note differs: \(diff(before, model.note.documentItems))")
            }
        case "reload":
            note("")
            let before = model.note.documentItems
            coordinator.load()
            await settle()
            coordinator.textViewDidChange(textView)
            if model.note.documentItems != before {
                throw FuzzFailure(message: "reload changed blocks: \(diff(before, model.note.documentItems))")
            }
        case "export":
            note("")
            try exportCheck()
        case "long":
            let at = randomLocation()
            let word = Bool.random(using: &rng) ? "가나다라마바사아자차카타파하" : "abcdefghij"
            let text = String(repeating: word + (Bool.random(using: &rng) ? " " : ""), count: Int.random(in: 50...250, using: &rng))
            note("@\(at) \(text.count) chars")
            textView.selectedRange = NSRange(location: at, length: 0)
            if textView.delegate?.textView?(textView, shouldChangeTextIn: textView.selectedRange, replacementText: text) != false {
                textView.insertText(text)
            }
            coordinator.textViewDidChange(textView)
        default:
            break
        }
        return effects
    }

    /// `-debugFuzzUndoMemory`: `steps` random edits of a long document without clearing the
    /// undo history, then the bytes its attribute snapshots keep.
    func undoMemory() async {
        do {
            dir = URL.temporaryDirectory.appending(path: "FuzzUndoMemory-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            store = try NoteStore(directory: dir, coordinated: true)
            var note = Note.textDocument(title: "undo memory")
            let text = String(repeating: "가나다라마 abcde ", count: 40)
            _ = note.setDocument((0..<60).map { index in
                DocumentItem(content: .textBlock(TextBlockContent(index % 5 == 0 ? .heading2 : (index % 3 == 0 ? .bullet : .paragraph), text: text)))
            })
            noteID = note.id
            try store.save(note)
            try await open(note)
            textView.undoManager?.removeAllActions()
            await settle()
            let start = AttributeSnapshot.liveBytes
            let ops = ["type", "type", "backspace", "returnKey", "style", "mark"]
            for _ in 0..<steps {
                _ = try await perform(ops.randomElement(using: &rng)!)
                await settle()
            }
            print("[OpenInk] fuzz undo memory: \(length) characters, \(steps) steps, undo history \(AttributeSnapshot.liveBytes - start) bytes "
                  + "(whole \(AttributeSnapshot.wholeForDebug)), levelsOfUndo \(textView.undoManager?.levelsOfUndo ?? -1), memory \(DebugFuzzDocument.memoryMB()) MB")
            await close(dismiss: true)
            try? FileManager.default.removeItem(at: dir)
        } catch {
            print("[OpenInk] fuzz undo memory FAIL: \(error)")
        }
    }

    /// Another device changes the note on disk (a paragraph added); the next save merges it in.
    func remoteEdit() async throws {
        model.saveNow()
        await model.waitForWrites()
        let other = try NoteStore(directory: dir, coordinated: true)
        var remote = try other.load(noteID)
        var items = remote.documentItems
        remoteCount += 1
        let marker = "REMOTE\(remoteCount)"
        let index = Int.random(in: 0...items.count, using: &rng)
        items.insert(DocumentItem(content: .textBlock(TextBlockContent(.paragraph, text: marker))), at: index)
        remote.setDocument(items)
        remote.updatedAt = .now
        try other.save(remote)
        trace.append("remote \(marker) at \(index)")
        // A local edit, then the save that merges.
        textView.selectedRange = NSRange(location: randomLocation(), length: 0)
        coordinator!.type("L")
        model.saveNow()
        await model.waitForWrites()
        for _ in 0..<20 where !textView.text.contains(marker) { try? await Task.sleep(for: .milliseconds(20)) }
        let inModel = model.note.documentPlainText.contains(marker)
        let inView = textView.text.contains(marker)
        if !inModel || !inView { throw FuzzFailure(message: "remote paragraph lost: model \(inModel) view \(inView)") }
    }

    // MARK: Checks

    static func encoded(_ note: Note) -> Note {
        (try? JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))) ?? note
    }

    /// A block's content as saved (ink points are stored as Float32, 0019): a note reloaded
    /// from disk (a merge) has it so.
    static func encoded(_ content: BlockContent) -> BlockContent {
        (try? JSONDecoder().decode(BlockContent.self, from: JSONEncoder().encode(content))) ?? content
    }

    func describe(_ item: DocumentItem) -> String {
        let id = String(item.id.description.prefix(4))
        switch item.content {
        case .textBlock(let block):
            let runs = block.runs.map { run in run.marks.isEmpty ? run.text : "[\(run.marks.map(\.rawValue).sorted().joined(separator: ","))]\(run.text)" }
            return "\(id):\(block.style.rawValue)\(block.indent > 0 ? "+\(block.indent)" : "")\(block.checked ? "✓" : "") \(runs.joined(separator: "|").debugDescription)"
        case .sketch(let sketch): return "\(id):sketch \(sketch.ink.strokes.count)"
        case .table: return "\(id):table"
        default: return "\(id):other"
        }
    }

    func diff(_ a: [DocumentItem], _ b: [DocumentItem]) -> String {
        guard let index = Array(zip(a, b)).firstIndex(where: { $0 != $1 }) ?? (a.count != b.count ? min(a.count, b.count) : nil) else { return "same" }
        let left = index < a.count ? describe(a[index]) : "—", right = index < b.count ? describe(b[index]) : "—"
        return "count \(a.count)/\(b.count), #\(index): \(left.prefix(120)) ≠ \(right.prefix(120))"
    }

    func check(before: [BlockID: BlockContent], effects: StepEffects, op: String) throws {
        let items = model.note.documentItems
        // The model holds what the view shows.
        let viewItems = coordinator!.debugItems()
        if viewItems != items { throw FuzzFailure(message: "view≠model: \(diff(viewItems, items))") }
        // Each block is one paragraph of the view, in order; no line breaks inside a block.
        let modelText = items.map { item -> String in
            if case .textBlock(let block) = item.content { return block.text }
            return "\u{FFFC}"
        }.joined(separator: "\n")
        if modelText != textView.textStorage.string {
            let view = textView.textStorage.string
            let index = Array(zip(modelText, view)).firstIndex { $0 != $1 } ?? min(modelText.count, view.count)
            throw FuzzFailure(message: "view text≠model text at \(index): model \(String(modelText.dropFirst(max(0, index - 10)).prefix(30)).debugDescription) view \(String(view.dropFirst(max(0, index - 10)).prefix(30)).debugDescription)")
        }
        for item in items {
            if case .textBlock(let block) = item.content,
               block.text.unicodeScalars.contains(where: { "\n\r\u{2029}\u{FFFC}".unicodeScalars.contains($0) }) {
                throw FuzzFailure(message: "line break or placeholder inside a block: \(describe(item))")
            }
        }
        if Set(items.map(\.id)).count != items.count { throw FuzzFailure(message: "duplicate block ids") }
        // Reloading the view from the model gives the same blocks, ids included.
        let text = NSMutableAttributedString(attributedString: DocumentText.attributedText(items))
        let reloaded = DocumentText.items(of: text, typing: nil, override: DocumentText.trailingOverride(items, in: text))
        if reloaded != items { throw FuzzFailure(message: "reload would change blocks: \(diff(items, reloaded))") }
        // Strips and tables go only when deleted, and change only when edited.
        guard !effects.anything else { return }
        let after = attachments()
        for (id, content) in before {
            if let now = after[id] {
                if now != content, Self.encoded(now) != Self.encoded(content), !effects.changeable.contains(id) { throw FuzzFailure(message: "strip/table \(id.description.prefix(4)) changed") }
            } else if !effects.removable.contains(id) {
                throw FuzzFailure(message: "strip/table \(id.description.prefix(4)) lost")
            }
        }
        _ = op
    }

    func startSegment() async {
        // The text view registers its typing step lazily: let it, then clear again.
        textView.undoManager?.removeAllActions()
        await settle()
        textView.undoManager?.removeAllActions()
        segmentStart = model.note.documentItems
        if verbose { print("[OpenInk] fuzz segment start") }
        segmentOps = 0
        segmentLength = Int.random(in: 4...25, using: &rng)
    }

    /// Undoes everything since the stretch began, then redoes it.
    func finishSegment() async throws {
        guard let undoManager = textView.undoManager else { return }
        // Steps undone last are part of the stretch too: redo them first.
        var pending = 0
        while undoManager.canRedo, pending < 2000 {
            FuzzWatchdog.mark("pending redo \(pending)")
            undoManager.redo(); pending += 1; await Task.yield()
        }
        await settle()
        let end = model.note.documentItems
        var undos = 0
        while undoManager.canUndo, undos < 2000 {
            FuzzWatchdog.mark("undo \(undos)")
            if verbose { print("[OpenInk] fuzz undo-all undo \(undos + 1) len \(length) name \(undoManager.undoActionName)") }
            undoManager.undo(); undos += 1
            await Task.yield()
            if verbose {
                print("[OpenInk] fuzz undo-all \(undos) view \(textView.textStorage.string.debugDescription) "
                      + "items \(model.note.documentItems.map { describe($0) }.joined(separator: " ¦ "))")
            }
        }
        await settle()
        let undone = model.note.documentItems
        let view = coordinator!.debugItems()
        if view != undone { throw FuzzFailure(message: "after undo-all view≠model: \(diff(view, undone))") }
        if !Self.sameContent(undone, segmentStart) {
            throw FuzzFailure(message: "undo-all (\(undos)) ≠ start: \(diff(segmentStart, undone))")
        }
        var redos = 0
        while undoManager.canRedo, redos < 2000 {
            FuzzWatchdog.mark("redo \(redos)")
            undoManager.redo(); redos += 1
            await Task.yield()
        }
        await settle()
        let redone = model.note.documentItems
        if coordinator!.debugItems() != redone { throw FuzzFailure(message: "after redo-all view≠model: \(diff(coordinator!.debugItems(), redone))") }
        if !Self.sameContent(redone, end) {
            throw FuzzFailure(message: "redo-all (\(redos)) ≠ end: \(diff(end, redone))")
        }
        trace.append("undo/redo \(undos)/\(redos) ok")
    }

    /// Same blocks: contents equal, strips and tables with the same ids (paragraph ids may be new).
    static func sameContent(_ a: [DocumentItem], _ b: [DocumentItem]) -> Bool {
        guard a.count == b.count else { return false }
        // `-debugFuzzUndoText`: undo only has to bring back the text, strips and tables
        // (paragraph styles and marks of text put back by undo are a known gap).
        let textOnly = ProcessInfo.processInfo.arguments.contains("-debugFuzzUndoText")
        return zip(a, b).allSatisfy { x, y in
            if case .textBlock(let one) = x.content {
                if textOnly, case .textBlock(let other) = y.content { return one.text == other.text }
                return x.content == y.content
            }
            return x == y
        }
    }

    func saveCheck() async throws {
        model.saveNow()
        await model.waitForWrites()
        let loaded = try store.load(noteID)
        let expected = Self.encoded(model.note).documentItems
        if loaded.documentItems != expected { throw FuzzFailure(message: "saved≠model: \(diff(expected, loaded.documentItems))") }
        if loaded.formatVersion != 9 { throw FuzzFailure(message: "format \(loaded.formatVersion)") }
    }

    func exportCheck() throws {
        let note = model.note
        let plain = DocumentRender.plainText(note), markdown = DocumentRender.markdown(note)
        for item in note.documentItems {
            guard case .textBlock(let block) = item.content else { continue }
            if !block.text.isEmpty, !plain.contains(block.text) { throw FuzzFailure(message: "text export misses \(describe(item))") }
            for run in block.runs where !markdown.contains(run.text) {
                throw FuzzFailure(message: "markdown misses \(run.text.debugDescription)")
            }
        }
        let pdf = DocumentRender.pdf(note)
        guard pdf.pages >= 1, pdf.data.starts(with: Data("%PDF".utf8)), let document = PDFDocument(data: pdf.data) else {
            throw FuzzFailure(message: "pdf export failed")
        }
        // Every paragraph of plain Latin letters is in the PDF's text. Only its Latin letters are
        // compared: PDFKit may give emoji from another line in the middle of a paragraph.
        let pdfText = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined().filter { $0.isASCII && $0.isLetter }
        for item in note.documentItems {
            guard case .textBlock(let block) = item.content else { continue }
            let latin = block.text.filter { !$0.isWhitespace }
            guard latin.count >= 3, latin.allSatisfy({ $0.isASCII && $0.isLetter }) else { continue }
            if !pdfText.contains(latin) {
                // Where the PDF's text parts from the paragraph.
                var common = 0
                if let start = pdfText.range(of: latin.prefix(20)) {
                    let found = pdfText[start.lowerBound...]
                    common = zip(found, latin).prefix { $0 == $1 }.count
                    let from = found.index(found.startIndex, offsetBy: max(0, common - 10))
                    throw FuzzFailure(message: "pdf misses \(latin.prefix(40)) (\(pdf.pages) pages, \(latin.count) letters): "
                                      + "same for \(common), then pdf \(String(found[from...].prefix(30)).debugDescription)")
                }
                throw FuzzFailure(message: "pdf misses \(latin.prefix(40)) (\(pdf.pages) pages)")
            }
        }
    }
}
#endif
