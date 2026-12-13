import Foundation
import Testing
@testable import OpenInkCore

@Suite struct TextDocumentTests {
    private func sample() -> Note {
        var note = Note.textDocument(title: "minutes")
        let first = note.documentItems[0].id
        note.setDocument([
            DocumentItem(id: first, content: .textBlock(TextBlockContent(.heading1, text: "Meeting"))),
            DocumentItem(content: .textBlock(TextBlockContent(.paragraph, runs: [
                TextRun("Plain "), TextRun("bold", marks: [.bold]), TextRun(" and "),
                TextRun("site", link: "https://example.com"),
            ]))),
            DocumentItem(content: .textBlock(TextBlockContent(.bullet, text: "one"))),
            DocumentItem(content: .textBlock(TextBlockContent(.bullet, text: "nested", indent: 1))),
            DocumentItem(content: .textBlock(TextBlockContent(.numbered, text: "first"))),
            DocumentItem(content: .textBlock(TextBlockContent(.numbered, text: "second"))),
            DocumentItem(content: .textBlock(TextBlockContent(.checklist, text: "done", checked: true))),
            DocumentItem(content: .textBlock(TextBlockContent(.quote, text: "said"))),
            DocumentItem(content: .textBlock(TextBlockContent(.code, text: "let x = 1"))),
        ])
        return note
    }

    @Test func roundTripsThroughJSONAndKeepsOrder() throws {
        let note = sample()
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded == note)
        #expect(decoded.documentItems.count == 9)
        guard case .textBlock(let p) = decoded.documentItems[1].content else { Issue.record("not text"); return }
        #expect(p.runs.count == 4)
        #expect(p.runs[1].marks == [.bold])
        #expect(p.runs[3].link == "https://example.com")
        #expect(decoded.documentItems.allSatisfy { decoded[$0.id]?.placement == .flow })
    }

    @Test func compactEncodingAndTolerantDecoding() throws {
        let plain = TextBlockContent(.paragraph, text: "hi")
        let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!json.contains("indent") && !json.contains("checked") && !json.contains("marks"))
        // A style and a mark from a newer version don't fail the note.
        let newer = Data(#"{"style":"callout","runs":[{"text":"x","marks":["bold","sparkle"]}]}"#.utf8)
        let decoded = try JSONDecoder().decode(TextBlockContent.self, from: newer)
        #expect(decoded.style == .paragraph)
        #expect(decoded.runs == [TextRun("x", marks: [.bold])])
    }

    @Test func runsAreNormalizedAndIndentClamped() {
        let block = TextBlockContent(.bullet, runs: [TextRun("a"), TextRun(""), TextRun("b"), TextRun("c", marks: [.italic])], indent: 9)
        #expect(block.runs == [TextRun("ab"), TextRun("c", marks: [.italic])])
        #expect(block.indent == TextBlockContent.maxIndent)
        #expect(block.text == "abc")
    }

    @Test func typedShortcuts() {
        #expect(TextBlockContent.shortcut(in: "# Title")! == (.heading1, false, "Title"))
        #expect(TextBlockContent.shortcut(in: "## Sub")! == (.heading2, false, "Sub"))
        #expect(TextBlockContent.shortcut(in: "- item")! == (.bullet, false, "item"))
        #expect(TextBlockContent.shortcut(in: "1. item")! == (.numbered, false, "item"))
        #expect(TextBlockContent.shortcut(in: "[] todo")! == (.checklist, false, "todo"))
        #expect(TextBlockContent.shortcut(in: "[x] done")! == (.checklist, true, "done"))
        #expect(TextBlockContent.shortcut(in: "> q")! == (.quote, false, "q"))
        #expect(TextBlockContent.shortcut(in: "plain") == nil)
        #expect(TextBlockContent.shortcut(in: "#nospace") == nil)
    }

    @Test func documentsAreFormatNineAndOtherNotesAreUnchanged() {
        #expect(sample().formatVersion == 9)
        #expect(Note.textDocument(title: "empty").formatVersion == 9)
        var page = Note(title: "page", kind: .page)
        #expect(page.formatVersion == 2)
        try? page.insert(Block(placement: .page(index: 0, origin: Point(x: 0, y: 0)), content: .math(MathContent(latex: "x"))))
        #expect(page.formatVersion == 4)
        #expect(NoteMetadata.currentFormatVersion == 9)
    }

    @Test func tablesInDocumentsExportAndRoundTrip() throws {
        var note = sample()
        var table = TableContent.empty(rows: 3, columns: 2)
        table.rows = [["Name", "Score"], ["Kim", "9"], ["Lee|Park", "7"]]
        let item = DocumentItem(content: .table(table))
        note.setDocument(Array(note.documentItems.prefix(1)) + [item] + note.documentItems.dropFirst())
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded == note && decoded.documentItems[1].id == item.id)
        #expect(note.documentMarkdown.contains("# Meeting\n| Name | Score |\n| --- | --- |\n| Kim | 9 |\n| Lee\\|Park | 7 |\nPlain"))
        #expect(note.documentPlainText.contains("Meeting\nName\tScore\nKim\t9\nLee|Park\t7\nPlain"))
        var plain = table
        plain.hasHeader = false
        #expect(plain.markdown.hasPrefix("|  |  |\n| --- | --- |\n| Name | Score |"))
        note.setDocument(note.documentItems.filter { $0.id != item.id })
        #expect(note[item.id] == nil)
    }

    @Test func formatIsTheHighestOfAllFeatures() throws {
        var page = Note(title: "p", kind: .page)
        try page.insert(Block(placement: .page(index: 0, origin: Point(x: 0, y: 0)),
                              content: .image(file: "a.jpg", size: Size(width: 10, height: 10), edits: ImageEdits(opacity: 0.5))))
        try page.insert(Block(placement: .page(index: 0, origin: Point(x: 0, y: 0)), content: .stamp(StampContent(symbol: "⭐️"))))
        #expect(page.formatVersion == 7)
        var doc = Note.textDocument(title: "d")
        try doc.insert(Block(placement: .flow, content: .image(file: "a.jpg", size: Size(width: 10, height: 10), edits: ImageEdits(opacity: 0.5))))
        #expect(doc.formatVersion == 9)
        let id = BlockID()
        #expect(id.companion == id.companion && id.companion != id && id.companion.companion == id)
    }

    @Test func olderAppRefusesADocumentAndOldNotesStillOpen() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "textdoc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = try NoteStore(directory: dir)
        let doc = sample()
        try store.save(doc)
        #expect(try store.load(doc.id) == doc)

        // Playing an app that reads up to format 7 (picture editing, 0.3.x).
        store.newestReadableFormat = 7
        #expect(throws: NoteError.newerFormat(9)) { try store.load(doc.id) }
        var page = Note(title: "old page", kind: .page)
        try page.insert(Block(placement: .page(index: 0, origin: Point(x: 1, y: 2)), content: .textBox(text: "t", width: 100, fontSize: 17)))
        try store.save(page)
        #expect(try store.load(page.id) == page)
    }

    @Test func oldNoteJSONStillDecodes() throws {
        // A format-2 page note as 0.1/0.3 wrote it: no text blocks anywhere.
        let note = Note(title: "legacy", kind: .infinite)
        let data = try JSONEncoder().encode(note)
        let decoded = try JSONDecoder().decode(Note.self, from: data)
        #expect(decoded == note)
        #expect(decoded.formatVersion == 2)
    }

    @Test func setDocumentKeepsIdsRemovesAndReorders() throws {
        var note = sample()
        let items = note.documentItems
        var edited = Array(items.reversed().dropFirst())       // drop the code block, reverse
        edited[0].content = .textBlock(TextBlockContent(.quote, text: "changed"))
        let changed = note.setDocument(edited)
        #expect(changed)
        #expect(note.documentItems.map(\.id) == edited.map(\.id))
        #expect(note[items.last!.id] == nil)
        let again = note.setDocument(edited)
        #expect(!again)
        // A block the editor doesn't show stays, after the text.
        let image = Block(placement: .flow, content: .image(file: "a.jpg", size: Size(width: 10, height: 10)))
        try note.insert(image)
        note.setDocument(Array(edited.prefix(2)))
        #expect(note.root.children == edited.prefix(2).map(\.id) + [image.id])
    }

    @Test func plainTextAndMarkdown() {
        let note = sample()
        #expect(note.documentPlainText.hasPrefix("Meeting\nPlain bold and site\n• one"))
        let md = note.documentMarkdown
        #expect(md.contains("# Meeting\n"))
        #expect(md.contains("Plain **bold** and [site](https://example.com)"))
        #expect(md.contains("- one\n  - nested\n1. first\n2. second\n- [x] done\n> said\n```\nlet x = 1\n```\n"))
    }

    @Test func mergeInsertsAParagraphAfterItsNeighbour() {
        var base = Note.textDocument(title: "m")
        let a = base.documentItems[0].id
        let b = BlockID(), c = BlockID()
        base.setDocument([
            DocumentItem(id: a, content: .textBlock(TextBlockContent(text: "a"))),
            DocumentItem(id: b, content: .textBlock(TextBlockContent(text: "b"))),
            DocumentItem(id: c, content: .textBlock(TextBlockContent(text: "c"))),
        ])
        var local = base, remote = base
        let fromLocal = DocumentItem(content: .textBlock(TextBlockContent(text: "after c (local)")))
        let fromRemote = DocumentItem(content: .textBlock(TextBlockContent(text: "after a (remote)")))
        local.setDocument(base.documentItems + [fromLocal])
        var remoteItems = base.documentItems
        remoteItems.insert(fromRemote, at: 1)
        remote.setDocument(remoteItems)
        remote.updatedAt = local.updatedAt.addingTimeInterval(1)

        let merged = NoteMerge.merge(base: base, local: local, remote: remote).note
        #expect(merged.root.children == [a, fromRemote.id, b, c, fromLocal.id])
        #expect(NoteMerge.mergeChildren([a, b], [BlockID(), a, b]).count == 3)
        let first = BlockID()
        #expect(NoteMerge.mergeChildren([a, b], [first, a, b]) == [first, a, b])
    }

    @Test func sameParagraphChangedOnBothSidesKeepsACopyRightAfter() {
        var base = Note.textDocument(title: "m")
        let a = base.documentItems[0].id
        let b = BlockID()
        base.setDocument([DocumentItem(id: a, content: .textBlock(TextBlockContent(text: "a"))),
                          DocumentItem(id: b, content: .textBlock(TextBlockContent(text: "b")))])
        var local = base, remote = base
        local.setDocument([DocumentItem(id: a, content: .textBlock(TextBlockContent(text: "a local"))), base.documentItems[1]])
        remote.setDocument([DocumentItem(id: a, content: .textBlock(TextBlockContent(text: "a remote"))), base.documentItems[1]])
        remote.updatedAt = local.updatedAt.addingTimeInterval(1)
        let result = NoteMerge.merge(base: base, local: local, remote: remote)
        #expect(result.conflicts == 1)
        let texts = result.note.documentItems.compactMap { item -> String? in
            if case .textBlock(let t) = item.content { t.text } else { nil }
        }
        #expect(texts == ["a remote", "a local", "b"])
    }

    @Test func sketchStripsRoundTripAndClampHeight() throws {
        var note = sample()
        let stroke = InkStroke(tool: .pen, color: "#000000FF", width: 2,
                               points: [InkPoint(location: Point(x: 10, y: 20)), InkPoint(location: Point(x: 30, y: 40))])
        let sketch = DocumentItem(content: .sketch(SketchContent(height: 300, ink: InkContent(strokes: [stroke]))))
        note.setDocument(Array(note.documentItems.prefix(2)) + [sketch] + note.documentItems.dropFirst(2))
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded == note)
        #expect(decoded.documentItems[2].id == sketch.id)
        #expect(decoded.documentSketches.first?.ink.strokes.count == 1)
        #expect(decoded.formatVersion == 9)
        #expect(SketchContent(height: 5).height == SketchContent.heightRange.lowerBound)
        let defaults = try JSONDecoder().decode(SketchContent.self, from: Data("{}".utf8))
        #expect(defaults.height == SketchContent.defaultHeight && defaults.ink.strokes.isEmpty)
        let md = note.documentMarkdown(sketch: { "![sketch](data:image/png;base64,\(Int($0.height)))" })
        #expect(md.contains("Plain **bold** and [site](https://example.com)\n![sketch](data:image/png;base64,300)\n- one"))
        #expect(!note.documentMarkdown.contains("sketch"))
        #expect(note.documentPlainText(sketch: "[Sketch]").contains("site\n[Sketch]\n• one"))
        #expect(!note.documentPlainText.contains("[Sketch]"))
        // The editor dropping a sketch removes it.
        note.setDocument(note.documentItems.filter { $0.id != sketch.id })
        #expect(note[sketch.id] == nil)
    }
}
