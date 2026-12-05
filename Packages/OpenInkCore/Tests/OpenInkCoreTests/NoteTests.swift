import Foundation
import Testing
@testable import OpenInkCore

@Suite struct NoteTests {
    private func inkBlock(at x: Double, _ y: Double) -> Block {
        let stroke = InkStroke(tool: .pen, color: "#000000FF", width: 2, points: [
            InkPoint(location: Point(x: x, y: y)),
            InkPoint(location: Point(x: x + 10, y: y + 5)),
        ])
        return Block(placement: .canvas(origin: Point(x: x, y: y)), content: .ink(InkContent(strokes: [stroke])))
    }

    @Test func insertAddsChildUnderRoot() throws {
        var note = Note(title: "Test", kind: .infinite)
        let block = inkBlock(at: 0, 0)
        try note.insert(block)
        #expect(note.root.children == [block.id])
        #expect(note[block.id]?.parent == note.rootID)
    }

    @Test func insertUnderUnknownParentThrows() {
        var note = Note(title: "Test", kind: .infinite)
        let missing = BlockID()
        #expect(throws: NoteError.unknownBlock(missing)) {
            try note.insert(inkBlock(at: 0, 0), under: missing)
        }
        #expect(note.blocks.count == 1)
    }

    @Test func removeDeletesSubtree() throws {
        var note = Note(title: "Test", kind: .infinite)
        let frame = Block(placement: .canvas(origin: .zero), content: .frame(title: "A", size: Rect(x: 0, y: 0, width: 100, height: 100)))
        let child = inkBlock(at: 10, 10)
        try note.insert(frame)
        try note.insert(child, under: frame.id)

        try note.remove(frame.id)

        #expect(note.root.children.isEmpty)
        #expect(note[child.id] == nil)
        #expect(note.blocks.count == 1)
    }

    @Test func pdfPageMapRoundTrips() throws {
        var note = Note(title: "PDF", kind: .page)
        note.pdfPages = [0, nil, 2]
        note.bookmarks = [1]
        let data = try JSONEncoder().encode(note)
        #expect(try JSONDecoder().decode(Note.self, from: data).pdfPages == [0, nil, 2])
        #expect(try JSONDecoder().decode(Note.self, from: data).bookmarks == [1])
        #expect(note.duplicated(title: "copy").pdfPages == [0, nil, 2])
        let plain = try JSONEncoder().encode(Note(title: "plain", kind: .page))
        #expect(try JSONDecoder().decode(Note.self, from: plain).pdfPages == nil)
    }

    @Test func cannotRemoveRoot() {
        var note = Note(title: "Test", kind: .page)
        #expect(throws: NoteError.cannotRemoveRoot) { try note.remove(note.rootID) }
    }

    @Test func codableRoundTrip() throws {
        var note = Note(title: "Round trip", kind: .infinite)
        try note.insert(inkBlock(at: 5, 5))
        let data = try JSONEncoder().encode(note)
        let decoded = try JSONDecoder().decode(Note.self, from: data)
        #expect(decoded == note)
    }

    @Test func inkBoundsIncludeStrokeWidth() throws {
        let content = InkContent(strokes: [
            InkStroke(tool: .pen, color: "#000000FF", width: 2, points: [
                InkPoint(location: Point(x: 0, y: 0)),
                InkPoint(location: Point(x: 10, y: 20)),
            ]),
        ])
        let bounds = try #require(content.bounds)
        #expect(bounds == Rect(x: -1, y: -1, width: 12, height: 22))
    }

    /// The hand-written coding produces exactly what earlier versions wrote.
    @Test func blockContentKeepsItsJSONFormat() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let expected: [(BlockContent, String)] = [
            (.ink(InkContent(strokes: [], recognizedText: "a")), #"{"ink":{"_0":{"recognizedText":"a","strokes":[]}}}"#),
            (.text("t"), #"{"text":{"_0":"t"}}"#),
            (.frame(title: "F", size: Rect(x: 0, y: 0, width: 1, height: 2)), #"{"frame":{"size":{"height":2,"origin":{"x":0,"y":0},"width":1},"title":"F"}}"#),
            (.image(file: "i.jpg", size: Size(width: 3, height: 4)), #"{"image":{"file":"i.jpg","size":{"height":4,"width":3}}}"#),
            (.textBox(text: "x", width: 5, fontSize: 6, style: nil), #"{"textBox":{"fontSize":6,"text":"x","width":5}}"#),
            (.textBox(text: "x", width: 5, fontSize: 6, style: .code), #"{"textBox":{"fontSize":6,"style":"code","text":"x","width":5}}"#),
        ]
        for (content, json) in expected {
            #expect(String(decoding: try encoder.encode(content), as: UTF8.self) == json)
            #expect(try JSONDecoder().decode(BlockContent.self, from: Data(json.utf8)) == content)
        }
    }

    /// A block kind from a newer version survives being read, saved and read again.
    @Test func unknownBlockKindsArePreserved() throws {
        let future = #"{"mindMap":{"columns":[120,80],"rows":[["a","b"],["c",null]],"header":true}}"#
        let content = try JSONDecoder().decode(BlockContent.self, from: Data(future.utf8))
        guard case .unknown(let kind, _) = content else { Issue.record("not unknown: \(content)"); return }
        #expect(kind == "mindMap")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let again = try JSONDecoder().decode(BlockContent.self, from: encoder.encode(content))
        #expect(again == content)
        #expect(String(decoding: try encoder.encode(content), as: UTF8.self)
                == #"{"mindMap":{"columns":[120,80],"header":true,"rows":[["a","b"],["c",null]]}}"#)

        // A whole note with such a block opens and keeps it.
        var note = Note(title: "Future", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: .zero), content: content))
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded == note)
    }

    /// Per-page handwriting survives saving, copying and merging; older notes have none.
    @Test func recognizedPagesRoundTrip() throws {
        var note = Note(title: "Pages", kind: .page)
        note.recognizedPages = ["고유값", "", "eigenvector"]
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded.recognizedPages == ["고유값", "", "eigenvector"])
        #expect(note.duplicated(title: "Copy").recognizedPages == note.recognizedPages)
        var other = note
        other.recognizedPages = ["다른", "", ""]
        #expect(NoteMerge.merge(base: nil, local: note, remote: other).note.recognizedPages == nil)   // recomputed later
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(note)) as? [String: Any])
        json["recognizedPages"] = nil
        let old = try JSONDecoder().decode(Note.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.recognizedPages == nil)
    }
}
