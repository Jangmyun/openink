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
}
