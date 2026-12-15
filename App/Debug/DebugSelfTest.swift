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
        if arguments.contains("-debugAudioOrphans") { Task { await DebugAudio.runOrphans(library) } }
        if arguments.contains("-debugOCR") { Task { await recognizeLibrary(library) } }
        if arguments.contains("-debugExport") { Task { await exportLibrary(library) } }
        if arguments.contains("-debugListFiles") { listFiles(library.store.directory) }
        if arguments.contains("-debugInkStats") { inkStats(library) }
        if arguments.contains("-debugMarker") { markerLook() }
        if arguments.contains("-debugWidths") { widthSteps() }
        if DebugLaunch.ui == "searchLanguages" { Task { await DebugSearchLanguages.run(library) } }
        DebugFuzz.runIfRequested()
    }

    /// `-debugWidths`: the width PencilKit keeps for each requested pen
    /// width, and its valid range per ink.
    private static func widthSteps() {
        for type in [PKInk.InkType.pen, .monoline, .fountainPen, .pencil, .marker] {
            let range = type.validWidthRange
            let steps = stride(from: 0.5, through: 6.0, by: 0.1).map { w -> String in
                String(format: "%.1f→%.2f", w, PKInkingTool(type, color: .black, width: w).width)
            }
            print("[OpenInk] widths \(type.rawValue) range \(range) default \(type.defaultWidth): \(steps.joined(separator: " "))")
        }
    }

    /// `-debugMarker`: draws a straight highlighter stroke with PencilKit
    /// and with the PDF export's vector path, and logs the color at its
    /// middle and its thickness for both, so the export can match the screen.
    private static func markerLook() {
        let size = 200
        func measure(_ draw: (CGContext) -> Void) -> String {
            var pixels = [UInt8](repeating: 255, count: size * size * 4)
            pixels.withUnsafeMutableBytes { buffer in
                guard let context = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                              bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                context.setFillColor(UIColor.white.cgColor)
                context.fill(CGRect(x: 0, y: 0, width: size, height: size))
                context.translateBy(x: 0, y: CGFloat(size))
                context.scaleBy(x: 1, y: -1)
                draw(context)
            }
            func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int) { let o = (y * size + x) * 4; return (Int(pixels[o]), Int(pixels[o + 1]), Int(pixels[o + 2])) }
            let rows = (0..<size).filter { pixel(60, $0).2 < 245 }
            let mid = pixel(60, 100), over = pixel(100, 100)
            return "middle rgb \(mid.0),\(mid.1),\(mid.2) over black line \(over.0),\(over.1),\(over.2) thickness \(rows.count)"
        }
        let color = UIColor(red: 1, green: 0xE0 / 255, blue: 0x66 / 255, alpha: 1)
        for width in [10.0, 18.0, 30.0] {
            for azimuth in [0.0, CGFloat.pi / 2] {
                let tool = PKInkingTool(.marker, color: color, width: width)
                let points = (0...60).map { i in
                    PKStrokePoint(location: CGPoint(x: 40 + Double(i) * 2, y: 100), timeOffset: Double(i) * 0.01,
                                  size: CGSize(width: width, height: width), opacity: 1, force: 1, azimuth: azimuth, altitude: .pi / 2)
                }
                let stroke = PKStroke(ink: tool.ink, path: PKStrokePath(controlPoints: points, creationDate: Date()))
                // A black line under the highlighter, to see whether it shows through.
                let line = PKStroke(ink: PKInk(.monoline, color: .black), path: PKStrokePath(controlPoints: (0...40).map { i in
                    PKStrokePoint(location: CGPoint(x: 100, y: 60 + Double(i) * 2), timeOffset: Double(i) * 0.01,
                                  size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }, creationDate: Date()))
                let drawing = PKDrawing(strokes: [line, stroke])
                let region = CGRect(x: 0, y: 0, width: size, height: size)
                let screen = measure { context in
                    var image = UIImage()
                    UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                        image = drawing.image(from: region, scale: 1)
                    }
                    UIGraphicsPushContext(context)
                    image.draw(in: region)
                    UIGraphicsPopContext()
                }
                let export = measure { VectorInk.draw(drawing, in: region, scale: 1, context: $0, dark: false) }
                let p = Array(stroke.path)[30]
                print(String(format: "[OpenInk] marker width %.0f azimuth %.2f point size %.1fx%.1f opacity %.2f | screen %@ | export %@",
                             width, azimuth, p.size.width, p.size.height, p.opacity, screen, export))
            }
        }
    }

    /// Prints how each note's longest strokes were saved (tool, point size,
    /// opacity, force, tilt, texture values). Read-only.
    private static func inkStats(_ library: Library) {
        for meta in library.notes {
            guard let note = try? library.store.load(meta.id) else { continue }
            let strokes = note.blocks.values.flatMap { block -> [InkStroke] in
                if case .ink(let content) = block.content { content.strokes } else { [] }
            }
            print("[OpenInk] ink '\(meta.title)': \(strokes.count) strokes")
            func median(_ values: [Double]) -> Double { values.isEmpty ? .nan : values.sorted()[values.count / 2] }
            for stroke in strokes.sorted(by: { $0.points.count > $1.points.count }).prefix(6) {
                let p = stroke.points
                print(String(format: "[OpenInk] ink   %@ n=%d width=%.2f size=%.2f/%.2f opacity=%.2f force=%.2f alt=%.2f scale=%@ seed=%@",
                             stroke.tool.rawValue, p.count, stroke.width, median(p.map(\.size.width)), p.map(\.size.width).max() ?? 0,
                             median(p.map(\.opacity)), median(p.map(\.pressure)), median(p.map(\.altitude)),
                             p.first?.secondaryScale.map { String(format: "%.2f", $0) } ?? "nil",
                             stroke.randomSeed.map(String.init) ?? "nil"))
            }
        }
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
        await runFramesSynced()
        await runMath()
        await runItems()
        await runTapes()
        await runStamps()
        await runSyncMerge()
        await runMergeWhileEditing()
        await runSyncedLibraryEdit()
        await runReopenRecognition()
        await runHandwritingPages()
        runPencilTexture()
        runTurnedInk()
        await runPages()
        await runImages()
        await runPageUndo()
        runTextUndo()
        await runImageEdits()
        await DebugAudio.selfTest()
        runUndo()
        runResize()
        runShapeCorners()
        runToolbarLayout()
        runLibraryMove()
        runFolderStyle()
        runLibraryRanks()
        await runLibraryWhileOpen()
        await runRankRenumber()
        runVectorInk()
        await runPDFPages()
        await runTextDocument()
        await runTextDocumentMerge()
    }

    /// Text document merge race (0033 spike): another device changed the file, and the user
    /// typed again while the merging save ran. Both edits and the remote one survive. Also
    /// text beside a sketch strip keeps one block id across passes.
    private static func runTextDocumentMerge() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-textdoc-merge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func paragraph(_ text: String) -> DocumentItem { DocumentItem(content: .textBlock(TextBlockContent(text: text))) }
        func texts(_ note: Note) -> [String] {
            note.documentItems.compactMap { if case .textBlock(let t) = $0.content { t.text } else { nil } }
        }
        do {
            let store = try NoteStore(directory: dir, coordinated: true)
            var note = Note.textDocument(title: "merge")
            note.setDocument([paragraph("a")])
            try store.save(note)
            let model = TextDocumentModel(note: note, store: store) { _ in }
            // Another device adds a paragraph.
            try await Task.sleep(for: .milliseconds(50))
            var remote = try store.load(note.id)
            remote.setDocument(remote.documentItems + [paragraph("remote")])
            remote.updatedAt = .now
            try NoteStore(directory: dir, coordinated: true).save(remote)
            // Typing here, then more typing while that save runs.
            let base = model.note.documentItems
            let local1 = paragraph("local 1"), local2 = paragraph("local 2")
            model.update(base + [local1])
            model.saveNow()
            model.update(base + [local1, local2])
            await model.waitForWrites()
            model.saveNow()
            await model.waitForWrites()
            let saved = try store.load(note.id)
            let all = Set(texts(saved))
            let ok1 = all.isSuperset(of: ["a", "remote", "local 1", "local 2"]) && Set(texts(model.note)) == all

            // Text typed beside a strip keeps its id.
            let strip = DocumentItem(content: .sketch(SketchContent()))
            let text = NSMutableAttributedString(attributedString: DocumentText.attributedText([strip]))
            text.append(NSAttributedString(string: "beside", attributes: text.attributes(at: 0, effectiveRange: nil).filter { $0.key != .attachment }))
            let first = DocumentText.items(of: text, typing: nil), second = DocumentText.items(of: text, typing: nil)
            let ok2 = first.count == 2 && first.map(\.id) == second.map(\.id) && first[0].id == strip.id
            print("[OpenInk] selftest text document merge \(ok1 && ok2 ? "PASS" : "FAIL"): saved \(texts(saved)), shown \(texts(model.note)), "
                  + "beside-strip ids stable \(ok2)")
        } catch {
            print("[OpenInk] selftest text document merge FAIL: \(error)")
        }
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
            // A second move, after the first one was saved, still carries the ink.
            step { document.moveFrame(id, by: CGPoint(x: 500, y: 0)) }
            let secondX = document.snapshot.drawing.strokes.map { $0.renderBounds.minX.rounded() }.sorted()
            step { document.moveFrame(id, by: CGPoint(x: 0, y: 500)) }
            let thirdY = document.snapshot.drawing.strokes.map { $0.renderBounds.minY.rounded() }.sorted()
            print("[OpenInk] selftest frames repeat: ink x \(movedX) → \(secondX), y → \(thirdY), frame \(document.frames.first.map { "\($0.rect.minX),\($0.rect.minY)" } ?? "-")")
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

    /// Graphs (and the other drawn blocks of 0022) survive save and reload,
    /// carry their search text, and show in a PNG export.
    private static func runItems() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-items-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "items", kind: .infinite, paper: PaperStyle(color: .white, pattern: .blank, spacing: .medium))
            try store.save(note)
            var saves = 0
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            let graph = GraphContent(functions: [.init(expression: "x^2", color: GraphContent.colors[0])])
            let id = document.addItem(.graph(graph), at: CGPoint(x: 10_000, y: 10_000), undoName: "graph")
            document.addItem(.chart(.starter), at: CGPoint(x: 11_000, y: 11_000), undoName: "chart")
            document.addItem(.diagram(.mindMap()), at: CGPoint(x: 12_000, y: 11_000), undoName: "diagram")
            document.addItem(.sticky(StickyContent(text: "memo")), at: CGPoint(x: 13_000, y: 11_000), undoName: "sticky")
            document.moveItem(id, to: CGPoint(x: 9_000, y: 9_000))
            document.itemMoved(id, from: document.items[0].origin)
            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let stored = loaded.blocks.values.compactMap { if case .graph(let g) = $0.content { g } else { nil } }
            let charts = loaded.blocks.values.compactMap { if case .chart(let c) = $0.content { c } else { nil } }
            let diagrams = loaded.blocks.values.compactMap { if case .diagram(let d) = $0.content { d } else { nil } }
            let stickies = loaded.blocks.values.compactMap { if case .sticky(let s) = $0.content { s } else { nil } }
            var snapshot = document.snapshot
            snapshot.region = document.items[0].frame
            let png = await Task.detached { snapshot.png(page: nil) }.value
            var colored = 0
            if let png, let image = UIImage(data: png)?.cgImage {
                let w = image.width, h = image.height
                var pixels = [UInt8](repeating: 255, count: w * h * 4)
                pixels.withUnsafeMutableBytes { buffer in
                    let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    context?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
                // The curve is blue: count clearly blue pixels.
                for i in stride(from: 0, to: pixels.count, by: 4) where Int(pixels[i + 2]) > Int(pixels[i]) + 80 { colored += 1 }
            }
            let ok = stored == [graph] && charts == [.starter] && diagrams.count == 1 && stickies == [StickyContent(text: "memo")]
                && loaded.recognizedText?.contains("memo") != false && loaded.formatVersion == 5 && loaded.recognizedText?.contains("x^2") != false
                && document.items[0].origin == CGPoint(x: 9_000, y: 9_000) && colored > 100
            print("[OpenInk] selftest items \(ok ? "PASS" : "FAIL"): saved \(stored.count) graph(s), \(charts.count) chart(s), \(diagrams.count) diagram(s), \(stickies.count) sticky note(s), format \(loaded.formatVersion), curve pixels \(colored)")
        } catch {
            print("[OpenInk] selftest items FAIL: \(error)")
        }
    }

    /// Cover tapes: drawn, toggled (with undo), saved, reloaded, erased, and
    /// printed in a PNG export only while covered.
    private static func runTapes() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-tapes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "tapes", kind: .infinite, paper: PaperStyle(color: .white, pattern: .blank, spacing: .medium))
            try store.save(note)
            var saves = 0
            let undo = UndoManager()
            undo.groupsByEvent = false
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            document.undoManager = { undo }
            func step(_ action: () -> Void) {
                undo.beginUndoGrouping(); action(); undo.endUndoGrouping()
            }
            let red = "#E03131FF"
            step { document.addTape(through: [CGPoint(x: 10_000, y: 10_000), CGPoint(x: 10_200, y: 10_010)], width: 24, color: red) }
            step { document.addTape(through: [CGPoint(x: 10_000, y: 10_100), CGPoint(x: 10_200, y: 10_100)], width: 24, color: red) }
            let first = document.tapes[0].id
            step { document.toggleTape(first) }
            let revealed = document.tapes[0].content.revealed
            undo.undo()
            let coveredAgain = !document.tapes[0].content.revealed
            step { document.setAllTapes(revealed: true) }
            let allRevealed = document.tapes.allSatisfy(\.content.revealed)
            step { document.toggleTape(first) }

            func redPixels() async -> Int {
                var snapshot = document.snapshot
                snapshot.region = CGRect(x: 9_950, y: 9_950, width: 300, height: 200)
                let png = await Task.detached { snapshot.png(page: nil) }.value
                guard let png, let image = UIImage(data: png)?.cgImage else { return -1 }
                let w = image.width, h = image.height
                var pixels = [UInt8](repeating: 255, count: w * h * 4)
                pixels.withUnsafeMutableBytes { buffer in
                    let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    context?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
                var count = 0
                for i in stride(from: 0, to: pixels.count, by: 4) where Int(pixels[i]) > Int(pixels[i + 2]) + 80 { count += 1 }
                return count
            }
            // One covered (first), one revealed: only the first prints.
            let oneCovered = await redPixels()
            step { document.setAllTapes(revealed: true) }
            let noneCovered = await redPixels()

            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let stored = loaded.blocks.values.compactMap { if case .tape(let t) = $0.content { t } else { nil } }
            step { document.eraseMarks([first]) }
            let afterErase = document.tapes.count
            undo.undo()
            let afterUndo = document.tapes.count
            let ok = revealed && coveredAgain && allRevealed && oneCovered > 1000 && noneCovered == 0
                && stored.count == 2 && stored.allSatisfy(\.revealed) && loaded.formatVersion == 5
                && afterErase == 1 && afterUndo == 2
            print("[OpenInk] selftest tapes \(ok ? "PASS" : "FAIL"): toggle \(revealed)/\(coveredAgain), all \(allRevealed), red px \(oneCovered) → \(noneCovered), saved \(stored.count) format \(loaded.formatVersion), erase \(afterErase) undo \(afterUndo)")
        } catch {
            print("[OpenInk] selftest tapes FAIL: \(error)")
        }
    }

    /// Stamps (0024): placed and taken off with taps, erased, resized with the
    /// lasso, saved as format 6, and printed in a PNG export.
    private static func runStamps() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-stamps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "stamps", kind: .infinite, paper: PaperStyle(color: .white, pattern: .blank, spacing: .medium))
            try store.save(note)
            var saves = 0
            let undo = UndoManager()
            undo.groupsByEvent = false
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            document.undoManager = { undo }
            func step(_ action: () -> Void) {
                undo.beginUndoGrouping(); action(); undo.endUndoGrouping()
            }
            let center = CGPoint(x: 10_000, y: 10_000)
            step { document.stamp(StampContent(symbol: "❤️", size: 60), at: center) }
            step { document.stamp(StampContent(symbol: "⭐️", size: 40), at: CGPoint(x: 10_200, y: 10_000)) }
            let placed = document.items.count
            let centered = document.items.first.map { $0.frame.midX == center.x && $0.frame.midY == center.y } ?? false
            // A second tap on the heart takes it off; undo puts it back.
            step { document.stamp(StampContent(symbol: "👍", size: 40), at: CGPoint(x: center.x + 10, y: center.y - 10)) }
            let tappedOff = document.items.count
            undo.undo()
            let restored = document.items.count
            let star = document.items[1].id
            step { document.eraseMarks([star]) }
            let erased = document.items.count
            undo.undo()
            var objects = LassoObjects()
            objects.items = [document.items[0].id]
            step { document.transformObjects(objects, by: CGAffineTransform(scaleX: 2, y: 2)) }
            let grown = if case .stamp(let s) = document.items[0].content { s.size } else { 0.0 }

            var snapshot = document.snapshot
            snapshot.region = document.items[0].frame
            let png = await Task.detached { snapshot.png(page: nil) }.value
            var red = 0
            if let png, let image = UIImage(data: png)?.cgImage {
                let w = image.width, h = image.height
                var pixels = [UInt8](repeating: 255, count: w * h * 4)
                pixels.withUnsafeMutableBytes { buffer in
                    let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    context?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
                for i in stride(from: 0, to: pixels.count, by: 4) where Int(pixels[i]) > Int(pixels[i + 2]) + 80 { red += 1 }
            }
            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let stored = loaded.blocks.values.compactMap { if case .stamp(let s) = $0.content { s } else { nil } }
            let ok = placed == 2 && centered && tappedOff == 1 && restored == 2 && erased == 1 && grown == 120
                && red > 1000 && stored.count == 2 && loaded.formatVersion == 6
            print("[OpenInk] selftest stamps \(ok ? "PASS" : "FAIL"): placed \(placed) centered \(centered), tap off \(tappedOff) undo \(restored), erase \(erased), lasso size \(grown), red px \(red), saved \(stored.count) format \(loaded.formatVersion)")
        } catch {
            print("[OpenInk] selftest stamps FAIL: \(error)")
        }
    }

    /// Formulas survive save and reload, show in search text, and appear in a
    /// PDF export (dark pixels where the formula is).
    private static func runMath() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-math-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "math", kind: .infinite, paper: PaperStyle(color: .white, pattern: .blank, spacing: .medium))
            try store.save(note)
            var saves = 0
            let undo = UndoManager()
            undo.groupsByEvent = false
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            document.undoManager = { undo }
            func step(_ action: () -> Void) {
                undo.beginUndoGrouping(); action(); undo.endUndoGrouping()
            }
            let center = CGPoint(x: 10_000, y: 10_000)
            var id = BlockID()
            step { id = document.addMath(at: center, latex: #"\frac{a}{b} + \sqrt{x}"#) }
            let size = document.maths.first?.size ?? .zero
            step { document.setMath(id, MathContent(latex: #"E = mc^2"#, fontSize: 40)) }
            let edited = document.maths.first?.content.latex
            undo.undo()
            let undone = document.maths.first?.content.latex
            undo.redo()
            document.saveNow()
            for _ in 0..<100 where saves < 1 { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let stored = loaded.blocks.values.compactMap { if case .math(let m) = $0.content { m } else { nil } }
            // Export the area around the formula and look for ink.
            var snapshot = document.snapshot
            let frame = document.maths.first?.frame ?? .null
            snapshot.region = frame.insetBy(dx: -40, dy: -40)
            let png = await Task.detached { snapshot.png(page: nil) }.value
            var dark = 0
            if let png, let image = UIImage(data: png)?.cgImage {
                let w = image.width, h = image.height
                var pixels = [UInt8](repeating: 255, count: w * h * 4)
                pixels.withUnsafeMutableBytes { buffer in
                    let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    context?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
                for i in stride(from: 0, to: pixels.count, by: 4) where Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) < 200 { dark += 1 }
            }
            let ok = size.width > 40 && edited == "E = mc^2" && undone == #"\frac{a}{b} + \sqrt{x}"#
                && stored == [MathContent(latex: "E = mc^2", fontSize: 40)] && loaded.formatVersion == 4
                && loaded.recognizedText?.contains("mc^2") != false && dark > 50
            print("[OpenInk] selftest math \(ok ? "PASS" : "FAIL"): size \(size), edit/undo \(edited ?? "-") / \(undone ?? "-"), saved \(stored.map(\.latex)), format \(loaded.formatVersion), export dark pixels \(dark)")
        } catch {
            print("[OpenInk] selftest math FAIL: \(error)")
        }
    }

    /// Frames in an iCloud note: after each save iCloud may touch the file,
    /// so the next save goes through the merge path. Moving the frame again
    /// must still carry its ink, without leaving a copy behind.
    private static func runFramesSynced() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-frames-sync-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func stroke(_ x: CGFloat, _ y: CGFloat) -> PKStroke {
            let points = (0..<10).map { j in
                PKStrokePoint(location: CGPoint(x: x + CGFloat(j) * 3, y: y), timeOffset: Double(j) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        }
        do {
            let store = try NoteStore(directory: dir, coordinated: true)
            var note = Note(title: "frames sync", kind: .infinite)
            try note.setCanvasInk(InkContent(PKDrawing(strokes: [stroke(100, 100), stroke(200, 300)])).strokes)
            try store.save(note)
            var saves = 0
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in saves += 1 }
            document.addFrame(CGRect(x: 0, y: 0, width: 500, height: 500))
            guard let id = document.frames.first?.id else { return }
            let file = store.folder(for: note.id).appending(path: "note.json")
            var log: [String] = []
            for (n, delta) in [CGPoint(x: 1500, y: 0), CGPoint(x: 0, y: 1500), CGPoint(x: 700, y: 700)].enumerated() {
                document.moveFrame(id, by: delta)
                let target = saves + 1
                document.saveNow()
                for _ in 0..<100 where saves < target { try await Task.sleep(for: .milliseconds(50)) }
                try await Task.sleep(for: .milliseconds(200))
                // What iCloud does after an upload: the file's date changes.
                try? FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(Double(n + 1))], ofItemAtPath: file.path(percentEncoded: false))
                let frame = document.frames.first.map { CGRect($0.rect) } ?? .null
                let strokes = document.snapshot.drawing.strokes
                let inside = strokes.filter { frame.contains(CGPoint(x: $0.renderBounds.midX, y: $0.renderBounds.midY)) }.count
                log.append("move \(n + 1): \(strokes.count) strokes, \(inside) inside")
            }
            let loaded = try store.load(note.id)
            let frame = loaded.canvasFrames.first.map { CGRect($0.rect) } ?? .null
            let saved = loaded.canvasInk()
            let savedInside = saved.filter { $0.bounds.map { frame.contains(CGPoint(x: CGRect($0).midX, y: CGRect($0).midY)) } ?? false }.count
            let ok = log.allSatisfy { $0.hasSuffix("2 strokes, 2 inside") } && saved.count == 2 && savedInside == 2
            print("[OpenInk] selftest frames sync \(ok ? "PASS" : "FAIL"): \(log.joined(separator: "; ")); saved \(saved.count) strokes, \(savedInside) inside")
        } catch {
            print("[OpenInk] selftest frames sync FAIL: \(error)")
        }
    }

    /// Another device writes the open note (simulated by a second store on
    /// the same folder); the editor's next save merges instead of overwriting,
    /// and an idle editor picks up the new version.
    /// A note reopened while its closed editor still reads the handwriting
    /// keeps the text that reading stores: the new editor's saves don't put
    /// the older text (here none) back.
    private static func runReopenRecognition() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-reopenocr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let points = (0..<20).map { j in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(j) * 4, y: 100 + sin(CGFloat(j)) * 10), timeOffset: Double(j) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "reopen", kind: .infinite)
            try store.save(note)
            let first = NoteDocument(note: try store.load(note.id), store: store) { _ in }
            first.drawingChanged(PKDrawing(strokes: [stroke]))
            first.close()
            await first.waitForWrites()
            let second = NoteDocument(note: try store.load(note.id), store: store) { _ in }
            // The closed editor's reading lands, then the reopened editor saves.
            for _ in 0..<100 where (try? store.load(note.id))?.recognizedText == nil { try await Task.sleep(for: .milliseconds(50)) }
            let read = try store.load(note.id).recognizedText
            try await Task.sleep(for: .seconds(5))
            second.toggleBookmark(0)
            second.saveNow()
            await second.waitForWrites()
            let after = try store.load(note.id).recognizedText
            let ok = read != nil && after != nil
            print("[OpenInk] selftest reopen recognition \(ok ? "PASS" : "FAIL"): closed editor stored \(read.debugDescription), after the reopened editor saved \(after.debugDescription)")
        } catch {
            print("[OpenInk] selftest reopen recognition FAIL: \(error)")
        }
    }

    /// In a synced folder, the library tagging the open note isn't a change
    /// from another device: the editor's next save keeps the tag without
    /// replacing the note on screen, so its undo history stays.
    private static func runSyncedLibraryEdit() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-synclib-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let points = (0..<10).map { j in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(j) * 3, y: 100), timeOffset: Double(j) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        do {
            let store = try NoteStore(directory: dir, coordinated: true)
            let note = Note(title: "synced", kind: .page)
            try store.save(note)
            let document = NoteDocument(note: try store.load(note.id), store: store) { _ in }
            let undo = UndoManager()
            document.undoManager = { undo }
            document.drawingChanged(PKDrawing(strokes: [stroke]))
            undo.registerUndo(withTarget: document) { $0.drawingChanged(PKDrawing()) }
            document.saveNow()
            await document.waitForWrites()
            try await Task.sleep(for: .milliseconds(20))
            _ = try store.update(note.id) { $0.tags = ["library"] }
            document.toggleBookmark(0)
            document.saveNow()
            await document.waitForWrites()
            let saved = try store.load(note.id)
            let ok = undo.canUndo && saved.tags == ["library"] && saved.pageInk.joined().count == 1 && document.debugDrawing.strokes.count == 1
            print("[OpenInk] selftest synced library edit \(ok ? "PASS" : "FAIL"): undo kept \(undo.canUndo), tags \(saved.tags), saved ink \(saved.pageInk.joined().count), on screen \(document.debugDrawing.strokes.count)")
        } catch {
            print("[OpenInk] selftest synced library edit FAIL: \(error)")
        }
    }

    /// A save that finds the note changed elsewhere merges and shows the
    /// merged note; a stroke drawn while that save was being written (after
    /// its snapshot) must survive, on screen and on disk.
    private static func runMergeWhileEditing() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-mergeedit-\(UUID().uuidString)")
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
            var note = Note(title: "merge edit", kind: .infinite)
            try note.setCanvasInk(InkContent(PKDrawing(strokes: [stroke(10, 10)])).strokes)
            try here.save(note)
            let document = NoteDocument(note: try here.load(note.id), store: here) { _ in }
            try await Task.sleep(for: .milliseconds(1100))
            var remote = try there.load(note.id)
            try remote.setCanvasInk(remote.canvasInk() + InkContent(PKDrawing(strokes: [stroke(3000, 10)])).strokes)
            remote.updatedAt = .now
            try there.save(remote)

            // b starts a new area tile, c is drawn into it during the save.
            let a = stroke(10, 10), b = stroke(1500, 40), c = stroke(1520, 80)
            document.drawingChanged(PKDrawing(strokes: [a, b]))
            document.saveNow()                                   // merges with the remote stroke
            document.drawingChanged(PKDrawing(strokes: [a, b, c]))  // drawn while it is written
            await document.waitForWrites()
            document.saveNow()
            await document.waitForWrites()
            document.saveNow()
            await document.waitForWrites()
            let onScreen = document.snapshot.drawing.strokes.count
            let saved = try here.load(note.id).canvasInk().count
            let ok = onScreen == 4 && saved == 4
            print("[OpenInk] selftest merge while editing \(ok ? "PASS" : "FAIL"): on screen \(onScreen), saved \(saved) (want 4: original, remote, two drawn here)")
        } catch {
            print("[OpenInk] selftest merge while editing FAIL: \(error)")
        }
    }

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
            let found = pages.count >= 2 && pages[0].lowercased().contains("pendul") && pages[1].lowercased().contains("matri")
            document.movePage(1, to: 0)
            let moved = document.recognizedPages ?? []
            let followed = moved.count >= 2 && moved[0].lowercased().contains("matri") && moved[1].lowercased().contains("pendul")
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
        // Scribbles with a tilted pencil, like shading.
        let strokes = (0..<6).map { row -> PKStroke in
            let points = (0..<80).map { i -> PKStrokePoint in
                let x: CGFloat = 60 + CGFloat(i) * 8
                let y: CGFloat = 120 + CGFloat(row) * 60 + sin(CGFloat(i) / 4) * 25
                return PKStrokePoint.make(location: CGPoint(x: x, y: y),
                                   timeOffset: Double(i) * 0.01, size: CGSize(width: 2, height: 2), opacity: 0.6, force: 1,
                                   azimuth: 0.3, altitude: 0.35, secondaryScale: 8, threshold: 0.4, lateralJitter: nil)
            }
            return PKStroke(ink: PKInk(.pencil, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now),
                            transform: .identity, mask: nil, randomSeed: UInt32(42 + row))
        }
        let region = CGRect(x: 0, y: 0, width: 820, height: 560)
        /// Dark pixels in `image` drawn on white into a known RGBA layout.
        func coverage(_ image: CGImage?) -> Int {
            guard let image else { return 0 }
            let width = Int(region.width), height = Int(region.height)
            var pixels = [UInt8](repeating: 255, count: width * height * 4)
            let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.setFillColor(UIColor.white.cgColor)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { return 0 }
            var count = 0
            for i in stride(from: 0, to: pixels.count, by: 4) where Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) < 600 { count += 1 }
            return count
        }
        /// Ink as on light paper, whatever the system appearance.
        func render(_ drawing: PKDrawing) -> CGImage? {
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                image = drawing.image(from: region, scale: 1)
            }
            return image.cgImage
        }
        do {
            let original = PKDrawing(strokes: strokes)
            let saved = try JSONEncoder().encode(InkContent(original))
            let reloaded = PKDrawing(try JSONDecoder().decode(InkContent.self, from: saved))
            // What saving did before the texture values were kept.
            let withoutTexture = PKDrawing(strokes: try JSONDecoder().decode(InkContent.self, from: saved).strokes.map { stroke in
                var plain = stroke
                plain.points = plain.points.map { var p = $0; p.secondaryScale = nil; p.threshold = nil; p.lateralJitter = nil; return p }
                plain.randomSeed = nil
                return PKStroke(plain)
            })
            // The reloaded ink through the PDF export, rendered back to pixels.
            let snapshot = NoteSnapshot(title: "pencil", drawing: reloaded, paper: PaperStyle(color: .white, pattern: .blank, spacing: .medium),
                                        pages: nil, pdf: nil, region: region)
            let pdfURL = try snapshot.writePDF()
            var pdfImage: CGImage?
            if let page = CGPDFDocument(pdfURL as CFURL)?.page(at: 1) {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                pdfImage = UIGraphicsImageRenderer(size: region.size, format: format).image { context in
                    UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: region.size))
                    context.cgContext.translateBy(x: 0, y: region.height)
                    context.cgContext.scaleBy(x: 1, y: -1)
                    context.cgContext.drawPDFPage(page)
                }.cgImage
            }
            let before = coverage(render(original)), after = coverage(render(reloaded))
            let old = coverage(render(withoutTexture)), pdf = coverage(pdfImage)
            func percent(_ n: Int) -> Int { n * 100 / max(before, 1) }
            let ok = percent(after) >= 90 && percent(after) <= 110 && percent(pdf) >= 80 && reloaded.strokes.first?.randomSeed == 42
            print("[OpenInk] selftest pencil texture \(ok ? "PASS" : "FAIL"): dark pixels original \(before), reloaded \(percent(after))%, PDF \(percent(pdf))%, old saving \(percent(old))%")
        } catch {
            print("[OpenInk] selftest pencil texture FAIL: \(error)")
        }
    }

    /// A marker or fountain pen stroke turned with the lasso keeps the slant
    /// of its nib when saved: ink is stored with the turn applied to its
    /// points, and the nib (azimuth) has to turn with them.
    private static func runTurnedInk() {
        var worst = 0.0
        for ink in [PKInk.InkType.marker, .fountainPen] {
            let points = (0..<30).map { i in
                PKStrokePoint(location: CGPoint(x: 100 + Double(i) * 10, y: 200 + sin(Double(i) / 3) * 20), timeOffset: Double(i) * 0.01,
                              size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            let stroke = PKStroke(ink: PKInk(ink, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
            for angle in [Double.pi / 4, .pi / 2, 2.5] {
                let center = CGPoint(x: 250, y: 200)
                let turn = CGAffineTransform(translationX: -center.x, y: -center.y).concatenating(CGAffineTransform(rotationAngle: angle))
                    .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
                let turned = LassoController.transformed(stroke, by: turn)
                guard let stored = PKDrawing(InkContent(PKDrawing(strokes: [turned]))).strokes.first else { worst = .infinity; continue }
                let a = turned.renderBounds, b = stored.renderBounds
                worst = max(worst, abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.maxX - b.maxX), abs(a.maxY - b.maxY))
            }
        }
        print("[OpenInk] selftest turned ink \(worst <= 2 ? "PASS" : "FAIL"): bounds move by up to \(String(format: "%.1f", worst)) pt when saved")
    }

    /// Moving several notes and folders at once (selection mode), favoriting
    /// and deleting several: what's written survives reopening the library,
    /// a folder never moves into its own subfolder, and nothing else changes.
    private static func runLibraryMove() {
        let dir = URL.temporaryDirectory.appending(path: "selftest-library-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let top = Folder(name: "A"), inner = Folder(name: "B", parentID: top.id), other = Folder(name: "C")
            try store.saveFolders([top, inner, other])
            var ids: [UUID] = []
            for index in 0..<6 {
                var note = Note(title: "n\(index)", kind: .infinite, paper: .default, folderID: index < 3 ? inner.id : nil)
                note.updatedAt = Date(timeIntervalSince1970: 1_000_000 + Double(index))
                try store.save(note)
                ids.append(note.id)
            }
            let library = Library(store: store)
            let plan = library.move(notes: [ids[0], ids[1], ids[3]], folders: [inner.id], to: other.id)
            let refused = library.move(notes: [UUID](), folders: [other.id], to: inner.id)
            library.setFavorite([ids[0], ids[4]], to: true)
            library.delete([ids[5]])
            let reopened = Library(store: store)
            func folderOf(_ id: UUID) -> UUID?? { reopened.notes.first { $0.id == id }.map(\.folderID) }
            let notesOK = folderOf(ids[0]) == .some(other.id) && folderOf(ids[1]) == .some(other.id)
                && folderOf(ids[2]) == .some(inner.id) && folderOf(ids[3]) == .some(other.id) && folderOf(ids[4]) == .some(nil)
            let foldersOK = reopened.folder(inner.id)?.parentID == other.id && reopened.folder(top.id)?.parentID == nil && reopened.folder(other.id)?.parentID == nil
                && reopened.folders.count == 3
            let favorites = Set(reopened.notes.filter(\.isFavorite).map(\.id))
            let datesKept = reopened.notes.allSatisfy { meta in
                ids.firstIndex(of: meta.id).map { meta.updatedAt == Date(timeIntervalSince1970: 1_000_000 + Double($0)) } ?? false
            }
            let ok = notesOK && foldersOK && plan.notes.count == 3 && plan.folders == [inner.id]
                && refused.isEmpty && refused.refused == [other.id] && favorites == [ids[0], ids[4]]
                && reopened.notes.count == 5 && reopened.trash.map(\.note.id) == [ids[5]] && datesKept
            print("[OpenInk] selftest library move \(ok ? "PASS" : "FAIL"): notes \(notesOK), folders \(foldersOK), refused \(refused.refused.count), favorites \(favorites.count), trash \(reopened.trash.count), dates kept \(datesKept)")
        } catch {
            print("[OpenInk] selftest library move FAIL: \(error)")
        }
    }

    /// `folders.json` written by an app before folder colors and icons
    /// (0029) reads and re-saves byte for byte; a styled folder and a cleared
    /// one round-trip through `Library` and a fresh read.
    private static func runFolderStyle() {
        struct OldFolder: Codable {
            let id: UUID
            var name: String
            var parentID: UUID?
            var createdAt: Date
        }
        let dir = URL.temporaryDirectory.appending(path: "selftest-folderstyle-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let top = OldFolder(id: UUID(), name: "수업", parentID: nil, createdAt: .now)
            let inner = OldFolder(id: UUID(), name: "수학", parentID: top.id, createdAt: .now)
            let other = OldFolder(id: UUID(), name: "아이디어", parentID: nil, createdAt: .now)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let oldBytes = try encoder.encode([top, inner, other])
            let file = dir.appending(path: "folders.json")
            try oldBytes.write(to: file)

            let library = Library(store: store)
            let oldRead = library.folders.map(\.name) == ["수업", "수학", "아이디어"] && library.folder(inner.id)?.parentID == top.id
                && library.folders.allSatisfy { $0.color == nil && $0.icon == nil }
            try store.saveFolders(library.folders)
            let sameBytes = try Data(contentsOf: file) == oldBytes

            library.setFolderStyle(top.id, color: "#3E7BFAFF", icon: .symbol("graduationcap"))
            library.setFolderStyle(inner.id, color: "#33996600", icon: .emoji("📐"))
            library.setFolderStyle(other.id, color: "#E5484DFF", icon: .emoji("💡"))
            library.setFolderStyle(other.id, color: nil, icon: nil)
            let reopened = Library(store: store)
            let styled = reopened.folder(top.id)?.color == "#3E7BFAFF" && reopened.folder(top.id)?.icon == .symbol("graduationcap")
                && reopened.folder(inner.id)?.color == "#33996600" && reopened.folder(inner.id)?.icon == .emoji("📐")
                && reopened.folder(inner.id)?.parentID == top.id
            let cleared = reopened.folder(other.id).map { $0.color == nil && $0.icon == nil } ?? false
            let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            let shape = text.contains(#""icon":{"symbol":"graduationcap"}"#) && text.contains(#""icon":{"emoji":"📐"}"#)
            // Cleared again, the file is what the old app wrote.
            reopened.setFolderStyle(top.id, color: nil, icon: nil)
            reopened.setFolderStyle(inner.id, color: nil, icon: nil)
            let backToOld = try Data(contentsOf: file) == oldBytes
            let ok = oldRead && sameBytes && styled && cleared && shape && backToOld
            print("[OpenInk] selftest folder style \(ok ? "PASS" : "FAIL"): old file read \(oldRead), re-saved byte-identical \(sameBytes), styled round trip \(styled), cleared \(cleared), stored shape \(shape), cleared back to old bytes \(backToOld)")
        } catch {
            print("[OpenInk] selftest folder style FAIL: \(error)")
        }
    }

    /// Manual order (0030): `meta.json` and `folders.json` written before
    /// ranks existed read and re-save byte for byte; arranging writes only
    /// the item that moved (a note's `meta.json`, or `folders.json`), and
    /// the order survives reopening the library.
    private static func runLibraryRanks() {
        let dir = URL.temporaryDirectory.appending(path: "selftest-ranks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let folder = Folder(name: "F", createdAt: Date(timeIntervalSince1970: 1_000_000))
            try store.saveFolders([folder])
            var ids: [UUID] = []
            for index in 0..<3 {
                let note = Note(title: "n\(index)", kind: .infinite, createdAt: Date(timeIntervalSince1970: 1_000_000 + Double(index + 1) * 10))
                try store.save(note)
                ids.append(note.id)
            }
            func meta(_ id: UUID) throws -> Data { try Data(contentsOf: store.folder(for: id).appending(path: "meta.json")) }
            func body(_ id: UUID) throws -> Data { try Data(contentsOf: store.folder(for: id).appending(path: "note.json")) }
            let foldersFile = dir.appending(path: "folders.json")
            let oldMeta = try ids.map(meta), oldBody = try ids.map(body), oldFolders = try Data(contentsOf: foldersFile)

            // Old files: no rank anywhere; re-saving changes nothing.
            let library = Library(store: store)
            let unranked = library.notes.allSatisfy { $0.rank == nil } && library.folders.allSatisfy { $0.rank == nil }
            try store.saveFolders(library.folders)
            try store.update(ids[0]) { _ in }
            let sameBytes = try Data(contentsOf: foldersFile) == oldFolders && meta(ids[0]) == oldMeta[0] && body(ids[0]) == oldBody[0]

            // Unranked, newest first: n2, n1, n0, F. Put F first, then n0 between n2 and n1.
            let start = library.items(in: nil, by: .manual).map(\.name)
            library.arrange(notes: [], folders: [folder.id], in: nil, beside: .note(ids[2]), after: false)
            let afterFolder = try ids.map(meta)
            let notesUntouched = afterFolder == oldMeta
            // n0 after n2: n2 needs a rank too now (unranked items follow ranked ones).
            library.arrange(notes: [ids[0]], folders: [], in: nil, beside: .note(ids[2]), after: true)
            let afterNote = try ids.map(meta)
            // n1 between F and n2, both ranked: only n1 is rewritten.
            library.arrange(notes: [ids[1]], folders: [], in: nil, beside: .note(ids[2]), after: false)
            let afterThird = try ids.map(meta)
            let onlyMoved = notesUntouched && afterThird[0] == afterNote[0] && afterThird[2] == afterNote[2] && afterThird[1] != afterNote[1]
            let reopened = Library(store: store)
            let order = reopened.items(in: nil, by: .manual).map(\.name)
            let texts = try [meta(ids[0]), body(ids[0]), Data(contentsOf: foldersFile)].map { String(decoding: $0, as: UTF8.self) }
            let stored = texts.allSatisfy { $0.contains(#""rank":"#) }
            let ok = unranked && sameBytes && start == ["n2", "n1", "n0", "F"] && order == ["F", "n1", "n2", "n0"] && onlyMoved && stored
            print("[OpenInk] selftest library ranks \(ok ? "PASS" : "FAIL"): old files unranked \(unranked), re-saved byte-identical \(sameBytes), order \(start) → \(order), only moved item rewritten \(onlyMoved), stored \(stored)")
        } catch {
            print("[OpenInk] selftest library ranks FAIL: \(error)")
        }
    }

    /// A note open in an editor (another window) is moved, favorited, renamed,
    /// tagged and reordered in the library; the editor's next two saves
    /// (in a local, uncoordinated store) keep every one of those changes.
    private static func runLibraryWhileOpen() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-open-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let folder = Folder(name: "F")
            try store.saveFolders([folder])
            let open = Note(title: "open", kind: .infinite, createdAt: Date(timeIntervalSince1970: 1_000_000))
            let other = Note(title: "other", kind: .infinite, folderID: folder.id, createdAt: Date(timeIntervalSince1970: 2_000_000))
            try store.save(open)
            try store.save(other)
            let library = Library(store: store)
            let document = NoteDocument(note: try store.load(open.id), store: store) { library.didSave($0) }
            library.move(notes: [open.id], to: folder.id)
            library.toggleFavorite(open.id)
            library.setTags(open.id, to: ["kept"])
            library.rename(open.id, to: "renamed")
            library.arrange(notes: [open.id], folders: [], in: folder.id, beside: .note(other.id), after: true)
            let wanted = library.notes.first { $0.id == open.id }
            func stroke(_ x: CGFloat) -> PKStroke {
                let points = (0..<10).map { j in
                    PKStrokePoint(location: CGPoint(x: x + CGFloat(j) * 4, y: 100), timeOffset: Double(j) * 0.01,
                                  size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }
                return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
            }
            document.drawingChanged(PKDrawing(strokes: [stroke(100)]))
            document.saveNow()
            await document.waitForWrites()
            document.drawingChanged(PKDrawing(strokes: [stroke(100), stroke(300)]))
            document.saveNow()
            await document.waitForWrites()
            let reopened = Library(store: store)
            let now = reopened.notes.first { $0.id == open.id }
            let kept = now?.folderID == folder.id && now?.isFavorite == true && now?.tags == ["kept"] && now?.title == "renamed"
                && now?.rank != nil && now?.rank == wanted?.rank
            let order = reopened.items(in: folder.id, by: .manual).map(\.name)
            let onScreen = library.notes.first { $0.id == open.id }.map { $0.folderID == folder.id && $0.isFavorite && $0.title == "renamed" } ?? false
            let ink = (try? store.load(open.id).canvasInk().count) ?? 0
            let ok = kept && order == ["other", "renamed"] && onScreen && ink == 2 && document.title == "renamed"
            print("[OpenInk] selftest library while open \(ok ? "PASS" : "FAIL"): library changes kept \(kept), order \(order), list \(onScreen), strokes \(ink), editor title \(document.title)")
        } catch {
            print("[OpenInk] selftest library while open FAIL: \(error)")
        }
    }

    /// Renumbering a big place (gaps too small): 150 notes, the main thread
    /// only updates the list; the writes run in the background, and the
    /// order survives reopening.
    private static func runRankRenumber() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-renumber-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let count = 150
            var ids: [UUID] = []
            for index in 0..<count {
                var note = Note(title: "n\(index)", kind: .infinite)
                note.rank = 1 + Double(index) * 1e-8
                try store.save(note)
                ids.append(note.id)
            }
            let library = Library(store: store)
            let clock = ContinuousClock()
            var result: (arranged: Bool, refused: [UUID]) = (false, [])
            let mainThread = clock.measure {
                result = library.arrange(notes: [ids[count - 1]], folders: [], in: nil, beside: .note(ids[0]), after: true)
            }
            let shown = library.items(in: nil, by: .manual).prefix(3).map(\.name)
            let total = await clock.measure { await library.finishRankWrites() }
            let reopened = Library(store: store)
            let order = reopened.items(in: nil, by: .manual).map(\.name)
            let expected = ["n0", "n\(count - 1)"] + (1..<(count - 1)).map { "n\($0)" }
            let ok = result.arranged && order == expected && shown == ["n0", "n\(count - 1)", "n1"] && mainThread < .milliseconds(100)
            print("[OpenInk] selftest rank renumber \(ok ? "PASS" : "FAIL"): \(count) notes, main thread \(mainThread), background writes \(total), order kept \(order == expected)")
        } catch {
            print("[OpenInk] selftest rank renumber FAIL: \(error)")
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

    /// Picture edits (0028): an edited, turned picture saves as format 7 and
    /// comes back the same, drawn right in exports; an old picture block
    /// (no edits) loads and saves unchanged and keeps its format.
    private static func runImageEdits() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-image-edits-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            // An old note, written as 0.3.x wrote it.
            let oldJSON = #"{"image":{"file":"old.jpg","size":{"height":200,"width":300}}}"#
            let oldContent = try JSONDecoder().decode(BlockContent.self, from: Data(oldJSON.utf8))
            var old = Note(title: "old picture", kind: .infinite)
            let oldID = BlockID()
            try old.insert(Block(id: oldID, placement: .canvas(origin: Point(x: 100, y: 100)), content: oldContent))
            try store.save(old)
            var oldSaved = false
            let oldDocument = NoteDocument(note: try store.load(old.id), store: store) { _ in oldSaved = true }
            let oldImage = oldDocument.images.first
            oldDocument.moveImage(oldID, to: CGRect(x: 120, y: 100, width: 300, height: 200))
            oldDocument.saveNow()
            for _ in 0..<100 where !oldSaved { try await Task.sleep(for: .milliseconds(50)) }
            let oldLoaded = try store.load(old.id)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let oldBack = try oldLoaded.blocks[oldID].map { String(decoding: try encoder.encode($0.content), as: UTF8.self) } ?? ""
            let oldMeta = try store.list().first { $0.id == old.id }?.formatVersion
            let oldOK = oldImage?.edits == ImageEdits() && oldBack == oldJSON && oldLoaded.formatVersion == 2 && oldMeta == 2

            // A new picture, edited and turned.
            let note = Note(title: "edited picture", kind: .infinite)
            try store.save(note)
            var saved = false
            let document = NoteDocument(note: note, store: store) { _ in saved = true }
            document.addImage(DebugImageEdit.sample(), at: CGPoint(x: 1000, y: 1000))
            guard let id = document.images.first?.id else { throw CocoaError(.featureUnsupported) }
            var problems = await DebugImageEdit.apply(to: document, id: id, pause: false)
            document.saveNow()
            for _ in 0..<100 where !saved { try await Task.sleep(for: .milliseconds(50)) }
            let loaded = try store.load(note.id)
            let meta = try store.list().first { $0.id == note.id }?.formatVersion
            let reopened = NoteDocument(note: loaded, store: store) { _ in }
            if reopened.images != document.images { problems.append("reloaded \(reopened.images) ≠ \(document.images)") }
            if loaded.formatVersion != 7 || meta != 7 { problems.append("format \(loaded.formatVersion) meta \(String(describing: meta))") }
            if let image = reopened.images.first {
                let placed: PlacedImage = (image.frame, reopened.imageURL(image.file), image.edits)
                problems += await Task.detached { DebugImageEdit.checkDrawing(placed) }.value
            }
            // Undo and redo a turn and an editor change (reset crop and style).
            let manager = UndoManager()
            manager.groupsByEvent = false
            reopened.undoManager = { manager }
            let edited = reopened.images
            manager.beginUndoGrouping()
            reopened.rotateImage(id, to: 180)
            reopened.imageRotated(id, from: 90)
            manager.endUndoGrouping()
            manager.beginUndoGrouping()
            reopened.setImageEdits(id, ImageEdits(rotation: 180))
            manager.endUndoGrouping()
            let reset = reopened.images
            if reset.first?.edits != ImageEdits(rotation: 180) || reset.first?.frame.width != 420 { problems.append("reset \(reset)") }
            manager.undo(); manager.undo()
            if reopened.images != edited { problems.append("undo → \(reopened.images)") }
            manager.redo(); manager.redo()
            if reopened.images != reset { problems.append("redo → \(reopened.images)") }
            let ok = oldOK && problems.isEmpty
            print("[OpenInk] selftest image edits \(ok ? "PASS" : "FAIL"): old \(oldOK) format \(oldLoaded.formatVersion)/\(String(describing: oldMeta)), "
                  + "edited format \(loaded.formatVersion)/\(String(describing: meta))" + (problems.isEmpty ? "" : " — " + problems.joined(separator: "; ")))
        } catch {
            print("[OpenInk] selftest image edits FAIL: \(error)")
        }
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

    /// A text box still being edited when another edit happens (a sticky
    /// note added, a table moved) is finished as its own step first, so
    /// undoing everything leaves no text box, and redoing brings both back.
    static func runTextUndo() {
        let dir = URL.temporaryDirectory.appending(path: "selftest-textundo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "text undo", kind: .infinite)
            try store.save(note)
            let undo = UndoManager()
            undo.groupsByEvent = false
            let document = NoteDocument(note: note, store: store) { _ in }
            document.undoManager = { undo }
            func step(_ action: () -> Void) { undo.beginUndoGrouping(); action(); undo.endUndoGrouping() }
            step {
                document.addText(at: CGPoint(x: 300, y: 300))
                if let id = document.editingText { document.changeText(id, to: "typed") }
            }
            step { _ = document.addItem(.sticky(StickyContent(text: "s")), at: CGPoint(x: 800, y: 300), undoName: "sticky") }
            let editing = document.editingText
            var undone = 0
            while undo.canUndo, undone < 10 { undo.undo(); undone += 1 }
            let bottom = (document.texts.count, document.items.count)
            while undo.canRedo { undo.redo() }
            let top = (document.texts.map(\.text), document.items.count)
            let ok = editing == nil && bottom == (0, 0) && top.0 == ["typed"] && top.1 == 1
            print("[OpenInk] selftest text undo \(ok ? "PASS" : "FAIL"): editing after next edit \(editing == nil ? "ended" : "still on"), undo all → texts \(bottom.0) items \(bottom.1), redo all → \(top.0) items \(top.1)")
        } catch {
            print("[OpenInk] selftest text undo FAIL: \(error)")
        }
    }

    /// Inserting, deleting and moving pages are undo steps (decision 0010):
    /// undo puts ink, pictures, bookmarks and the page count back exactly,
    /// a deleted page's picture file stays until the note closes, and redo
    /// repeats the edit. Before, page edits weren't undoable and the next
    /// undo restored ink from before the edit onto the rearranged pages.
    static func runPageUndo() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-pageundo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func stroke(_ y: CGFloat) -> PKStroke {
            let points = (0..<10).map { j in
                PKStrokePoint(location: CGPoint(x: 100 + CGFloat(j) * 4, y: y), timeOffset: Double(j) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        }
        do {
            let store = try NoteStore(directory: dir)
            var note = Note(title: "page undo", kind: .page)
            let layout = note.pageLayout
            try note.setPages([[], [], []], size: PageLayout.a4)
            try store.save(note)
            let undo = UndoManager()
            undo.groupsByEvent = false
            let document = NoteDocument(note: note, store: store) { _ in }
            document.undoManager = { undo }
            func step(_ action: () -> Void) { undo.beginUndoGrouping(); action(); undo.endUndoGrouping() }
            let ys = (0..<3).map { layout.frame(ofPage: $0).minY + 200 }
            document.drawingChanged(PKDrawing(strokes: ys.map { stroke(CGFloat($0)) }))
            let picture = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100)).image { context in
                UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            }
            step { document.addImage(picture, at: CGPoint(x: 300, y: ys[1] + 300)) }
            document.toggleBookmark(2)
            func look() -> String {
                "\(document.pageCount)|\(document.debugDrawing.strokes.map { Int($0.renderBounds.midY) }.sorted())|\(document.images.map { Int($0.frame.midY) })|\(document.bookmarks)"
            }
            let start = look()
            var results: [String] = []
            for (name, edit) in [("delete", { document.deletePage(1) }), ("move", { document.movePage(2, to: 0) }),
                                 ("insert", { document.insertPage(after: 0) })] as [(String, () -> Void)] {
                step(edit)
                let changed = look()
                undo.undo()
                let undone = look()
                let file = document.images.first.map { FileManager.default.fileExists(atPath: document.imageURL($0.file).path(percentEncoded: false)) } ?? false
                undo.redo()
                let redone = look()
                undo.undo()
                let ok = changed != start && undone == start && redone == changed && look() == start && file
                results.append("\(name) \(ok ? "ok" : "FAILED: \(start) → \(changed) → undo \(undone) → redo \(redone), file \(file)")")
            }
            let ok = results.allSatisfy { $0.hasSuffix(" ok") }
            print("[OpenInk] selftest page undo \(ok ? "PASS" : "FAIL"): \(results.joined(separator: ", "))")
        } catch {
            print("[OpenInk] selftest page undo FAIL: \(error)")
        }
    }

    /// Text document (0033 spike): styled paragraphs survive the editor's
    /// attributed text and a save through `TextDocumentModel`, the note is format 9
    /// with a thumbnail, and an older note in the same store is left byte-identical.
    private static func runTextDocument() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-textdoc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            var old = Note(title: "old page", kind: .page)
            try old.insert(Block(placement: .page(index: 0, origin: Point(x: 10, y: 10)),
                                 content: .textBox(text: "kept", width: 200, fontSize: 17)))
            try store.save(old)
            let oldFolder = store.folder(for: old.id)
            let oldBytes = try Data(contentsOf: oldFolder.appending(path: "note.json"))
            let oldMeta = try Data(contentsOf: oldFolder.appending(path: "meta.json"))

            var note = Note.textDocument(title: "self test document")
            let first = note.documentItems[0].id
            let items = [
                DocumentItem(id: first, content: .textBlock(TextBlockContent(.heading1, text: "제목"))),
                DocumentItem(content: .textBlock(TextBlockContent(.paragraph, runs: [TextRun("plain "), TextRun("bold", marks: [.bold]),
                                                                                    TextRun(" under", marks: [.underline, .italic])]))),
                DocumentItem(content: .textBlock(TextBlockContent(.bullet, text: "nested", indent: 2))),
                DocumentItem(content: .textBlock(TextBlockContent(.checklist, text: "done", checked: true))),
                DocumentItem(content: .textBlock(TextBlockContent(.code, text: "x = 1"))),
            ]
            note.setDocument(items)
            try store.save(note)
            // Through the editor's attributed text and back.
            let mapped = DocumentText.items(of: DocumentText.attributedText(items), typing: nil)
            let mappedOK = mapped == items

            var saved: [NoteMetadata] = []
            let model = TextDocumentModel(note: note, store: store) { saved.append($0) }
            var edited = mapped
            edited.append(DocumentItem(content: .textBlock(TextBlockContent(.quote, text: "added"))))
            model.update(edited)
            model.saveNow()
            await model.waitForWrites()
            let loaded = try store.load(note.id)
            let reloaded = loaded.documentItems == edited
            let thumbnail = FileManager.default.fileExists(atPath: store.thumbnailURL(for: note.id).path(percentEncoded: false))
            let oldSame = try Data(contentsOf: oldFolder.appending(path: "note.json")) == oldBytes
                && Data(contentsOf: oldFolder.appending(path: "meta.json")) == oldMeta
                && store.load(old.id) == old && old.formatVersion == 2
            let ok = mappedOK && reloaded && loaded.formatVersion == 9 && saved.last?.formatVersion == 9 && thumbnail && oldSame
            print("[OpenInk] selftest text document \(ok ? "PASS" : "FAIL"): editor mapping \(mappedOK), reloaded \(reloaded) "
                  + "(\(loaded.documentItems.count) blocks), format \(loaded.formatVersion), thumbnail \(thumbnail), old note unchanged \(oldSame)")
        } catch {
            print("[OpenInk] selftest text document FAIL: \(error)")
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
        // 8 bits per channel: on a wide-color screen the default is 16-bit, which the byte reads below don't expect.
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: region.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: region.size))
            VectorInk.draw(drawing, in: region, scale: 1, context: context.cgContext, dark: false)
        }
        guard let cg = image.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
            print("[OpenInk] selftest vector ink FAIL: no image")
            return
        }
        // The highlighter as PencilKit shows it on screen, for comparison.
        let screen = UIGraphicsImageRenderer(size: region.size, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: region.size))
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                PKDrawing(strokes: [cross]).image(from: region, scale: 1).draw(at: .zero)
            }
        }
        guard let screenCG = screen.cgImage, let screenData = screenCG.dataProvider?.data,
              let screenBytes = CFDataGetBytePtr(screenData) else { return }
        // Blue is the first byte in little-endian (BGRA) images, the third in RGBA ones.
        func blueOffset(_ image: CGImage) -> Int { image.byteOrderInfo == .order32Little ? 0 : 2 }
        func blue(_ x: Int, _ y: Int) -> Int { Int(bytes[y * cg.bytesPerRow + x * (cg.bitsPerPixel / 8) + blueOffset(cg)]) }
        func screenBlue(_ x: Int, _ y: Int) -> Int {
            Int(screenBytes[y * screenCG.bytesPerRow + x * (screenCG.bitsPerPixel / 8) + blueOffset(screenCG)])
        }
        let overlap = blue(100, 100), single = blue(60, 60), kept = blue(50, 300), cut = blue(150, 300)
        let onScreen = (overlap: screenBlue(100, 100), single: screenBlue(60, 60))
        // Highlighter as on screen (where it crosses itself too); erased part of the pen line stays cut.
        let ok = abs(overlap - onScreen.overlap) <= 8 && abs(single - onScreen.single) <= 8 && single < 200 && kept < 60 && cut > 240
        print("[OpenInk] selftest vector ink \(ok ? "PASS" : "FAIL"): highlighter single \(single) (screen \(onScreen.single)), overlap \(overlap) (screen \(onScreen.overlap)), mask kept \(kept) cut \(cut)")
    }

    /// Snapped shapes: every corner of a rectangle (and a triangle) drawn
    /// as a PencilKit stroke comes out the same. PencilKit runs a spline
    /// through the control points that cuts off a corner made of one point
    /// but not the stroke's own ends, so one corner used to look sharper.
    private static func runShapeCorners() {
        var log: [String] = []
        var ok = true
        let rectangle = [Point(x: 50, y: 50), Point(x: 350, y: 50), Point(x: 350, y: 250), Point(x: 50, y: 250)]
        let triangle = [Point(x: 60, y: 260), Point(x: 200, y: 40), Point(x: 340, y: 260)]
        for type in [PKInk.InkType.pen, .monoline, .pencil, .marker] {
            let style = ShapeStyle(ink: PKInk(type, color: .black), sample: ShapeStyle.Sample(ink: type, width: 6))
            for corners in [rectangle, triangle] {
                let result = shapeCorners(style.stroke(.polygon(corners)), corners: corners, pixels: type == .pen || type == .monoline)
                ok = ok && result.ok
                if !result.ok || type == .pen { log.append("\(type.rawValue) \(corners.count)-gon \(result.detail)") }
            }
        }
        print("[OpenInk] selftest shape corners \(ok ? "PASS" : "FAIL"): \(log.joined(separator: "; "))")
    }

    /// How a polygon stroke treats its corners: where the stroke starts,
    /// how close PencilKit's spline comes to each corner, and (for a level
    /// rectangle with `pixels`) how much ink each corner's outer square gets
    /// and whether the seam where the stroke closes shows.
    static func shapeCorners(_ stroke: PKStroke, corners: [Point], pixels: Bool) -> (ok: Bool, detail: String) {
        let path = stroke.path
        let toDrawing = { (p: CGPoint) in p.applying(stroke.transform) }
        let first = toDrawing(path[0].location), last = toDrawing(path[path.count - 1].location)
        let isCorner = { (p: CGPoint) in corners.contains { hypot($0.x - p.x, $0.y - p.y) < 0.5 } }
        let midEdge = !isCorner(first) && hypot(first.x - last.x, first.y - last.y) < 0.01
        let curve = path.interpolatedPoints(by: .distance(0.2)).map { toDrawing($0.location) }
        let gaps = corners.map { c in curve.map { hypot($0.x - c.x, $0.y - c.y) }.min() ?? .infinity }
        var ok = midEdge && gaps.allSatisfy { $0 < 0.1 }
        var detail = "starts mid-edge \(midEdge), spline gap at corners \(gaps.map { String(format: "%.2f", $0) })"
        guard pixels, corners.count == 4, let box = Rect.bounding(corners) else { return (ok, detail) }

        // Render at 4 px per point; count ink in a w×w square outside each corner.
        let scale: CGFloat = 4, margin: CGFloat = 20
        let region = CGRect(x: box.minX - margin, y: box.minY - margin, width: box.width + margin * 2, height: box.height + margin * 2)
        // Opaque black, whatever the pen's color (a placed shape may be any color).
        var probe = stroke
        probe.ink = PKInk(stroke.ink.inkType, color: .black)
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = PKDrawing(strokes: [probe]).image(from: region, scale: scale)
        }
        let size = CGSize(width: region.width * scale, height: region.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let flat = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let cg = flat.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
            return (false, detail + ", no image")
        }
        func ink(_ x: Int, _ y: Int) -> Bool { bytes[y * cg.bytesPerRow + x * (cg.bitsPerPixel / 8) + 1] < 128 }
        func px(_ v: Double, _ origin: CGFloat) -> Int { Int(((CGFloat(v) - origin) * scale).rounded()) }
        let side = Int((stroke.path.map(\.size.width).max() ?? 6) * scale)
        // Pixel columns/rows outside each corner: left/top ones count down from the corner, right/bottom ones up.
        let fills = corners.map { c -> Int in
            let x0 = px(c.x, region.minX), y0 = px(c.y, region.minY)
            let left = c.x < box.minX + box.width / 2, top = c.y < box.minY + box.height / 2
            var count = 0
            for dx in 0..<side {
                for dy in 0..<side where ink(left ? x0 - 1 - dx : x0 + dx, top ? y0 - 1 - dy : y0 + dy) { count += 1 }
            }
            return count
        }
        // The seam: ink in a column through where the stroke closes against one a quarter along the same edge.
        func column(_ x: Double, edgeY: Double) -> Int {
            let cx = px(x, region.minX), cy = px(edgeY, region.minY)
            return (-side...side).filter { ink(cx, cy + $0) }.count
        }
        let seam = column(Double(first.x), edgeY: Double(first.y))
        let quarter = column(Double(first.x) + Double(abs(corners[1].x - corners[0].x)) / 4 * (corners[1].x > corners[0].x ? 1 : -1),
                             edgeY: Double(first.y))
        let spread = (fills.max() ?? 0) - (fills.min() ?? 0)
        ok = ok && fills.allSatisfy { $0 > 0 } && Double(spread) <= Double(fills.max() ?? 0) * 0.1 && quarter > 0 && abs(seam - quarter) <= 2
        detail += ", outer corner px \(fills), seam column \(seam) vs \(quarter)"
        return (ok, detail)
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
