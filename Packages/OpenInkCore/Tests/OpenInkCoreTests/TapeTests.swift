import Foundation
import Testing
@testable import OpenInkCore

@Suite struct TapeTests {
    @Test func tapesSitAtTheirCornerAndHitAlongTheBand() {
        let made = TapeContent.from(canvasPoints: [Point(x: 100, y: 200), Point(x: 300, y: 210)], width: 20, color: TapeContent.colors[1])
        #expect(made.origin == Point(x: 90, y: 190))
        #expect(made.tape.points.first == Point(x: 10, y: 10))
        #expect(made.tape.size == Size(width: 220, height: 30))
        #expect(made.tape.contains(Point(x: 110, y: 15)))
        #expect(made.tape.contains(Point(x: 210, y: 28)))        // within half width + slop
        #expect(!made.tape.contains(Point(x: 110, y: 60)))
        let bigger = made.tape.scaled(by: 2)
        #expect(bigger.width == 40 && bigger.points.last == Point(x: 420, y: 40))
    }

    @Test func tapesRoundTripRevealed() throws {
        var note = Note(title: "tape", kind: .infinite)
        let tape = TapeContent(points: [Point(x: 0, y: 0), Point(x: 50, y: 0)], revealed: true)
        try note.insert(Block(placement: .canvas(origin: .zero), content: .tape(tape)))
        #expect(note.formatVersion == 5)
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded == note)
    }

    @Test func denseTouchSamplesAreThinnedKeepingTheEnds() {
        let samples = (0...200).map { Point(x: Double($0) * 0.5, y: 0) }   // a sample every half point
        let made = TapeContent.from(canvasPoints: samples, width: 24, color: TapeContent.colors[0])
        #expect(made.tape.points.count < 40)
        #expect(made.tape.points.first == Point(x: 12, y: 12))
        #expect(made.tape.points.last == Point(x: 112, y: 12))
    }
}
