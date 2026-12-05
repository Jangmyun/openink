import Foundation
import Testing
@testable import OpenInkCore

@Suite struct FramesTests {
    @Test func framesRoundTripAndKeepIDs() throws {
        var note = Note(title: "Board", kind: .infinite)
        let a = CanvasFrame(title: "A", rect: Rect(x: 100, y: 200, width: 800, height: 600))
        let b = CanvasFrame(title: "B", rect: Rect(x: -500, y: 0, width: 300, height: 300))
        try note.setCanvasFrames([a, b])
        #expect(note.canvasFrames == [a, b])

        var moved = a
        moved.rect.origin = Point(x: 150, y: 250)
        moved.title = "A2"
        try note.setCanvasFrames([moved])
        #expect(note.canvasFrames == [moved])
        #expect(note[b.id] == nil)

        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded.canvasFrames == [moved])
    }

    @Test func framesDontDisturbInkTiles() throws {
        var note = Note(title: "Board", kind: .infinite)
        let stroke = InkStroke(tool: .pen, color: "#000000FF", width: 2, points: [InkPoint(location: Point(x: 10, y: 10))])
        try note.setCanvasInk([stroke])
        try note.setCanvasFrames([CanvasFrame(title: "A", rect: Rect(x: 0, y: 0, width: 100, height: 100))])
        #expect(note.canvasInk().count == 1)
        #expect(try note.setCanvasInk([stroke]).isEmpty)
        #expect(note.canvasFrames.count == 1)
    }

    @Test func containsUsesHalfOpenEdges() {
        let frame = CanvasFrame(title: "A", rect: Rect(x: 0, y: 0, width: 10, height: 10))
        #expect(frame.contains(Point(x: 0, y: 0)))
        #expect(!frame.contains(Point(x: 10, y: 5)))
    }

    @Test func nextTitleSkipsUsedNumbers() {
        #expect(CanvasFrame.nextTitle(base: "Frame", existing: []) == "Frame 1")
        let two = CanvasFrame(title: "Frame 2", rect: Rect(x: 0, y: 0, width: 1, height: 1))
        #expect(CanvasFrame.nextTitle(base: "Frame", existing: [two]) == "Frame 3")
        let one = CanvasFrame(title: "Frame 1", rect: Rect(x: 0, y: 0, width: 1, height: 1))
        #expect(CanvasFrame.nextTitle(base: "Frame", existing: [one]) == "Frame 2")
    }
}
