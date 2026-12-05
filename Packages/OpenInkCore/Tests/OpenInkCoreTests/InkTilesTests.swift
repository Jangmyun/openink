import Foundation
import Testing
@testable import OpenInkCore

@Suite struct InkTilesTests {
    private func stroke(_ x: Double, _ y: Double, at time: Double) -> InkStroke {
        InkStroke(tool: .pen, color: "#000000FF", width: 2, points: [
            InkPoint(location: Point(x: x, y: y)), InkPoint(location: Point(x: x + 10, y: y + 10)),
        ], createdAt: Date(timeIntervalSince1970: time))
    }

    private func inkBlocks(_ note: Note) -> [Block] {
        note.children(of: note.rootID).filter { if case .ink = $0.content { true } else { false } }
    }

    @Test func strokesGoToTheTileOfTheirCenter() {
        #expect(InkTiles.key(of: stroke(10, 10, at: 0)) == InkTiles.Key(x: 0, y: 0))
        #expect(InkTiles.key(of: stroke(1020, 10, at: 0)) == InkTiles.Key(x: 1, y: 0))   // center 1025
        #expect(InkTiles.key(of: stroke(-30, -2000, at: 0)) == InkTiles.Key(x: -1, y: -2))
    }

    @Test func roundTripKeepsDrawingOrderAndCoordinates() throws {
        var note = Note(title: "Tiles", kind: .infinite)
        let strokes = [stroke(10, 10, at: 1), stroke(3000, 50, at: 2), stroke(20, 20, at: 3), stroke(-500, -500, at: 4)]
        try note.setCanvasInk(strokes)
        #expect(inkBlocks(note).count == 3)
        #expect(note.canvasInk() == strokes)
        // Tile blocks sit on their tile's corner and hold tile coordinates.
        let far = try #require(inkBlocks(note).first { $0.placement == .canvas(origin: Point(x: 2048, y: 0)) })
        guard case .ink(let content) = far.content else { Issue.record("not ink"); return }
        #expect(content.strokes.first?.points.first?.location == Point(x: 952, y: 50))
    }

    @Test func onlyChangedTilesAreTouched() throws {
        var note = Note(title: "Tiles", kind: .infinite)
        try note.setCanvasInk([stroke(10, 10, at: 1), stroke(3000, 50, at: 2)])
        let ids = Set(inkBlocks(note).map(\.id))
        let touched = try note.setCanvasInk([stroke(10, 10, at: 1), stroke(3000, 50, at: 2), stroke(30, 30, at: 3)])
        #expect(touched.count == 1)
        #expect(Set(inkBlocks(note).map(\.id)) == ids)   // ids kept
        let removed = try note.setCanvasInk([stroke(10, 10, at: 1), stroke(30, 30, at: 3)])
        #expect(removed.count == 1)
        #expect(inkBlocks(note).count == 1)
        #expect(try note.setCanvasInk(note.canvasInk()).isEmpty)
    }

    @Test func singleBlockFromBeforeTilesIsSplit() throws {
        var note = Note(title: "Old", kind: .infinite)
        let strokes = [stroke(10, 10, at: 1), stroke(5000, 5000, at: 2)]
        let old = Block(placement: .canvas(origin: .zero), content: .ink(InkContent(strokes: strokes)))
        try note.insert(old)
        #expect(note.canvasInk() == strokes)
        try note.setCanvasInk(note.canvasInk())
        #expect(inkBlocks(note).count == 2)
        #expect(note[old.id] != nil)        // became tile (0, 0)
        #expect(note.canvasInk() == strokes)
    }

    @Test func blockOffTileCornerIsReplaced() throws {
        var note = Note(title: "Foreign", kind: .infinite)
        let strokes = [stroke(10, 10, at: 1)]
        try note.insert(Block(placement: .canvas(origin: Point(x: 100, y: 0)), content: .ink(InkContent(strokes: strokes))))
        let absolute = note.canvasInk()
        #expect(absolute.first?.points.first?.location == Point(x: 110, y: 10))
        try note.setCanvasInk(absolute)
        #expect(note.canvasInk() == absolute)
        #expect(inkBlocks(note).allSatisfy { $0.placement == .canvas(origin: .zero) })
    }

    @Test func emptyInkRemovesAllTiles() throws {
        var note = Note(title: "Tiles", kind: .infinite)
        try note.setCanvasInk([stroke(10, 10, at: 1), stroke(3000, 50, at: 2)])
        try note.setCanvasInk([])
        #expect(inkBlocks(note).isEmpty)
    }
}
