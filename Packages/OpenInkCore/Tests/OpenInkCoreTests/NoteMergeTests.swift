import Foundation
import Testing
@testable import OpenInkCore

@Suite struct NoteMergeTests {
    private func stroke(_ x: Double, _ y: Double) -> InkStroke {
        InkStroke(tool: .pen, color: "#000000FF", width: 2, points: [
            InkPoint(location: Point(x: x, y: y)), InkPoint(location: Point(x: x + 10, y: y + 10)),
        ], createdAt: Date(timeIntervalSince1970: x * 1000 + y))
    }

    private func base() throws -> Note {
        var note = Note(title: "Base", kind: .infinite, createdAt: Date(timeIntervalSince1970: 0))
        try note.setCanvasInk([stroke(10, 10), stroke(3000, 10)])
        try note.insert(Block(placement: .canvas(origin: Point(x: 0, y: 500)), content: .textBox(text: "hello", width: 300, fontSize: 20)))
        return note
    }

    private func textBox(_ note: Note) -> [String] {
        note.blocks.values.compactMap { if case .textBox(let text, _, _, _) = $0.content { text } else { nil } }.sorted()
    }

    @Test func editsInDifferentTilesBothSurvive() throws {
        let b = try base()
        var l = b, r = b
        try l.setCanvasInk(l.canvasInk() + [stroke(20, 20)])
        l.updatedAt = Date(timeIntervalSince1970: 10)
        try r.setCanvasInk(r.canvasInk() + [stroke(3010, 20)])
        r.updatedAt = Date(timeIntervalSince1970: 20)
        let result = NoteMerge.merge(base: b, local: l, remote: r)
        #expect(result.conflicts == 0)
        #expect(Set(result.note.canvasInk()) == Set([stroke(10, 10), stroke(3000, 10), stroke(20, 20), stroke(3010, 20)]))
    }

    @Test func sameTileKeepsBothSidesStrokesAndErasures() throws {
        let b = try base()
        var l = b, r = b
        try l.setCanvasInk([stroke(3000, 10), stroke(30, 30)])             // erased (10,10), drew (30,30)
        try r.setCanvasInk(r.canvasInk() + [stroke(40, 40)])               // drew (40,40)
        let merged = NoteMerge.merge(base: b, local: l, remote: r).note.canvasInk()
        #expect(Set(merged) == Set([stroke(3000, 10), stroke(30, 30), stroke(40, 40)]))
    }

    @Test func textEditedOnBothSidesKeepsACopy() throws {
        let b = try base()
        let id = try #require(b.blocks.values.first { if case .textBox = $0.content { true } else { false } }?.id)
        var l = b, r = b
        try l.update(id) { $0.content = .textBox(text: "hello from iPad", width: 300, fontSize: 20) }
        l.updatedAt = Date(timeIntervalSince1970: 30)
        try r.update(id) { $0.content = .textBox(text: "hello from Mac", width: 300, fontSize: 20) }
        r.updatedAt = Date(timeIntervalSince1970: 20)
        let result = NoteMerge.merge(base: b, local: l, remote: r)
        #expect(result.conflicts == 1)
        #expect(textBox(result.note) == ["hello from Mac", "hello from iPad"])
        #expect(result.note[id].map { if case .textBox(let t, _, _, _) = $0.content { t } else { "" } } == "hello from iPad")
        // The tree stays consistent.
        for block in result.note.blocks.values where block.id != result.note.rootID {
            #expect(result.note[block.parent!]?.children.contains(block.id) == true)
        }
    }

    @Test func deletedOnOneSideChangedOnOtherIsKept() throws {
        let b = try base()
        let id = try #require(b.blocks.values.first { if case .textBox = $0.content { true } else { false } }?.id)
        var l = b, r = b
        try l.remove(id)
        try r.update(id) { $0.content = .textBox(text: "edited", width: 300, fontSize: 20) }
        #expect(textBox(NoteMerge.merge(base: b, local: l, remote: r).note) == ["edited"])
        // Deleted on one side, untouched on the other: deleted.
        #expect(textBox(NoteMerge.merge(base: b, local: l, remote: b).note).isEmpty)
    }

    @Test func noteFieldsTakeTheChangedSide() throws {
        let b = try base()
        var l = b, r = b
        l.title = "Renamed here"
        l.updatedAt = Date(timeIntervalSince1970: 5)
        r.tags = ["math"]
        r.updatedAt = Date(timeIntervalSince1970: 50)
        let note = NoteMerge.merge(base: b, local: l, remote: r).note
        #expect(note.title == "Renamed here")
        #expect(note.tags == ["math"])
        #expect(note.updatedAt == Date(timeIntervalSince1970: 50))
    }

    @Test func withoutBaseNothingIsLost() throws {
        let b = try base()
        var l = b, r = b
        try l.setCanvasInk(l.canvasInk() + [stroke(50, 50)])
        try r.setCanvasInk(r.canvasInk() + [stroke(60, 60)])
        let merged = NoteMerge.merge(base: nil, local: l, remote: r).note.canvasInk()
        #expect(Set(merged).isSuperset(of: [stroke(50, 50), stroke(60, 60), stroke(10, 10)]))
    }

    @Test func mergeIsStableWhenRepeated() throws {
        let b = try base()
        var l = b, r = b
        try l.setCanvasInk(l.canvasInk() + [stroke(20, 20)])
        try r.setCanvasInk(r.canvasInk() + [stroke(25, 25)])
        let once = NoteMerge.merge(base: b, local: l, remote: r).note
        let twice = NoteMerge.merge(base: once, local: once, remote: once).note
        #expect(twice == once)
    }
}
