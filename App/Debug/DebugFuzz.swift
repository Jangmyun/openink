#if DEBUG
import Foundation
import OpenInkCore
import PencilKit
import UIKit

/// `-debugFuzz <seed> <steps>` (with `-sampleLibrary`): random, interleaved
/// edits through the same document and library calls the editor and the
/// library screen make, in a temporary store. After each step it checks that
/// undoing everything and redoing it comes back to the same note, that a
/// save and reload matches what's in memory, and that the library stays
/// whole (every note and folder reachable, no folder cycles, ranks finite and
/// unique per place, nothing lost across a reload). Logs
/// `[OpenInk] fuzz FAIL seed … step … op …` or a PASS summary. Never touches
/// the user's notes. Optional `-debugFuzzSeeds <n>` runs n seeds from `seed`.
private func fuzzLog(_ line: String) {
    print(line)
    fflush(stdout)
}

@MainActor
struct DebugFuzz {
    static func runIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-debugRenderRace") { Task { await renderRace() } }
        // Just the undo checks the fuzz led to (also part of -debugSelfTest).
        if arguments.contains("-debugUndoChecks") { Task { await DebugSelfTest.runPageUndo(); DebugSelfTest.runTextUndo() } }
        guard let index = arguments.firstIndex(of: "-debugFuzz"), index + 2 < arguments.count,
              let seed = UInt64(arguments[index + 1]), let steps = Int(arguments[index + 2]) else { return }
        let seeds = arguments.firstIndex(of: "-debugFuzzSeeds").flatMap { Int(arguments[$0 + 1]) } ?? 1
        // `-debugFuzzList 33,52,163`: just these seeds (in place of the range).
        let list = arguments.firstIndex(of: "-debugFuzzList").flatMap { index in
            arguments[index + 1].split(separator: ",").compactMap { UInt64($0) }
        }
        Task {
            let sort = UserDefaults.standard.string(forKey: "librarySort")
            let foldersFirst = UserDefaults.standard.object(forKey: "libraryFoldersFirst")
            var passed = 0, failed = 0
            let start = Date()
            for s in list ?? Array(seed..<(seed + UInt64(seeds))) {
                let run = DebugFuzz(seed: s)
                if await run.run(steps: steps) { passed += 1 } else { failed += 1 }
            }
            UserDefaults.standard.set(sort, forKey: "librarySort")
            UserDefaults.standard.set(foldersFirst, forKey: "libraryFoldersFirst")
            fuzzLog("[OpenInk] fuzz DONE seeds \(list.map { "\($0)" } ?? "\(seed)..<\(seed + UInt64(seeds))") steps \(steps): \(passed) PASS, \(failed) FAIL in \(Int(Date().timeIntervalSince(start))) s")
        }
    }

    /// Renders ink and reads handwriting on several background threads at
    /// once (a closed note's recognition while another note saves its
    /// thumbnail) and logs whether every job finishes.
    static func renderRace() async {
        var r = Random(state: 42)
        let strokes = (0..<300).map { i -> PKStroke in
            let x = r.double(0, 2000), y = r.double(0, 2000)
            let points = (0..<20).map { j in
                PKStrokePoint(location: CGPoint(x: x + Double(j) * 5, y: y + sin(Double(j)) * 10), timeOffset: Double(j) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(i % 2 == 0 ? .pen : .pencil, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        }
        let drawing = PKDrawing(strokes: strokes)
        for (name, jobs, ocrEvery, kind, gcd) in [("ocr+paper", 12, 3, 0, true), ("ocr+thumb", 12, 3, 3, true)] {
            let start = Date()
            let finished = Counter()
            for job in 0..<jobs {
                Task.detached(priority: .utility) {
                    if ocrEvery > 0, job % ocrEvery == 0 {
                        if gcd {
                            // As notes recognize their ink.
                            _ = await HandwritingRecognizer.offPool { HandwritingRecognizer.recognize(drawing, pages: nil) }
                        } else {
                            _ = HandwritingRecognizer.recognize(drawing, pages: nil)
                        }
                    } else if kind == 0 {
                        _ = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300)).pngData { context in
                            PaperRenderer.draw(.default, pages: nil, visible: CGRect(x: 0, y: 0, width: 800, height: 600), scale: 0.5,
                                               size: CGSize(width: 400, height: 300), in: context.cgContext)
                        }
                    } else if kind == 3 {
                        _ = Thumbnail.png(for: drawing, paper: .default)
                    } else {
                        UITraitCollection(userInterfaceStyle: kind == 1 ? .light : .dark).performAsCurrent {
                            _ = drawing.image(from: CGRect(x: 0, y: 0, width: 800, height: 600), scale: 1)
                        }
                    }
                    await finished.add()
                }
            }
            for tick in 0..<300 {
                if await finished.value == jobs { break }
                if tick % 50 == 49 { fuzzLog("[OpenInk] render race \(name) \(await finished.value)/\(jobs) after \(tick / 10 + 1) s") }
                try? await Task.sleep(for: .milliseconds(100))
            }
            let done = await finished.value
            fuzzLog("[OpenInk] render race \(name) \(done == jobs ? "PASS" : "FAIL"): \(done)/\(jobs) in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
            if done != jobs { return }
        }
    }

    @MainActor final class Flag { var done = false }

    static func waitWrites(_ document: NoteDocument) async -> Bool {
        let start = Date(), flag = Flag()
        Task { await document.waitForWrites(); flag.done = true }
        while !flag.done {
            if Date().timeIntervalSince(start) > 20 { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    actor Counter {
        var value = 0
        func add() { value += 1 }
    }

    // MARK: State

    struct Random {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func int(_ range: Range<Int>) -> Int { range.lowerBound + Int(next() % UInt64(max(range.count, 1))) }
        mutating func double(_ low: Double, _ high: Double) -> Double { low + (high - low) * Double(next() % 1_000_000) / 1_000_000 }
        mutating func chance(_ p: Double) -> Bool { double(0, 1) < p }
        mutating func pick<T>(_ items: [T]) -> T? { items.isEmpty ? nil : items[int(0..<items.count)] }
    }

    /// Everything undo should restore, compared exactly.
    struct State: Equatable {
        var drawing: PKDrawing
        var images: [CanvasImage]
        var texts: [CanvasText]
        var tables: [CanvasTable]
        var maths: [CanvasMath]
        var items: [CanvasItem]
        var tapes: [CanvasTape]
        var frames: [CanvasFrame]
        var pageCount: Int

        @MainActor init(_ d: NoteDocument) {
            // Objects by id: a note stores them unordered and loads them by id,
            // so undo putting a text box back at the end isn't a difference (seed 95).
            drawing = d.debugDrawing; images = d.images.sorted { $0.id.description < $1.id.description }
            texts = d.texts.sorted { $0.id.description < $1.id.description }
            tables = d.tables.sorted { $0.id.description < $1.id.description }
            maths = d.maths.sorted { $0.id.description < $1.id.description }
            items = d.items.sorted { $0.id.description < $1.id.description }
            tapes = d.tapes.sorted { $0.id.description < $1.id.description }
            frames = d.frames; pageCount = d.pageCount
        }

        func summary() -> String {
            "strokes \(drawing.strokes.count) images \(images.count) texts \(texts.count) tables \(tables.count) items \(items.count) tapes \(tapes.count) frames \(frames.count) pages \(pageCount)"
        }
    }

    // MARK: Run

    static let verbose = ProcessInfo.processInfo.arguments.contains("-debugFuzzVerbose")
    /// `-debugFuzzRemote`: the store is synced (coordinated) and "another
    /// device" writes strokes, titles and tags into notes, open or closed.
    static let remote = ProcessInfo.processInfo.arguments.contains("-debugFuzzRemote")
    var remoteCount = 0
    var random: Random
    let seed: UInt64
    var library: Library!
    var store: NoteStore!
    var document: NoteDocument?
    var undo = UndoManager()
    /// State when the undo history was last empty.
    var baseline: State?
    var step = 0
    var op = ""
    var failure: String?
    var clipboard: [PKStroke] = []
    var opCounts: [String: Int] = [:]
    /// The last steps, for the failure log.
    var trace: [String] = []

    init(seed: UInt64) {
        self.seed = seed
        random = Random(state: seed &* 0x2545_F491_4F6C_DD1D)
    }

    func run(steps: Int) async -> Bool {
        var me = self
        return await me.go(steps: steps)
    }

    private mutating func go(steps: Int) async -> Bool {
        let started = Date()
        let dir = URL.temporaryDirectory.appending(path: "fuzz-\(seed)-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            store = try NoteStore(directory: dir, coordinated: Self.remote)
            library = Library(store: store)
            library.sort = .manual
            _ = library.createFolder(named: "A", in: nil)
            _ = library.create(.infinite)
            _ = library.createPageNote(size: PageLayout.a4, paper: .default, in: nil)
            await open(library.notes.first!.id)
        } catch {
            fuzzLog("[OpenInk] fuzz FAIL seed \(seed) setup: \(error)")
            return false
        }
        var slowest = (0.0, "")
        for s in 0..<steps {
            step = s
            let mark = Date()
            defer { let t = Date().timeIntervalSince(mark); if t > slowest.0 { slowest = (t, op) } }
            await randomStep()
            trace.append("\(s):\(op)[u\(undo.canUndo ? 1 : 0)r\(undo.canRedo ? 1 : 0) \(document.map { State($0).summary() } ?? "-")]")
            if trace.count > 12 { trace.removeFirst() }
            if s % 50 == 49 { fuzzLog("[OpenInk] fuzz progress seed \(seed) step \(s)") }
            let full = random.chance(0.1)
            if Self.verbose { fuzzLog("[OpenInk] fuzz check \(full)") }
            if failure == nil { await check(full: full) }
            if let failure {
                fuzzLog("[OpenInk] fuzz FAIL seed \(seed) step \(step) op \(op): \(failure) TRACE \(trace.joined(separator: " → "))")
                undo.beginUndoGrouping(); document?.close(); undo.endUndoGrouping()
                return false
            }
        }
        if let document {
            undo.beginUndoGrouping(); document.close(); undo.endUndoGrouping()
            if !(await Self.waitWrites(document)) { fuzzLog("[OpenInk] fuzz FAIL seed \(seed) end: HANG: save didn't finish in 20 s"); return false }
        }
        let counts = opCounts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        fuzzLog("[OpenInk] fuzz PASS seed \(seed) steps \(steps) in \(Int(Date().timeIntervalSince(started))) s (slowest \(slowest.1) \(String(format: "%.2f", slowest.0)) s) notes \(library.notes.count) folders \(library.folders.count): \(counts)")
        return true
    }

    private mutating func fail(_ message: String) {
        if failure == nil { failure = message }
    }

    // MARK: Opening

    private mutating func open(_ id: UUID) async {
        if let document {
            undo.beginUndoGrouping(); document.close(); undo.endUndoGrouping()
            if !(await Self.waitWrites(document)) { return fail("HANG: save didn't finish in 20 s") }
            library.didClose(document.note.id)
        }
        guard let note = try? store.load(id) else { return fail("can't load \(id)") }
        let library = library!
        let doc = NoteDocument(note: note, store: store) { library.didSave($0) }
        undo = UndoManager()
        undo.groupsByEvent = false
        undo.levelsOfUndo = 0
        let manager = undo
        doc.undoManager = { manager }
        library.didOpen(id)
        document = doc
        baseline = State(doc)
    }

    // MARK: Canvas stand-in

    /// What the canvas does: replaces the drawing as one undoable step and reports it.
    private func setInk(_ drawing: PKDrawing) {
        guard let document else { return }
        let previous = document.debugDrawing
        document.drawingChanged(drawing)
        let manager = undo
        manager.registerUndo(withTarget: document) { doc in
            MainActor.assumeIsolated { Self.restoreInk(doc, to: previous, from: drawing, manager: manager) }
        }
    }

    private static func noop(_ doc: NoteDocument, _ manager: UndoManager) {
        manager.registerUndo(withTarget: doc) { doc in MainActor.assumeIsolated { noop(doc, manager) } }
    }

    private static func restoreInk(_ doc: NoteDocument, to drawing: PKDrawing, from current: PKDrawing, manager: UndoManager) {
        doc.drawingChanged(drawing)
        manager.registerUndo(withTarget: doc) { doc in
            MainActor.assumeIsolated { restoreInk(doc, to: current, from: drawing, manager: manager) }
        }
    }

    private mutating func stroke() -> PKStroke {
        let types: [PKInk.InkType] = [.pen, .pencil, .marker, .monoline, .fountainPen, .watercolor, .crayon]
        let colors: [UIColor] = [.black, .red, .blue, UIColor(red: 0.2, green: 0.7, blue: 0.3, alpha: 1), .orange]
        let width = random.double(1, 12)
        let start = point()
        var p = start
        var points: [PKStrokePoint] = []
        let count = random.int(2..<40)
        for i in 0..<count {
            p.x += random.double(-15, 25); p.y += random.double(-15, 15)
            points.append(PKStrokePoint(location: p, timeOffset: Double(i) * 0.01, size: CGSize(width: width, height: width),
                                        opacity: 1, force: random.double(0.2, 1), azimuth: 0, altitude: .pi / 2))
        }
        return PKStroke(ink: PKInk(random.pick(types)!, color: random.pick(colors)!),
                        path: PKStrokePath(controlPoints: points, creationDate: .now))
    }

    /// A point where things go: the visible area of an infinite note, or a page.
    private mutating func point() -> CGPoint {
        if let document, let layout = document.pageLayout {
            let page = random.int(0..<max(document.pageCount, 1))
            let frame = layout.frame(ofPage: page)
            return CGPoint(x: random.double(frame.minX + 20, frame.maxX - 60), y: random.double(frame.minY + 20, frame.maxY - 60))
        }
        return CGPoint(x: random.double(-300, 1500), y: random.double(-300, 2000))
    }

    private mutating func rect() -> CGRect {
        let a = point()
        return CGRect(x: a.x - 200, y: a.y - 200, width: random.double(100, 900), height: random.double(100, 900))
    }

    // MARK: Steps

    private mutating func randomStep() async {
        let ops: [(String, Int)] = [
            ("draw", 14), ("erase", 4), ("pixelErase", 3), ("lassoMove", 6), ("lassoStyle", 3), ("lassoCopyPaste", 3),
            ("lassoDuplicate", 2), ("lassoDelete", 2), ("lassoText", 1), ("shape", 3), ("undo", 7), ("redo", 4),
            ("image", 3), ("imageMove", 3), ("imageEdit", 3), ("imageRotate", 2), ("imageDelete", 1), ("text", 3),
            ("textEdit", 2), ("pasteText", 1), ("sticky", 2), ("itemEdit", 2), ("itemMove", 2), ("itemDelete", 1),
            ("stamp", 2), ("tape", 2), ("tapeToggle", 2), ("tapeErase", 1), ("table", 2), ("tableEdit", 2),
            ("tableMove", 1), ("frame", 2), ("frameEdit", 2), ("page", 3), ("save", 2), ("reopen", 2), ("switchNote", 2),
            ("library", 12), ("libraryOpen", 4)
        ] + (Self.remote ? [("remote", 6)] : [])
        let total = ops.reduce(0) { $0 + $1.1 }
        var roll = random.int(0..<total)
        var name = ops[0].0
        for (candidate, weight) in ops {
            if roll < weight { name = candidate; break }
            roll -= weight
        }
        op = name
        opCounts[name, default: 0] += 1
        if Self.verbose { fuzzLog("[OpenInk] fuzz step \(seed)/\(step) \(name)") }
        switch name {
        case "undo", "redo": undoBurst(redo: name == "redo")
        case "save": await saveAndReload()
        case "reopen":
            if let id = document?.note.id {
                // Closing finishes the text box being edited (a blank one goes away), as saving does.
                if let document, let editing = document.editingText { undo.beginUndoGrouping(); document.endText(editing); undo.endUndoGrouping() }
                let before = document.map(State.init)
                await open(id)
                if let before, let document { compareLoaded(before, State(document), what: "reopen") }
            }
        case "switchNote":
            if let id = random.pick(library.notes.map(\.id)) { await open(id) }
        case "library": libraryStep()
        case "libraryOpen": libraryOnOpenNote()
        case "remote": await remoteStep()
        default:
            undo.beginUndoGrouping()
            // A step that changes nothing still leaves a group; a no-op that
            // re-registers itself keeps undo and redo counts symmetric.
            if let document { Self.noop(document, undo) }
            editStep(name)
            undo.endUndoGrouping()
            if !undo.canUndo { baseline = document.map(State.init) }
        }
    }

    private mutating func undoBurst(redo: Bool) {
        guard let document else { return }
        if let editing = document.editingText { undo.beginUndoGrouping(); document.endText(editing); undo.endUndoGrouping() }
        let count = random.chance(0.3) ? 50 : random.int(1..<5)
        for _ in 0..<count {
            if redo { guard undo.canRedo else { break }; undo.redo() } else { guard undo.canUndo else { break }; undo.undo() }
        }
    }

    private mutating func editStep(_ name: String) {
        guard let document else { return }
        let drawing = document.debugDrawing
        switch name {
        case "draw":
            var next = drawing
            next.strokes.append(stroke())
            setInk(next)
        case "erase":
            guard !drawing.strokes.isEmpty else { return }
            var next = drawing
            next.strokes.remove(at: random.int(0..<drawing.strokes.count))
            setInk(next)
            // The eraser also takes tapes and stamps it passes over.
            if random.chance(0.3), let mark = random.pick(document.tapes.map(\.id) + document.stamps.map(\.id)) {
                document.eraseMarks([mark])
            }
        case "pixelErase":
            guard !drawing.strokes.isEmpty else { return }
            let index = random.int(0..<drawing.strokes.count)
            let stroke = drawing.strokes[index]
            let points = Array(stroke.path)
            var pieces: [PKStroke] = []
            if points.count > 4 {
                let cut = random.int(1..<(points.count - 2))
                for range in [0..<cut, (cut + 1)..<points.count] where range.count > 1 {
                    pieces.append(PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: Array(points[range]), creationDate: stroke.path.creationDate),
                                           transform: stroke.transform, mask: stroke.mask))
                }
            }
            var strokes = drawing.strokes
            strokes.replaceSubrange(index...index, with: pieces)
            var next = drawing
            next.strokes = strokes
            setInk(next)
        case "lassoMove", "lassoStyle", "lassoCopyPaste", "lassoDuplicate", "lassoDelete", "lassoText":
            lasso(name)
        case "shape":
            // Draw and hold: the new stroke is replaced by its clean shape.
            var shapeStroke = stroke()
            let center = point()
            let r = random.double(20, 200)
            let points = (0...40).map { i -> PKStrokePoint in
                let t = Double(i) / 40 * 2 * .pi
                return PKStrokePoint(location: CGPoint(x: center.x + r * cos(t) * random.double(0.97, 1.03), y: center.y + r * sin(t) * random.double(0.97, 1.03)),
                                     timeOffset: Double(i) * 0.01, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            if random.chance(0.6) { shapeStroke = PKStroke(ink: shapeStroke.ink, path: PKStrokePath(controlPoints: points, creationDate: .now)) }
            var next = drawing
            next.strokes.append(shapeStroke.snappedToShape() ?? shapeStroke)
            setInk(next)
        case "image":
            let size = CGSize(width: random.double(20, 900), height: random.double(20, 900))
            let image = UIGraphicsImageRenderer(size: size).image { context in
                UIColor(hue: random.double(0, 1), saturation: 0.7, brightness: 0.9, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            document.addImage(image, at: point())
        case "imageMove":
            guard let image = random.pick(document.images) else { return }
            let start = image.frame
            let p = point()
            let scale = random.double(0.3, 2)
            document.moveImage(image.id, to: CGRect(x: p.x, y: p.y, width: start.width * scale, height: start.height * scale))
            document.imageMoved(image.id, from: start)
        case "imageRotate":
            guard let image = random.pick(document.images) else { return }
            let start = image.edits.rotation
            document.rotateImage(image.id, to: random.double(-720, 720))
            document.imageRotated(image.id, from: start)
        case "imageEdit":
            guard let image = random.pick(document.images) else { return }
            var edits = image.edits
            if random.chance(0.5) {
                let w = random.double(0.1, 1), h = random.double(0.1, 1)
                edits.crop = Rect(x: random.double(0, 1 - w), y: random.double(0, 1 - h), width: w, height: h)
            }
            if random.chance(0.3) { edits.crop = nil }
            if random.chance(0.4) { edits.opacity = random.double(0.05, 1) }
            if random.chance(0.3) { edits.rotation = Double(random.int(0..<4) * 90) }
            if random.chance(0.3) { edits.border = random.chance(0.5) ? ImageBorder(color: ImageBorder.colors.last!, width: ImageBorder.widths.last!) : nil }
            if random.chance(0.3) { edits.cornerRadius = random.double(0, 0.5) }
            document.setImageEdits(image.id, edits)
        case "imageDelete":
            guard let image = random.pick(document.images) else { return }
            document.deleteImage(image.id)
        case "text":
            document.addText(at: point())
            if let id = document.editingText {
                document.changeText(id, to: random.chance(0.15) ? "  " : "fuzz \(random.int(0..<1000))")
                if random.chance(0.3) { document.setTextFontSize(id, random.double(8, 60)) }
                if random.chance(0.2) { document.setTextStyle(id, random.chance(0.5) ? .code : nil) }
                if random.chance(0.7) { document.endText(id) }
            }
        case "textEdit":
            guard let text = random.pick(document.texts) else { return }
            document.editText(text.id)
            if random.chance(0.6) { document.changeText(text.id, to: random.chance(0.2) ? "" : text.text + " +") }
            if random.chance(0.4) { document.moveText(text.id, to: point()) }
            if random.chance(0.8) { document.endText(text.id) } else { document.editText(nil) }
        case "pasteText":
            _ = document.pasteText(random.chance(0.1) ? " \n " : "pasted \(random.int(0..<100))\nline", at: point())
        case "sticky":
            _ = document.addItem(.sticky(StickyContent(text: "s\(random.int(0..<99))", color: random.pick(StickyContent.colors)!)),
                                 at: point(), undoName: "sticky")
        case "itemEdit":
            guard let item = random.pick(document.items), case .sticky(var sticky) = item.content else { return }
            sticky.text += "!"
            sticky.color = random.pick(StickyContent.colors)!
            document.setItem(item.id, .sticky(sticky))
        case "itemMove":
            guard let item = random.pick(document.items) else { return }
            let start = item.origin
            document.moveItem(item.id, to: point())
            document.itemMoved(item.id, from: start)
        case "itemDelete":
            guard let item = random.pick(document.items) else { return }
            document.deleteItem(item.id)
        case "stamp":
            let target = random.chance(0.3) ? (random.pick(document.stamps).map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? point()) : point()
            document.stamp(StampContent(symbol: random.pick(StampContent.symbols)!, size: random.pick([24.0, 40, 64])!), at: target)
        case "tape":
            let a = point()
            let points = (0..<random.int(1..<8)).map { i in CGPoint(x: a.x + Double(i) * random.double(5, 40), y: a.y + random.double(-20, 20)) }
            _ = document.addTape(through: points, width: random.double(8, 40), color: random.pick(TapeContent.colors)!)
        case "tapeToggle":
            if random.chance(0.3) { document.setAllTapes(revealed: random.chance(0.5)) } else if let tape = random.pick(document.tapes) {
                document.toggleTape(tape.id)
            }
        case "tapeErase":
            if let tape = random.pick(document.tapes) {
                if random.chance(0.5) { document.eraseMarks([tape.id]) } else {
                    let a = point()
                    document.reshapeTape(tape.id, through: [a, CGPoint(x: a.x + 100, y: a.y + 50)])
                }
            }
        case "table":
            _ = document.addTable(at: point())
        case "tableEdit":
            guard let table = random.pick(document.tables) else { return }
            var content = table.content
            if random.chance(0.5) {
                content.rows.append(Array(repeating: "r", count: content.columnWidths.count))
            } else if !content.rows.isEmpty, !content.columnWidths.isEmpty {
                let r = random.int(0..<content.rows.count), c = random.int(0..<content.columnWidths.count)
                if c < content.rows[r].count { content.rows[r][c] = "cell \(random.int(0..<100))" }
            }
            document.setTable(table.id, content)
        case "tableMove":
            guard let table = random.pick(document.tables) else { return }
            if random.chance(0.3) { document.deleteTable(table.id); return }
            let start = table.origin
            document.moveTable(table.id, to: point())
            document.tableMoved(table.id, from: start)
        case "frame":
            document.addFrame(rect())
        case "frameEdit":
            guard let frame = random.pick(document.frames) else { return }
            switch random.int(0..<4) {
            case 0: document.renameFrame(frame.id, to: random.chance(0.2) ? " " : "F\(random.int(0..<50))")
            case 1: document.resizeFrame(frame.id, to: CGSize(width: random.double(-50, 900), height: random.double(-50, 900)))
            case 2: document.moveFrame(frame.id, by: CGPoint(x: random.double(-500, 500), y: random.double(-500, 500)))
            default: document.deleteFrame(frame.id)
            }
        case "page":
            guard document.pageLayout != nil else { return }
            let count = document.pageCount
            switch random.int(0..<4) {
            case 0: document.insertPage(after: random.int(0..<count))
            case 1: document.deletePage(random.int(0..<count))
            case 2: document.movePage(random.int(0..<count), to: random.int(0..<count))
            default: document.toggleBookmark(random.int(0..<count))
            }
        default: break
        }
    }

    // MARK: Lasso (the controller's drop, restyle, copy/paste, duplicate, delete)

    private mutating func lasso(_ name: String) {
        guard let document else { return }
        let area = rect()
        let drawing = document.debugDrawing
        let selection = drawing.strokes.indices.filter { drawing.strokes[$0].renderBounds.intersects(area) }
        var objects = LassoObjects()
        for image in document.images where image.frame.intersects(area) { objects.images.insert(image.id) }
        for text in document.texts where text.frame.intersects(area) { objects.texts.insert(text.id) }
        for table in document.tables where table.frame.intersects(area) { objects.tables.insert(table.id) }
        for item in document.items where item.frame.intersects(area) { objects.items.insert(item.id) }
        for tape in document.tapes where tape.frame.intersects(area) { objects.tapes.insert(tape.id) }
        guard !selection.isEmpty || !objects.isEmpty else { return }
        switch name {
        case "lassoMove":
            let center = CGPoint(x: area.midX, y: area.midY)
            var transform = CGAffineTransform(translationX: random.double(-400, 400), y: random.double(-400, 400))
            if random.chance(0.4) {
                let s = random.double(0.2, 3)
                transform = CGAffineTransform(translationX: -center.x, y: -center.y).scaledBy(x: 1, y: 1)
                    .concatenating(CGAffineTransform(scaleX: s, y: s)).concatenating(CGAffineTransform(translationX: center.x, y: center.y))
            }
            if random.chance(0.3) {
                let a = random.double(-.pi, .pi)
                transform = transform.concatenating(CGAffineTransform(translationX: -center.x, y: -center.y))
                    .concatenating(CGAffineTransform(rotationAngle: a)).concatenating(CGAffineTransform(translationX: center.x, y: center.y))
            }
            if !selection.isEmpty {
                setInk(LassoController.editing(drawing, at: selection) { LassoController.transformed($0, by: transform) })
            }
            document.transformObjects(objects, by: transform)
        case "lassoStyle":
            guard !selection.isEmpty else { return }
            let type = random.chance(0.5) ? random.pick(InkTool.allCases.filter { $0 != .marker }) : nil
            let color = random.chance(0.5) ? random.pick(["#FF0000FF", "#0000FFFF", "#1C1C1EFF"]) : nil
            let width: CGFloat? = random.chance(0.5) ? random.double(0.5, 20) : nil
            setInk(LassoController.editing(drawing, at: selection) { InkRestyle.restyled($0, type: type, color: color, width: width) })
        case "lassoCopyPaste":
            if !selection.isEmpty { clipboard = selection.map { drawing.strokes[$0] } }
            guard !clipboard.isEmpty else { return }
            let target = point()
            let bounds = PKDrawing(strokes: clipboard).bounds
            let shift = CGAffineTransform(translationX: target.x - bounds.midX, y: target.y - bounds.midY)
            var next = drawing
            next.strokes.append(contentsOf: clipboard.map { LassoController.transformed($0, by: shift) })
            setInk(next)
        case "lassoDuplicate":
            guard !selection.isEmpty else { return }
            var next = drawing
            next.strokes.append(contentsOf: selection.map { LassoController.transformed(drawing.strokes[$0], by: CGAffineTransform(translationX: 24, y: 24)) })
            setInk(next)
        case "lassoDelete":
            if !selection.isEmpty { setInk(LassoController.editing(drawing, at: selection) { _ in nil }) }
            document.deleteObjects(objects)
        case "lassoText":
            guard !selection.isEmpty else { return }
            let model = InkTextModel(drawing: PKDrawing(strokes: selection.map { drawing.strokes[$0] }), choice: AppSettings.shared.textRecognitionLanguage)
            model.cancel()
        default: break
        }
    }

    // MARK: Another device (-debugFuzzRemote)

    /// Another device adds a stroke (and maybe renames or tags) a note. An
    /// open note then learns of it as the app does: its next save merges,
    /// or, with nothing unsaved, it reloads. The stroke must show and be
    /// saved; the editor's own edits must stay.
    private mutating func remoteStep() async {
        let ids = library.notes.map(\.id)
        let openID = document?.note.id
        guard let id = random.chance(0.7) ? (openID ?? random.pick(ids)) : random.pick(ids),
              var remote = try? store.load(id) else { return }
        remoteCount += 1
        // A creation date no stroke drawn here has, to find it again.
        let mark = Date(timeIntervalSince1970: 1_000_000_000 + Double(remoteCount))
        var drawn = stroke()
        drawn = PKStroke(ink: drawn.ink, path: PKStrokePath(controlPoints: Array(drawn.path), creationDate: mark))
        var ink = InkContent(PKDrawing(strokes: [drawn])).strokes
        do {
            if remote.kind == .page {
                var pages = remote.pageInk
                if pages.isEmpty { pages = [[]] }
                let layout = remote.pageLayout
                // Near the top left of the first page (page coordinates), so it stays on paper.
                ink = ink.map { s in s.offset(by: Point(x: 60 - (s.bounds?.minX ?? 0), y: 60 - (s.bounds?.minY ?? 0))) }
                pages[0] += ink
                try remote.setPages(pages, size: layout.pageSize)
            } else {
                try remote.setCanvasInk(remote.canvasInk() + ink)
            }
            if random.chance(0.3) { remote.title = "Remote \(remoteCount)" }
            if random.chance(0.3) { remote.tags = ["r\(remoteCount % 3)"] }
            remote.updatedAt = .now
            try store.save(remote)
        } catch { return fail("remote write: \(error)") }
        library.reload()
        guard id == openID, let document else { return }
        if let editing = document.editingText { undo.beginUndoGrouping(); document.endText(editing); undo.endUndoGrouping() }
        // As on a sync notification, then as the editor's next save.
        document.reloadIfChangedOnDisk()
        document.saveNow()
        let start = Date()
        func shown() -> Bool { document.debugDrawing.strokes.contains { $0.path.creationDate == mark } }
        while !shown(), Date().timeIntervalSince(start) < 5 { try? await Task.sleep(for: .milliseconds(20)) }
        if !(await Self.waitWrites(document)) { return fail("HANG: save didn't finish in 20 s") }
        if !shown() { return fail("remote stroke not shown after save/reload") }
        // What's on screen is what's saved, remote stroke included.
        document.saveNow()
        if !(await Self.waitWrites(document)) { return fail("HANG: save didn't finish in 20 s") }
        guard let saved = try? store.load(id) else { return fail("can't load after remote") }
        let savedInk = saved.kind == .page ? saved.pageInk.flatMap { $0 } : saved.canvasInk()
        if !savedInk.contains(where: { $0.createdAt == mark }) { fail("remote stroke not saved") }
        if !undo.canUndo { baseline = State(document) }
    }

    // MARK: Library

    private mutating func libraryStep() {
        let notes = library.notes.map(\.id)
        let folders = library.folders.map(\.id)
        let openID = document?.note.id
        let closed = notes.filter { $0 != openID }
        let place: UUID? = random.chance(0.3) ? nil : random.pick(folders)
        switch random.int(0..<17) {
        case 0: _ = library.create(random.chance(0.5) ? .infinite : .page, in: place)
        case 1: _ = library.createPageNote(size: PageLayout.a4, paper: .default, in: place)
        case 2: if let id = random.pick(notes) { library.rename(id, to: random.chance(0.1) ? "  " : "N\(random.int(0..<100))") }
        case 3: if let id = random.pick(notes) { library.duplicate(id) }
        case 4:
            let picked = closed.filter { _ in random.chance(0.3) }
            if !picked.isEmpty { library.delete(picked) }
        case 5: if let item = random.pick(library.trash) { library.restoreFromTrash(item.note.id) }
        case 6: _ = library.createFolder(named: random.chance(0.1) ? " " : "F\(random.int(0..<100))", in: place)
        case 7:
            let movingNotes = notes.filter { _ in random.chance(0.3) }
            let movingFolders = folders.filter { _ in random.chance(0.2) }
            library.move(notes: movingNotes, folders: movingFolders, to: place)
        case 8: if let id = random.pick(folders) { library.moveFolder(id, to: random.chance(0.5) ? id : place) }
        case 9: if let id = random.pick(folders) { library.deleteFolder(id) }
        case 10:
            let items = library.items(in: place, by: .manual)
            guard let target = random.pick(items) else { return }
            let movingNotes = notes.filter { _ in random.chance(0.2) }
            let movingFolders = folders.filter { _ in random.chance(0.15) }
            library.arrange(notes: movingNotes, folders: movingFolders, in: place, beside: target.id, after: random.chance(0.5))
        case 11: library.sort = random.pick(LibrarySort.allCases)!
        case 12: library.foldersFirst.toggle()
        case 13:
            if let id = random.pick(folders) {
                let icon: LibraryIcon? = random.chance(0.3) ? nil : (random.chance(0.5) ? .symbol(LibraryIconCatalog.all.first!.symbol) : .emoji("🍎"))
                library.setFolderStyle(id, color: random.chance(0.3) ? nil : "#FF8800FF", icon: icon)
            }
        case 14: library.setFavorite(notes.filter { _ in random.chance(0.3) }, to: random.chance(0.5))
        case 15: if let id = random.pick(notes) { library.setTags(id, to: random.chance(0.3) ? [] : ["t\(random.int(0..<3))"]) }
        default: if let id = random.pick(folders) { library.renameFolder(id, to: "R\(random.int(0..<9))") }
        }
    }

    /// Library changes to the note open in the editor (another window, or the sidebar).
    private mutating func libraryOnOpenNote() {
        guard let id = document?.note.id else { return }
        switch random.int(0..<5) {
        case 0: library.move(id, to: random.chance(0.4) ? nil : random.pick(library.folders.map(\.id)))
        case 1: library.toggleFavorite(id)
        case 2: library.setTags(id, to: ["open\(random.int(0..<3))"])
        case 3: library.rename(id, to: "Open \(random.int(0..<100))")
        default:
            guard let meta = library.notes.first(where: { $0.id == id }) else { return }
            let place = LibraryLocation.location(of: .note(meta), folders: library.folders)
            if let target = random.pick(library.items(in: place, by: .manual)) {
                library.arrange(notes: [id], folders: [], in: place, beside: target.id, after: random.chance(0.5))
            }
        }
    }

    // MARK: Checks

    private mutating func saveAndReload() async {
        guard let document else { return }
        if let editing = document.editingText { undo.beginUndoGrouping(); document.endText(editing); undo.endUndoGrouping() }
        let before = State(document)
        document.saveNow()
        if Self.verbose { fuzzLog("[OpenInk] fuzz wait writes") }
        let waitStart = Date()
        let flag = Flag()
        Task { await document.waitForWrites(); flag.done = true }
        while !flag.done {
            if Date().timeIntervalSince(waitStart) > 20 { return fail("HANG: save didn't finish in 20 s") }
            try? await Task.sleep(for: .milliseconds(20))
        }
        if Self.verbose || Date().timeIntervalSince(waitStart) > 2 { fuzzLog("[OpenInk] fuzz writes done after \(String(format: "%.1f", Date().timeIntervalSince(waitStart))) s") }
        // A merge with another device's version replaces the note and its undo history.
        if !undo.canUndo { baseline = State(document) }
        guard let loaded = try? store.load(document.note.id) else { return fail("saved note doesn't load") }
        let reopened = NoteDocument(note: loaded, store: store) { _ in }
        compareLoaded(before, State(reopened), what: "save/reload")
        if let meta = store.metadata(of: loaded.id), meta.formatVersion != loaded.formatVersion {
            fail("meta format \(meta.formatVersion) ≠ note needs \(loaded.formatVersion)")
        }
        for image in loaded.imageFiles where !FileManager.default.fileExists(atPath: store.attachmentURL(image, of: loaded.id).path) {
            fail("image file \(image) missing after save")
        }
        // The library's changes to this note survive the editor's save.
        if let listed = library.notes.first(where: { $0.id == loaded.id }) {
            if listed.folderID != loaded.folderID || listed.isFavorite != loaded.isFavorite || listed.tags != loaded.tags
                || listed.title != loaded.title || listed.rank != loaded.rank {
                fail("library and saved note disagree: folder \(String(describing: listed.folderID)) vs \(String(describing: loaded.folderID)), fav \(listed.isFavorite)/\(loaded.isFavorite), tags \(listed.tags)/\(loaded.tags), title \(listed.title)/\(loaded.title), rank \(String(describing: listed.rank))/\(String(describing: loaded.rank))")
            }
        }
    }

    private mutating func compareLoaded(_ a: State, _ b: State, what: String) {
        func near(_ x: CGRect, _ y: CGRect, _ slop: CGFloat = 2.5) -> Bool {
            abs(x.minX - y.minX) <= slop && abs(x.minY - y.minY) <= slop && abs(x.maxX - y.maxX) <= slop && abs(x.maxY - y.maxY) <= slop
        }
        // Ink is stored with lasso transforms applied to its points, which
        // PencilKit draws a little differently (a scaled pen's width, a
        // rotated pencil's grain): compare with that, so the check is about
        // what's saved and nothing else.
        let expected = PKDrawing(InkContent(a.drawing))
        if expected.strokes.count < a.drawing.strokes.count {
            return fail("\(what): storing the ink drops strokes \(a.drawing.strokes.count) → \(expected.strokes.count) (masked \(a.drawing.strokes.filter { $0.mask != nil }.count))")
        }
        if expected.strokes.count != b.drawing.strokes.count {
            return fail("\(what): strokes \(expected.strokes.count) → \(b.drawing.strokes.count)")
        }
        var remaining = b.drawing.strokes.map(\.renderBounds)
        for stroke in expected.strokes {
            let bounds = stroke.renderBounds
            guard let index = remaining.firstIndex(where: { near($0, bounds, 1) }) else {
                let closest = remaining.min { abs($0.midX - bounds.midX) + abs($0.midY - bounds.midY) < abs($1.midX - bounds.midX) + abs($1.midY - bounds.midY) }
                return fail("\(what): stroke at \(bounds.integral) lost (\(expected.strokes.count) strokes) closest \(closest.map { "\($0.integral)" } ?? "-") ink \(stroke.ink.inkType.rawValue) points \(stroke.path.count) size \(stroke.path.first.map { "\($0.size)" } ?? "-")")
            }
            remaining.remove(at: index)
        }
        let ai = a.images.sorted { $0.file < $1.file }, bi = b.images.sorted { $0.file < $1.file }
        if ai.map(\.file) != bi.map(\.file) { return fail("\(what): images \(ai.count) → \(bi.count)") }
        for (x, y) in zip(ai, bi) where !near(x.frame, y.frame, 0.5) || x.edits != y.edits {
            return fail("\(what): image \(x.frame) \(x.edits) → \(y.frame) \(y.edits)")
        }
        func texts(_ s: State) -> [String] { s.texts.map { "\($0.text)|\(Int($0.origin.x.rounded()))|\(Int($0.origin.y.rounded()))|\($0.fontSize)|\(String(describing: $0.style))" }.sorted() }
        if texts(a) != texts(b) { return fail("\(what): texts \(texts(a)) → \(texts(b))") }
        func tables(_ s: State) -> [String] { s.tables.map { "\($0.content.rows)|\(Int($0.origin.x.rounded()))|\(Int($0.origin.y.rounded()))" }.sorted() }
        if tables(a) != tables(b) { return fail("\(what): tables \(tables(a)) → \(tables(b))") }
        func items(_ s: State) -> [String] { s.items.map { "\($0.content)|\(Int($0.origin.x.rounded()))|\(Int($0.origin.y.rounded()))" }.sorted() }
        if items(a) != items(b) { return fail("\(what): items \(items(a).count) → \(items(b).count) \(items(a)) vs \(items(b))") }
        func tapes(_ s: State) -> [String] { s.tapes.map { "\($0.content.revealed)|\($0.content.color)|\(Int($0.frame.midX.rounded()))|\(Int($0.frame.midY.rounded()))" }.sorted() }
        if tapes(a) != tapes(b) { return fail("\(what): tapes \(tapes(a)) → \(tapes(b))") }
        if a.frames.map(\.title).sorted() != b.frames.map(\.title).sorted() { return fail("\(what): frames \(a.frames.map(\.title)) → \(b.frames.map(\.title))") }
        if a.pageCount != b.pageCount { fail("\(what): pages \(a.pageCount) → \(b.pageCount)") }
    }

    private mutating func check(full: Bool) async {
        guard let document else { return }
        // Every picture's file is there (undo can bring a deleted one back).
        for image in document.images where !FileManager.default.fileExists(atPath: document.imageURL(image.file).path) {
            return fail("image \(image.file) on canvas has no file")
        }
        // Each object once: a save stores blocks by id, so a repeated one is lost.
        let ids = document.images.map(\.id) + document.texts.map(\.id) + document.tables.map(\.id) + document.maths.map(\.id)
            + document.items.map(\.id) + document.tapes.map(\.id) + document.frames.map(\.id)
        if Set(ids).count != ids.count { return fail("an object is on the canvas twice (same id)") }
        for image in document.images where !(image.frame.width.isFinite && image.frame.height.isFinite && image.frame.width > 0 && image.frame.height > 0) {
            return fail("image frame \(image.frame)")
        }
        if let layout = document.pageLayout, document.pdf == nil {
            if let last = document.debugDrawing.strokes.map(\.renderBounds.maxY).max(), last >= layout.frame(ofPage: document.pageCount).minY {
                return fail("ink below the last page (pages \(document.pageCount), ink to y \(Int(last)))")
            }
        }
        checkLibrary(library, what: "library")
        if full {
            // Undo everything, then redo everything.
            if let editing = document.editingText { undo.beginUndoGrouping(); document.endText(editing); undo.endUndoGrouping() }
            if !undo.canUndo { baseline = State(document) }
            let now = State(document)
            var undone = 0
            while undo.canUndo, undone < 2000 { undo.undo(); undone += 1 }
            var bottom = State(document)
            // Pages added as ink reached the last one stay (blank) after undo.
            if let baseline { bottom.pageCount = baseline.pageCount }
            for image in document.images where !FileManager.default.fileExists(atPath: document.imageURL(image.file).path) {
                return fail("after undoing all, image \(image.file) has no file")
            }
            if let baseline, bottom != baseline {
                return fail("undo all (\(undone) steps) doesn't return to the start: \(bottom.summary()) vs \(baseline.summary()); ink equal \(bottom.drawing == baseline.drawing), images \(bottom.images == baseline.images), texts \(bottom.texts == baseline.texts), items \(bottom.items == baseline.items), tapes \(bottom.tapes == baseline.tapes), frames \(bottom.frames == baseline.frames), tables \(bottom.tables == baseline.tables), maths \(bottom.maths == baseline.maths)\(bottom.items == baseline.items ? "" : " items \(bottom.items.map { "\($0.content)@\(Int($0.origin.x)),\(Int($0.origin.y))" }) vs \(baseline.items.map { "\($0.content)@\(Int($0.origin.x)),\(Int($0.origin.y))" })")")
            }
            var redone = 0
            while undo.canRedo, redone < undone { undo.redo(); redone += 1 }
            let top = State(document)
            if top != now {
                return fail("undo all + redo all (\(undone)/\(redone)) changed the note: \(now.summary()) → \(top.summary()); ink equal \(top.drawing == now.drawing), images \(top.images == now.images), texts \(top.texts == now.texts), items \(top.items == now.items), tapes \(top.tapes == now.tapes), frames \(top.frames == now.frames), tables \(top.tables == now.tables)")
            }
            await saveAndReload()
            if Self.verbose { fuzzLog("[OpenInk] fuzz wait ranks") }
            await library.finishRankWrites()
            if Self.verbose { fuzzLog("[OpenInk] fuzz check library") }
            checkLibrary(Library(store: store), what: "reloaded library", compare: library)
        }
    }

    private mutating func checkLibrary(_ lib: Library, what: String, compare: Library? = nil) {
        let folderIDs = Set(lib.folders.map(\.id))
        // No folder cycles.
        for folder in lib.folders {
            var seen: Set<UUID> = [folder.id]
            var parent = folder.parentID
            while let p = parent, folderIDs.contains(p) {
                if !seen.insert(p).inserted { return fail("\(what): folder cycle at \(folder.name)") }
                parent = lib.folder(p)?.parentID
            }
        }
        // Every note and folder shows somewhere.
        var shownNotes: Set<UUID> = [], shownFolders: Set<UUID> = []
        for place in [nil] + lib.folders.map(\.id) as [UUID?] {
            let items = lib.items(in: place, by: .manual)
            var ranks: [Double] = []
            for item in items {
                switch item {
                case .note(let n): if !shownNotes.insert(n.id).inserted { return fail("\(what): note \(n.title) shown twice") }
                case .folder(let f): if !shownFolders.insert(f.id).inserted { return fail("\(what): folder \(f.name) shown twice") }
                }
                if let rank = item.rank {
                    if !rank.isFinite { return fail("\(what): rank \(rank)") }
                    ranks.append(rank)
                }
            }
            if Set(ranks).count != ranks.count { return fail("\(what): duplicate ranks in \(place.flatMap { lib.folder($0)?.name } ?? "home"): \(ranks.sorted())") }
            // Every sort shows the same items.
            for sort in LibrarySort.allCases where Set(lib.items(in: place, by: sort).map(\.id)) != Set(items.map(\.id)) {
                return fail("\(what): sort \(sort) shows other items")
            }
        }
        if shownNotes != Set(lib.notes.map(\.id)) { return fail("\(what): \(lib.notes.count - shownNotes.count) notes unreachable") }
        if shownFolders != folderIDs { return fail("\(what): \(folderIDs.count - shownFolders.count) folders unreachable") }
        if Set(lib.notes.map(\.id)).intersection(lib.trash.map(\.note.id)).count > 0 { return fail("\(what): note both listed and in trash") }
        if let compare {
            func key(_ m: NoteMetadata) -> String { "\(m.id)|\(m.title)|\(String(describing: m.folderID))|\(m.isFavorite)|\(m.tags)|\(String(describing: m.rank))" }
            let a = Set(compare.notes.map(key)), b = Set(lib.notes.map(key))
            if a != b { return fail("\(what): notes differ after reload: memory-only \(a.subtracting(b).sorted()) disk-only \(b.subtracting(a).sorted())") }
            if Set(compare.folders) != Set(lib.folders) { return fail("\(what): folders differ after reload") }
            if Set(compare.trash.map(\.note.id)) != Set(lib.trash.map(\.note.id)) { return fail("\(what): trash differs after reload") }
        }
    }
}
#endif
