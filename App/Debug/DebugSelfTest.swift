#if DEBUG
import Foundation
import OpenInkCore
import PencilKit

/// `-debugSelfTest`: saves and reloads a synthetic drawing through
/// `NoteDocument` in a temporary store and logs the result. Never touches
/// the user's notes.
@MainActor
enum DebugSelfTest {
    static func runIfRequested(library: Library) {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-debugSelfTest") { Task { await run() } }
        if arguments.contains("-debugOCR") { Task { await recognizeLibrary(library) } }
        if arguments.contains("-debugExport") { Task { await exportLibrary(library) } }
        if arguments.contains("-debugListFiles") { listFiles(library.store.directory) }
    }

    /// Prints the library folder's files with sizes and iCloud download state. Read-only.
    private static func listFiles(_ root: URL) {
        print("[OpenInk] files in \(root.path(percentEncoded: false))")
        let keys: [URLResourceKey] = [.fileSizeKey, .ubiquitousItemDownloadingStatusKey, .isDirectoryKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return }
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: Set(keys))
            let name = url.path(percentEncoded: false).replacingOccurrences(of: root.path(percentEncoded: false), with: "")
            print("[OpenInk] file \(name) \(values?.fileSize ?? 0) uploaded \(values?.ubiquitousItemIsUploaded.map(String.init) ?? "-") uploading \(values?.ubiquitousItemIsUploading.map(String.init) ?? "-") \(values?.ubiquitousItemUploadingError.map { "error \($0.localizedDescription)" } ?? "")")
        }
    }

    /// Exports every note as a PDF into tmp/DebugExport for inspection.
    private static func exportLibrary(_ library: Library) async {
        let folder = URL.temporaryDirectory.appending(path: "DebugExport")
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for meta in library.notes {
            guard let note = try? library.store.load(meta.id) else { continue }
            let snapshot = NoteSnapshot(title: note.title, drawing: note.canvasDrawing, paper: note.paper, pages: note.paperPages,
                                        pdf: note.pdfFile.map { library.store.attachmentURL($0, of: note.id) })
            do {
                let url = try await Task.detached { try snapshot.writePDF() }.value
                let pages = CGPDFDocument(url as CFURL)?.numberOfPages ?? 0
                let target = folder.appending(path: url.lastPathComponent)
                try FileManager.default.moveItem(at: url, to: target)
                print("[OpenInk] export '\(note.title)': \(pages) pages → tmp/DebugExport/\(target.lastPathComponent)")
                let page: Int? = note.kind == .page ? 0 : nil
                if let png = await Task.detached(operation: { snapshot.png(page: page) }).value {
                    let pngURL = folder.appending(path: "\(note.id.uuidString.prefix(8)).png")
                    try png.write(to: pngURL)
                    print("[OpenInk] png '\(note.title)': \(png.count) bytes → tmp/DebugExport/\(pngURL.lastPathComponent)")
                }
            } catch {
                print("[OpenInk] export '\(note.title)' FAIL: \(error)")
            }
        }
    }

    /// Prints what handwriting recognition reads in each note. Read-only.
    private static func recognizeLibrary(_ library: Library) async {
        for meta in library.notes {
            guard let note = try? library.store.load(meta.id) else { continue }
            let pages = note.paperPages
            let drawing = note.canvasDrawing
            let (text, elapsed) = await Task.detached {
                let start = ContinuousClock.now
                let text = HandwritingRecognizer.recognize(drawing, pages: pages)
                return (text, ContinuousClock.now - start)
            }.value
            print("[OpenInk] ocr '\(meta.title)' (\(drawing.strokes.count) strokes, \(elapsed)): \(text.replacingOccurrences(of: "\n", with: " / "))")
        }
    }

    private static func run() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "self test", kind: .infinite, paper: .default)
            try store.save(note)

            var saved: [NoteMetadata] = []
            let document = NoteDocument(note: note, store: store) { saved.append($0) }
            let strokeCount = 2000
            let drawing = PKDrawing(strokes: (0..<strokeCount).map { i in
                let y = CGFloat(i) * 4
                let points = (0..<40).map { j in
                    PKStrokePoint(location: CGPoint(x: CGFloat(j) * 3, y: y), timeOffset: Double(j) * 0.01,
                                  size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }
                return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
            })

            let clock = ContinuousClock()
            let changeTime = clock.measure { document.drawingChanged(drawing) }
            let saveCallTime = clock.measure { document.saveNow() }
            // Wait for the background write.
            for _ in 0..<100 where saved.isEmpty { try await Task.sleep(for: .milliseconds(50)) }

            let loaded = try store.load(note.id)
            let inkStrokes = loaded.blocks.values.reduce(0) { total, block in
                if case .ink(let content) = block.content { return total + content.strokes.count }
                return total
            }
            let thumbnail = FileManager.default.fileExists(atPath: store.thumbnailURL(for: note.id).path(percentEncoded: false))
            let ok = inkStrokes == strokeCount && !saved.isEmpty && thumbnail
            print("[OpenInk] selftest \(ok ? "PASS" : "FAIL"): strokes \(inkStrokes)/\(strokeCount), thumbnail \(thumbnail), drawingChanged \(changeTime), saveNow \(saveCallTime)")
        } catch {
            print("[OpenInk] selftest FAIL: \(error)")
        }
        await runTiles()
        await runFrames()
        await runSyncMerge()
        await runHandwritingPages()
        runPencilTexture()
        await runPages()
        await runImages()
        runUndo()
        runResize()
        runToolbarLayout()
        runVectorInk()
        await runPDFPages()
    }

    /// An infinite note saved in one ink block (before 0015) is split into
    /// area tiles on its next save; tiles keep their ids across saves and a
    /// stroke added far away only adds a tile.
    private static func runTiles() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-tiles-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func stroke(_ x: CGFloat, _ y: CGFloat) -> PKStroke {
            let points = (0..<10).map { j in
                PKStrokePoint(location: CGPoint(x: x + CGFloat(j) * 3, y: y), timeOffset: Double(j) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        }
        func inkBlocks(_ note: Note) -> [BlockID] {
            note.children(of: note.rootID).compactMap { if case .ink = $0.content { $0.id } else { nil } }
        }
        do {
            let store = try NoteStore(directory: dir)
            var note = Note(title: "tiles", kind: .infinite)
            let initial = PKDrawing(strokes: [stroke(10, 10), stroke(3000, 10), stroke(10, 5000)])
            try note.insert(Block(placement: .canvas(origin: .zero), content: .ink(InkContent(initial))))
            try store.save(note)

            var saves = 0
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            let opened = document.initialDrawing.strokes.count
            var strokes = initial.strokes + [stroke(20, 20)]
            document.drawingChanged(PKDrawing(strokes: strokes))
            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let first = inkBlocks(try store.load(note.id))

            strokes.append(stroke(-4000, 10))
            document.drawingChanged(PKDrawing(strokes: strokes))
            document.saveNow()
            for _ in 0..<100 where saves < 2 { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let second = inkBlocks(loaded)
            let reopened = NoteDocument(note: loaded, store: store) { _ in }.initialDrawing.strokes.count

            let ok = opened == 3 && first.count == 3 && Set(first).isSubset(of: Set(second)) && second.count == 4 && reopened == 5
            print("[OpenInk] selftest tiles \(ok ? "PASS" : "FAIL"): opened \(opened), tiles \(first.count) → \(second.count), ids kept \(Set(first).isSubset(of: Set(second))), reopened \(reopened)")
        } catch {
            print("[OpenInk] selftest tiles FAIL: \(error)")
        }
    }

    /// Moving a frame carries the ink and pictures inside it and leaves the
    /// rest; undo puts everything back; frames survive save and reload.
    private static func runFrames() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-frames-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func stroke(_ x: CGFloat, _ y: CGFloat) -> PKStroke {
            let points = (0..<10).map { j in
                PKStrokePoint(location: CGPoint(x: x + CGFloat(j) * 3, y: y), timeOffset: Double(j) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        }
        do {
            let store = try NoteStore(directory: dir)
            var note = Note(title: "frames", kind: .infinite)
            try note.setCanvasInk(InkContent(PKDrawing(strokes: [stroke(100, 100), stroke(2000, 100)])).strokes)
            try store.save(note)
            var saves = 0
            let undo = UndoManager()
            undo.groupsByEvent = false
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            document.undoManager = { undo }
            func step(_ action: () -> Void) {
                undo.beginUndoGrouping(); action(); undo.endUndoGrouping()
            }
            step { document.addFrame(CGRect(x: 0, y: 0, width: 500, height: 500)) }
            step { document.addFrame(CGRect(x: 600, y: 0, width: 100, height: 100)) }
            let titles = document.frames.map(\.title)
            guard let id = document.frames.first?.id else { print("[OpenInk] selftest frames FAIL: no frame"); return }
            step { document.moveFrame(id, by: CGPoint(x: 1000, y: 3000)) }
            let movedX = document.snapshot.drawing.strokes.map { $0.renderBounds.minX.rounded() }.sorted()
            let frameAfterMove = document.frames.first?.rect.minY
            undo.undo()
            let undoneX = document.snapshot.drawing.strokes.map { $0.renderBounds.minX.rounded() }.sorted()
            let frameAfterUndo = document.frames.first?.rect.minY
            undo.redo()
            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let ok = titles.count == 2 && Set(titles).count == 2
                && movedX.count == 2 && movedX[0] > 1000 && frameAfterMove == 3000
                && undoneX.first.map { $0 < 200 } == true && frameAfterUndo == 0
                && loaded.canvasFrames.count == 2 && loaded.canvasFrames.first?.rect.minY == 3000
                && loaded.canvasInk().contains { ($0.bounds?.minY ?? 0) > 3000 }
            print("[OpenInk] selftest frames \(ok ? "PASS" : "FAIL"): titles \(titles), ink x \(movedX) → undo \(undoneX), frame y \(frameAfterMove ?? -1) → \(frameAfterUndo ?? -1), saved \(loaded.canvasFrames.map(\.rect.minY))")
        } catch {
            print("[OpenInk] selftest frames FAIL: \(error)")
        }
    }

    /// Another device writes the open note (simulated by a second store on
    /// the same folder); the editor's next save merges instead of overwriting,
    /// and an idle editor picks up the new version.
    private static func runSyncMerge() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-sync-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func stroke(_ x: CGFloat, _ y: CGFloat) -> PKStroke {
            let points = (0..<10).map { j in
                PKStrokePoint(location: CGPoint(x: x + CGFloat(j) * 3, y: y), timeOffset: Double(j) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        }
        do {
            let here = try NoteStore(directory: dir, coordinated: true)
            let there = try NoteStore(directory: dir, coordinated: true)
            var note = Note(title: "sync", kind: .infinite)
            try note.setCanvasInk(InkContent(PKDrawing(strokes: [stroke(10, 10)])).strokes)
            try here.save(note)

            var saves = 0
            let document = NoteDocument(note: try here.load(note.id), store: here) { _ in saves += 1 }
            try await Task.sleep(for: .milliseconds(1100))   // file dates have 1 s granularity on some volumes
            var remote = try there.load(note.id)
            try remote.setCanvasInk(remote.canvasInk() + InkContent(PKDrawing(strokes: [stroke(3000, 10)])).strokes)
            remote.title = "renamed elsewhere"
            remote.updatedAt = .now
            try there.save(remote)

            // Edit here and save: both strokes and the remote title survive.
            document.drawingChanged(PKDrawing(strokes: [stroke(10, 10), stroke(20, 40)]))
            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let merged = try here.load(note.id)
            let onScreen = document.snapshot.drawing.strokes.count

            // Idle editor: another remote edit shows up without a save here.
            try await Task.sleep(for: .milliseconds(1500))
            for _ in 0..<40 where document.title != "renamed elsewhere" { try await Task.sleep(for: .milliseconds(50)) }
            document.saveNow()
            try await Task.sleep(for: .milliseconds(1100))
            var again = try there.load(note.id)
            try again.setCanvasInk(again.canvasInk() + InkContent(PKDrawing(strokes: [stroke(-3000, 10)])).strokes)
            again.updatedAt = .now
            try there.save(again)
            document.reloadIfChangedOnDisk()
            for _ in 0..<40 where document.snapshot.drawing.strokes.count < 4 { try await Task.sleep(for: .milliseconds(50)) }
            let afterReload = document.snapshot.drawing.strokes.count

            let ok = merged.canvasInk().count == 3 && merged.title == "renamed elsewhere" && onScreen == 3 && afterReload == 4
            print("[OpenInk] selftest sync merge \(ok ? "PASS" : "FAIL"): saved strokes \(merged.canvasInk().count), title '\(merged.title)', on screen \(onScreen), after remote edit \(afterReload)")
        } catch {
            print("[OpenInk] selftest sync merge FAIL: \(error)")
        }
    }

    /// Words written on different pages (drawn as pen strokes along a font's
    /// letter outlines, which Vision reads like handwriting) are found on
    /// their own page, and stay with their page when pages move.
    private static func runHandwritingPages() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-hwpages-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func word(_ text: String, at origin: CGPoint) -> [PKStroke] {
            let font = CTFontCreateWithName("Helvetica" as CFString, 72, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
            var strokes: [PKStroke] = []
            for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
                CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
                for (glyph, position) in zip(glyphs, positions) {
                    var flip = CGAffineTransform(translationX: origin.x + position.x, y: origin.y).scaledBy(x: 1, y: -1)
                    guard let path = CTFontCreatePathForGlyph(font, glyph, &flip) else { continue }
                    var current: [CGPoint] = []
                    func flush() {
                        if current.count > 1 {
                            let points = current.enumerated().map { i, p in
                                PKStrokePoint(location: p, timeOffset: Double(i) * 0.01, size: CGSize(width: 4, height: 4),
                                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                            }
                            strokes.append(PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now)))
                        }
                        current = []
                    }
                    path.applyWithBlock { element in
                        let e = element.pointee
                        switch e.type {
                        case .moveToPoint: flush(); current = [e.points[0]]
                        case .addLineToPoint: current.append(e.points[0])
                        case .addQuadCurveToPoint: current += [e.points[0], e.points[1]]
                        case .addCurveToPoint: current += [e.points[0], e.points[1], e.points[2]]
                        case .closeSubpath: if let first = current.first { current.append(first) }; flush()
                        @unknown default: break
                        }
                    }
                    flush()
                }
            }
            return strokes
        }
        do {
            let store = try NoteStore(directory: dir)
            var note = Note(title: "handwriting pages", kind: .page)
            try note.setPages([[], [], []], size: PageLayout.a4)
            try store.save(note)
            let layout = note.pageLayout
            let page1 = layout.frame(ofPage: 0), page2 = layout.frame(ofPage: 1)
            let drawing = PKDrawing(strokes: word("pendulum", at: CGPoint(x: page1.minX + 80, y: page1.minY + 200))
                                    + word("matrix", at: CGPoint(x: page2.minX + 80, y: page2.minY + 300)))
            var saves = 0
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            document.drawingChanged(drawing)
            await document.recognizeIfNeeded()
            let pages = document.recognizedPages ?? []
            let found = pages.count >= 2 && pages[0].lowercased().contains("pendulum") && pages[1].lowercased().contains("matrix")
            document.movePage(1, to: 0)
            let moved = document.recognizedPages ?? []
            let followed = moved.count >= 2 && moved[0].lowercased().contains("matrix") && moved[1].lowercased().contains("pendulum")
            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let saved = try store.load(note.id).recognizedPages ?? []
            let ok = found && followed && saved == moved
            print("[OpenInk] selftest handwriting pages \(ok ? "PASS" : "FAIL"): \(pages.prefix(3)) → after move \(moved.prefix(3)), saved \(saved == moved)")
        } catch {
            print("[OpenInk] selftest handwriting pages FAIL: \(error)")
        }
    }

    /// A tilted pencil's wide shading survives save → load: the reloaded
    /// stroke covers about as much of the page as the original. Before the
    /// texture values were kept it came back as a thin line.
    private static func runPencilTexture() {
        let points = (0..<80).map { i in
            PKStrokePoint.make(location: CGPoint(x: 40 + CGFloat(i) * 5, y: 100 + sin(CGFloat(i) / 6) * 30), timeOffset: Double(i) * 0.01,
                               size: CGSize(width: 2, height: 2), opacity: 0.6, force: 1, azimuth: 0.3, altitude: 0.35,
                               secondaryScale: 8, threshold: 0.4, lateralJitter: nil)
        }
        let original = PKStroke(ink: PKInk(.pencil, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now),
                                transform: .identity, mask: nil, randomSeed: 42)
        func coverage(_ stroke: PKStroke) -> Int {
            let image = PKDrawing(strokes: [stroke]).image(from: CGRect(x: 0, y: 0, width: 520, height: 200), scale: 1)
            guard let cg = image.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
            var count = 0
            for i in stride(from: 3, to: CFDataGetLength(data), by: cg.bitsPerPixel / 8) where bytes[i] > 20 { count += 1 }
            return count
        }
        do {
            let ink = InkStroke.strokes(from: original)
            let reloaded = try JSONDecoder().decode([InkStroke].self, from: JSONEncoder().encode(ink)).map(PKStroke.init)
            let before = coverage(original), after = reloaded.first.map(coverage) ?? 0
            let ratio = Double(after) / Double(max(before, 1))
            let ok = ratio > 0.9 && ratio < 1.1 && reloaded.first?.randomSeed == 42
            print("[OpenInk] selftest pencil texture \(ok ? "PASS" : "FAIL"): ink pixels \(before) → \(after) (\(Int(ratio * 100))%), seed \(reloaded.first?.randomSeed ?? 0)")
        } catch {
            print("[OpenInk] selftest pencil texture FAIL: \(error)")
        }
    }

    /// Tool bar layouts saved before items could be ordered get every item;
    /// unknown names from a newer build are skipped; order and hiding round-trip.
    private static func runToolbarLayout() {
        let old = try? JSONDecoder().decode(ToolbarLayout.self, from: Data(#"{"placement":"leading"}"#.utf8))
        let future = try? JSONDecoder().decode(ToolbarLayout.self, from: Data(#"{"order":["lasso","hologram","pen"],"hidden":["ruler","hologram","pen"]}"#.utf8))
        var edited = ToolbarLayout()
        edited.order = [.eraser, .pen]
        edited.hidden = [.undo]
        let reloaded = (try? JSONEncoder().encode(edited)).flatMap { try? JSONDecoder().decode(ToolbarLayout.self, from: $0) }
        let ok = old?.placement == .leading && old?.order == ToolbarItemKind.allCases
            && future?.order.prefix(2) == [.lasso, .pen] && future?.order.count == ToolbarItemKind.allCases.count
            && future?.visibleItems.contains(.pen) == true && future?.visibleItems.contains(.ruler) == false
            && reloaded == edited && reloaded?.visibleItems.first == .eraser && reloaded?.visibleItems.contains(.undo) == false
        print("[OpenInk] selftest toolbar layout \(ok ? "PASS" : "FAIL"): \(reloaded?.visibleItems.map(\.rawValue) ?? [])")
    }

    /// A picture added to a page note is saved on its page and comes back
    /// at the same place.
    private static func runImages() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-images-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            var note = Note(title: "images", kind: .page)
            try note.setPages([[], []], size: PageLayout.a4)
            try store.save(note)
            var saved = false
            let document = NoteDocument(note: note, store: store) { _ in saved = true }
            let picture = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200)).image { context in
                UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
            }
            let center = CGPoint(x: 400, y: note.pageLayout.frame(ofPage: 1).minY + 300)
            document.addImage(picture, at: center)
            let frame = document.images.first?.frame ?? .zero
            document.saveNow()
            for _ in 0..<100 where !saved { try await Task.sleep(for: .milliseconds(50)) }

            let loaded = try store.load(note.id)
            let block = loaded.blocks.values.first { if case .image = $0.content { true } else { false } }
            var onPage = -1
            if case .page(let index, _)? = block?.placement { onPage = index }
            let reopened = NoteDocument(note: loaded, store: store) { _ in }
            let back = reopened.images.first?.frame ?? .zero
            let fileExists = reopened.images.first.map { FileManager.default.fileExists(atPath: reopened.imageURL($0.file).path(percentEncoded: false)) } ?? false
            // Deleting the first page brings the picture up a page.
            reopened.deletePage(0)
            let afterDelete = reopened.images.first?.frame.minY ?? -1
            let movedUp = abs(afterDelete - (back.minY - note.pageLayout.stride)) < 0.01
            let ok = onPage == 1 && abs(back.minX - frame.minX) < 0.01 && abs(back.minY - frame.minY) < 0.01 && fileExists && movedUp
            print("[OpenInk] selftest images \(ok ? "PASS" : "FAIL"): page \(onPage), frame \(frame) → \(back), file \(fileExists), after page delete y \(afterDelete)")
        } catch {
            print("[OpenInk] selftest images FAIL: \(error)")
        }
    }

    /// PDF note: inserting, deleting and moving pages keeps each PDF page
    /// with its page, and the map survives a save.
    private static func runPDFPages() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-pdf-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
                for _ in 0..<3 { context.beginPage() }
            }
            var note = Note(title: "pdf", kind: .page)
            try note.setPages([[], [], []], size: Size(width: 612, height: 792))
            note.pdfFile = "doc.pdf"
            try store.save(note)
            try store.attach(data, as: "doc.pdf", to: note.id)
            var saved = false
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saved = true }
            document.insertPage(after: 0)        // 0, -, 1, 2
            document.deletePage(2)               // 0, -, 2
            document.movePage(2, to: 0)          // 2, 0, -
            let map = document.pages?.pdfPages
            document.saveNow()
            for _ in 0..<100 where !saved { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let ok = map == [2, 0, nil] && loaded.pdfPages == [2, 0, nil] && loaded.pages.count == 3
            print("[OpenInk] selftest pdf pages \(ok ? "PASS" : "FAIL"): \(String(describing: map)) saved \(String(describing: loaded.pdfPages)) pages \(loaded.pages.count)")
        } catch {
            print("[OpenInk] selftest pdf pages FAIL: \(error)")
        }
    }

    /// Vector ink: a highlighter stroke crossing itself is no darker where it
    /// overlaps, and a masked (pixel-erased) part stays erased.
    private static func runVectorInk() {
        func stroke(_ points: [CGPoint], ink: PKInk, width: CGFloat) -> PKStroke {
            let path = PKStrokePath(controlPoints: points.enumerated().map { i, p in
                PKStrokePoint(location: p, timeOffset: Double(i) * 0.01, size: CGSize(width: width, height: width),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date())
            return PKStroke(ink: ink, path: path)
        }
        let marker = PKInk(.marker, color: UIColor(red: 1, green: 0.8, blue: 0, alpha: 0.5))
        // An X: two passes of one stroke crossing at (100, 100).
        let cross = stroke([CGPoint(x: 20, y: 20), CGPoint(x: 180, y: 180), CGPoint(x: 180, y: 20), CGPoint(x: 20, y: 180)],
                           ink: marker, width: 20)
        var erased = stroke([CGPoint(x: 20, y: 300), CGPoint(x: 180, y: 300)], ink: PKInk(.pen, color: .black), width: 10)
        // Keep only the left half of the pen line.
        erased.mask = UIBezierPath(rect: CGRect(x: 0, y: 280, width: 100, height: 40))
        let drawing = PKDrawing(strokes: [cross, erased])
        let region = CGRect(x: 0, y: 0, width: 200, height: 400)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: region.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: region.size))
            VectorInk.draw(drawing, in: region, scale: 1, context: context.cgContext, dark: false)
        }
        guard let cg = image.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
            print("[OpenInk] selftest vector ink FAIL: no image")
            return
        }
        func blue(_ x: Int, _ y: Int) -> Int { Int(bytes[y * cg.bytesPerRow + x * (cg.bitsPerPixel / 8) + 2]) }
        let overlap = blue(100, 100), single = blue(60, 60), kept = blue(50, 300), cut = blue(150, 300)
        let ok = abs(overlap - single) <= 3 && single < 200 && kept < 60 && cut > 240
        print("[OpenInk] selftest vector ink \(ok ? "PASS" : "FAIL"): highlighter overlap \(overlap) vs single \(single), mask kept \(kept) cut \(cut)")
    }

    /// Each corner handle resizes with the opposite corner fixed.
    private static func runResize() {
        let start = CGRect(x: 100, y: 100, width: 200, height: 100)
        var failures: [String] = []
        // Bottom-left dragged out (left, down): right and top edges stay.
        let bl = ImageSelectionView.resized(start, corner: (-1, 1), dx: -40, dy: 0)
        if !(bl.maxX == 300 && bl.minY == 100 && bl.width == 240 && bl.height == 120) { failures.append("bottom-left \(bl)") }
        // Top-left dragged in: bottom-right corner stays.
        let tl = ImageSelectionView.resized(start, corner: (-1, -1), dx: 50, dy: 25)
        if !(tl.maxX == 300 && tl.maxY == 200 && tl.width == 150) { failures.append("top-left \(tl)") }
        // Top-right dragged up: bottom-left stays.
        let tr = ImageSelectionView.resized(start, corner: (1, -1), dx: 0, dy: -50)
        if !(tr.minX == 100 && tr.maxY == 200 && tr.width == 300 && tr.height == 150) { failures.append("top-right \(tr)") }
        // Bottom-right as before; and never below 40pt.
        let br = ImageSelectionView.resized(start, corner: (1, 1), dx: -500, dy: -500)
        if !(br.minX == 100 && br.minY == 100 && br.width == 40) { failures.append("bottom-right min \(br)") }
        print("[OpenInk] selftest resize \(failures.isEmpty ? "PASS" : "FAIL: \(failures)")")
    }

    /// Pictures and text boxes undo and redo through the shared undo manager.
    private static func runUndo() {
        let dir = URL.temporaryDirectory.appending(path: "selftest-undo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "undo", kind: .infinite, paper: .default)
            try store.save(note)
            let document = NoteDocument(note: note, store: store) { _ in }
            let manager = UndoManager()
            manager.groupsByEvent = false
            document.undoManager = { manager }
            func step(_ body: () -> Void) { manager.beginUndoGrouping(); body(); manager.endUndoGrouping() }
            var log: [String] = []
            func check(_ label: String, _ ok: Bool) { if !ok { log.append(label) } }

            let picture = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100)).image { _ in }
            step { document.addImage(picture, at: CGPoint(x: 500, y: 500)) }
            guard let id = document.images.first?.id, let start = document.images.first?.frame else { throw CocoaError(.featureUnsupported) }
            let file = document.images[0].file
            step {
                document.moveImage(id, to: start.offsetBy(dx: 100, dy: 0))
                document.imageMoved(id, from: start)
            }
            step { document.deleteImage(id) }
            check("deleted", document.images.isEmpty)
            manager.undo(); check("undo delete", document.images.first?.frame == start.offsetBy(dx: 100, dy: 0))
            manager.undo(); check("undo move", document.images.first?.frame == start)
            manager.redo(); check("redo move", document.images.first?.frame == start.offsetBy(dx: 100, dy: 0))
            manager.undo(); manager.undo(); check("undo add", document.images.isEmpty)
            manager.redo(); check("redo add", document.images.count == 1)

            step {
                document.addText(at: CGPoint(x: 300, y: 300))
                if let text = document.editingText { document.changeText(text, to: "안녕") }
                if let text = document.editingText { document.endText(text) }
            }
            let textID = document.texts.first?.id
            step {
                document.editText(textID)
                if let textID { document.changeText(textID, to: "안녕하세요") }
                document.editText(nil)
            }
            check("edited", document.texts.first?.text == "안녕하세요")
            manager.undo(); check("undo edit", document.texts.first?.text == "안녕")
            manager.undo(); check("undo add text", document.texts.isEmpty)
            manager.redo(); manager.redo(); check("redo text", document.texts.first?.text == "안녕하세요")

            document.close()
            let fileKept = FileManager.default.fileExists(atPath: document.imageURL(file).path(percentEncoded: false))
            check("file kept while used", fileKept)
            print("[OpenInk] selftest undo \(log.isEmpty ? "PASS" : "FAIL: \(log)")")
        } catch {
            print("[OpenInk] selftest undo FAIL: \(error)")
        }
    }

    /// Page note: ink on pages 1 and 2 adds a trailing blank page, and each
    /// page's ink is saved in page coordinates.
    private static func runPages() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-pages-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "pages", kind: .page)
            try store.save(note)
            var saved = false
            let document = NoteDocument(note: note, store: store) { _ in saved = true }
            guard let layout = document.pageLayout else { throw CocoaError(.featureUnsupported) }
            func stroke(onPage page: Int) -> PKStroke {
                let top = layout.frame(ofPage: page)
                let points = (0..<10).map { j in
                    PKStrokePoint(location: CGPoint(x: top.minX + 100 + Double(j) * 5, y: top.minY + 200), timeOffset: Double(j) * 0.01,
                                  size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }
                return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
            }
            let initialPages = document.pageCount
            document.drawingChanged(PKDrawing(strokes: [stroke(onPage: 0)]))
            let afterFirst = document.pageCount
            document.drawingChanged(PKDrawing(strokes: [stroke(onPage: 0), stroke(onPage: 1)]))
            let afterSecond = document.pageCount
            document.saveNow()
            for _ in 0..<100 where !saved { try await Task.sleep(for: .milliseconds(50)) }

            let loaded = try store.load(note.id)
            let counts = loaded.pageInk.map(\.count)
            let localY = loaded.pageInk[1].first?.points.first?.location.y ?? -1
            let ok = initialPages == 1 && afterFirst == 2 && afterSecond == 3 && counts == [1, 1, 0] && abs(localY - 200) < 1
            print("[OpenInk] selftest pages \(ok ? "PASS" : "FAIL"): pages \(initialPages)→\(afterFirst)→\(afterSecond), saved ink per page \(counts), page 2 local y \(localY)")

            // Insert a page after page 1: page 2's ink moves to page 3.
            func inkPerPage() -> [Int] {
                (0..<document.pageCount).map { page in
                    document.replacement?.drawing.strokes.filter {
                        layout.pageIndex(atY: Double($0.renderBounds.midY), pageCount: document.pageCount) == page
                    }.count ?? -1
                }
            }
            document.insertPage(after: 0)
            let inserted = inkPerPage()
            document.deletePage(0)
            let deleted = inkPerPage()
            document.movePage(1, to: 0)
            let moved = inkPerPage()
            let editOK = inserted == [1, 0, 1, 0] && deleted == [0, 1, 0] && moved == [1, 0, 0]
            print("[OpenInk] selftest page edit \(editOK ? "PASS" : "FAIL"): insert → \(inserted), delete first → \(deleted), move 2→1 → \(moved)")
        } catch {
            print("[OpenInk] selftest pages FAIL: \(error)")
        }
    }
}
#endif
