#if DEBUG
import OpenInkCore
import PencilKit
import UIKit

/// `-sampleLibrary -debugUI textDocument` (0033 spike): makes a text document,
/// types styled content through its text view as the keyboard would (typed
/// shortcuts included), bolds a word and undoes/redoes it, saves, reloads the
/// note from disk and compares the blocks, checks format 9, and that an app
/// reading only up to format 7 refuses the note. Logs
/// `[OpenInk] text document PASS/FAIL …`. Only with the throwaway sample library.
@MainActor
enum DebugTextDocument {
    static func run(model: TextDocumentModel, coordinator: DocumentTextView.Coordinator, library: Library) async {
        guard DebugLaunch.sampleLibrary, let textView = coordinator.textView else {
            print("[OpenInk] text document FAIL: needs -sampleLibrary and a text view")
            return
        }
        textView.becomeFirstResponder()
        func pause() async { try? await Task.sleep(for: .milliseconds(250)) }
        for piece in ["# 회의록", "\n", "오늘 안건", "\n", "- 첫째", "\n", "둘째", "\n", "\n", "1. 하나", "\n", "\n",
                      "[] 할 일", "\n", "\n", "> 인용", "\n", "\n", "```", "let x = 1"] {
            coordinator.type(piece)
            await pause()
        }
        // Tick the checklist item.
        let string = textView.text as NSString
        textView.selectedRange = NSRange(location: string.range(of: "할 일").location, length: 0)
        coordinator.toggleChecked()
        await pause()
        // Bold a word, then undo and redo it.
        textView.selectedRange = string.range(of: "안건")
        coordinator.toggle(.bold)
        await pause()
        func boldRuns() -> Int {
            model.note.documentItems.reduce(0) { count, item in
                guard case .textBlock(let block) = item.content else { return count }
                return count + block.runs.filter { $0.marks.contains(.bold) }.count
            }
        }
        let bolded = boldRuns()
        textView.undoManager?.undo()
        await pause()
        let undone = boldRuns()
        textView.undoManager?.redo()
        await pause()
        let redone = boldRuns()

        // A sketch strip after the second paragraph, drawn on through its canvas.
        textView.selectedRange = NSRange(location: (textView.text as NSString).range(of: "오늘 안건").location, length: 0)
        coordinator.insertSketch(height: 200)
        await pause()
        textView.layoutIfNeeded()
        await pause()
        var strip: SketchAttachment?
        textView.textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textView.textStorage.length)) { value, _, _ in
            if let value = value as? SketchAttachment { strip = value }
        }
        // The canvas appears once TextKit lays the strip out on screen.
        for _ in 0..<10 where strip?.canvas == nil {
            textView.scrollRangeToVisible(NSRange(location: 0, length: 1))
            textView.setNeedsLayout()
            coordinator.layoutSketches()
            textView.layoutIfNeeded()
            await pause()
        }
        let canvasLoaded = strip?.canvas != nil
        print("[OpenInk] text document sketch: strip \(strip != nil), canvas \(canvasLoaded), items \(model.note.documentItems.map { item -> String in if case .sketch = item.content { "sketch" } else { "text" } })")
        let points = (0..<20).map { i in
            PKStrokePoint(location: CGPoint(x: 40 + Double(i) * 10, y: 60 + Double(i % 5) * 8), timeOffset: Double(i) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        if let canvas = strip?.canvas {
            canvas.drawing = PKDrawing(strokes: [stroke])
            if strip?.sketch.ink.strokes.isEmpty == true { canvas.delegate?.canvasViewDrawingDidChange?(canvas) }
        }
        await pause()
        let sketchItem = model.note.documentItems.count > 2 ? model.note.documentItems[2] : nil
        var sketchOK = false
        if case .sketch(let sketch)? = sketchItem?.content { sketchOK = sketch.height == 200 && sketch.ink.strokes.count == 1 }

        // Edits across the strip keep it: bold and a style over a range spanning it, an indent on it.
        func sketches() -> [SketchContent] { model.note.documentSketches }
        func stripLocation() -> Int? {
            var found: Int?
            textView.textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textView.textStorage.length)) { value, range, _ in
                if value is SketchAttachment, found == nil { found = range.location }
            }
            return found
        }
        var spanLog: [String] = []
        func note(_ step: String) { spanLog.append("\(step) \(sketches().count)/\(sketches().first?.ink.strokes.count ?? -1)") }
        let text2 = textView.text as NSString
        let spanStart = text2.range(of: "오늘").location, spanEnd = NSMaxRange(text2.range(of: "첫째"))
        textView.selectedRange = NSRange(location: spanStart, length: spanEnd - spanStart)
        coordinator.toggle(.bold); await pause(); note("bold")
        textView.selectedRange = NSRange(location: spanStart, length: spanEnd - spanStart)
        coordinator.setStyle(.quote); await pause(); note("style")
        if let at = stripLocation() { textView.selectedRange = NSRange(location: at, length: 0) }
        coordinator.indent(by: 1); await pause(); note("indent")
        for _ in 0..<3 { textView.undoManager?.undo(); await pause() }
        note("undone")
        let spanOK = spanLog.allSatisfy { $0.hasSuffix(" 1/1") }
        // Deleting the strip's placeholder removes it, and undo brings it back.
        var deleteOK = false
        if let at = stripLocation() {
            textView.selectedRange = NSRange(location: at, length: 1)
            textView.deleteBackward(); await pause()
            let gone = sketches().isEmpty
            textView.undoManager?.undo(); await pause()
            deleteOK = gone && sketches().count == 1 && sketches().first?.ink.strokes.count == 1
            spanLog.append("delete gone \(gone) back \(sketches().count)")
        }
        // Inserting a strip is one undo step.
        coordinator.insertSketch(); await pause()
        let added = sketches().count
        textView.undoManager?.undo(); await pause()
        let insertUndoOK = added == 2 && sketches().count == 1
        // Pencil strokes on a canvas register with the text view's undo manager.
        let inkUndoShared = strip?.canvas?.undoManager === textView.undoManager
        // Exports don't cut off ink past the reference width.
        var wide = PKDrawing()
        wide.strokes = [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points.map {
            PKStrokePoint(location: CGPoint(x: $0.location.x + 1000, y: $0.location.y), timeOffset: $0.timeOffset, size: $0.size,
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: .now))]
        let wideWidth = SketchAttachment(blockID: BlockID(), sketch: SketchContent(ink: InkContent(wide))).exportWidth
        let stripsOK = spanOK && deleteOK && insertUndoOK && wideWidth > 1200
        print("[OpenInk] text document strips \(stripsOK ? "PASS" : "FAIL"): \(spanLog.joined(separator: ", ")), insert undo \(insertUndoOK), "
              + "ink undo shared \(inkUndoShared), wide export width \(Int(wideWidth))")

        let expected: [(TextStyle, String)] = [(.heading1, "회의록"), (.paragraph, "오늘 안건"), (.bullet, "첫째"), (.bullet, "둘째"),
                                               (.numbered, "하나"), (.checklist, "할 일"), (.quote, "인용"), (.code, "let x = 1")]
        let blocks = model.note.documentItems.compactMap { item -> TextBlockContent? in
            if case .textBlock(let block) = item.content { block } else { nil }
        }
        let got = blocks.map { ($0.style, $0.text) }
        let stylesOK = got.count == expected.count && zip(got, expected).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        let checked = blocks.first { $0.style == .checklist }?.checked == true

        model.saveNow()
        await model.waitForWrites()
        let store = library.store
        let id = model.note.id
        let loaded = try? store.load(id)
        // Ink points are stored as Float32 (0019): compare with the note as it encodes.
        let encoded = (try? JSONEncoder().encode(model.note)).flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
        let reloaded = loaded?.documentItems == encoded?.documentItems
        let format = loaded?.formatVersion ?? -1
        let meta = library.notes.first { $0.id == id }
        let searchable = meta?.recognizedText?.contains("안건") == true
        var older = store
        older.newestReadableFormat = 7
        var refused = false
        do { _ = try older.load(id) } catch NoteError.newerFormat(let version) { refused = version == 9 } catch {}

        let ok = stylesOK && stripsOK && sketchOK && canvasLoaded && checked && bolded == 1 && undone == 0 && redone == 1 && reloaded && format == 9
            && meta?.formatVersion == 9 && searchable && refused
        print("[OpenInk] text document \(ok ? "PASS" : "FAIL"): styles \(got.map { "\($0.0.rawValue):\($0.1)" }), checked \(checked), "
              + "bold \(bolded)/undo \(undone)/redo \(redone), reloaded \(reloaded), format \(format) meta \(meta?.formatVersion ?? -1), "
              + "searchable \(searchable), refused by format-7 reader \(refused), sketch \(sketchOK) canvas \(canvasLoaded)")
        // Thumbnail and exports.
        let thumbURL = store.thumbnailURL(for: id)
        let thumb = (try? Data(contentsOf: thumbURL)).flatMap(UIImage.init(data:))
        let pdf = DocumentRender.pdf(model.note)
        let pdfDocument = CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!)
        var long = model.note
        long.setDocument(model.note.documentItems + (1...150).map { i in
            DocumentItem(content: .textBlock(TextBlockContent(i % 10 == 0 ? .heading2 : .paragraph,
                                                              text: "문단 \(i): " + String(repeating: "긴 문장을 채우는 글자 ", count: 6))))
        })
        let longPDF = DocumentRender.pdf(long)
        let markdown = DocumentRender.markdown(model.note), plain = DocumentRender.plainText(model.note)
        let exportOK = thumb != nil && pdf.pages >= 1 && pdfDocument?.numberOfPages == pdf.pages && pdf.data.starts(with: Data("%PDF".utf8))
            && longPDF.pages >= 4 && CGPDFDocument(CGDataProvider(data: longPDF.data as CFData)!)?.numberOfPages == longPDF.pages
            && markdown.contains("- [x] 할 일") && markdown.contains("](data:image/png;base64,") && plain.contains("☑ 할 일") && plain.contains(String(localized: "[스케치]"))
        print("[OpenInk] text document export \(exportOK ? "PASS" : "FAIL"): thumbnail \(thumb.map { "\($0.size.width)x\($0.size.height)" } ?? "none"), "
              + "pdf \(pdf.pages) page(s) \(pdf.data.count) B, long pdf \(longPDF.pages) pages \(longPDF.data.count) B, "
              + "markdown \(markdown.utf8.count) B, text \(plain.utf8.count) B")
        print("[OpenInk] text document markdown: \(model.note.documentMarkdown.replacingOccurrences(of: "\n", with: "⏎"))")

        // Cut is refused while a strip is selected; a word still being composed is saved.
        var cutRefused = false
        textView.textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textView.textStorage.length)) { value, range, _ in
            if value is SketchAttachment { textView.selectedRange = NSRange(location: max(0, range.location - 2), length: 4) }
        }
        if let documentView = textView as? DocumentUITextView {
            cutRefused = documentView.selectionHoldsSketch
                && !documentView.canPerformAction(#selector(UIResponderStandardEditActions.cut(_:)), withSender: nil)
            documentView.cut(nil)
        }
        await pause()
        let stripKept = model.note.documentSketches.count == 1
        textView.selectedRange = NSRange(location: textView.textStorage.length, length: 0)
        textView.setMarkedText("마감", selectedRange: NSRange(location: 2, length: 0))
        await pause()
        let lagging = !model.note.documentPlainText.contains("마감")
        model.saveEverything()
        await model.waitForWrites()
        let savedText = (try? store.load(id))?.documentPlainText ?? ""
        let imeOK = savedText.contains("let x = 1마감")
        let lastOK = cutRefused && stripKept && imeOK
        print("[OpenInk] text document cut/ime \(lastOK ? "PASS" : "FAIL"): cut refused \(cutRefused), strip kept \(stripKept), "
              + "model lagged while composing \(lagging), composed word saved \(imeOK)")
    }
}
#endif
