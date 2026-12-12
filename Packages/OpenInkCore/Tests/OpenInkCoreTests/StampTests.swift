import Foundation
import Testing
@testable import OpenInkCore

@Suite struct StampTests {
    @Test func stampsRoundTripAndNeedFormatSix() throws {
        var note = Note(title: "stamps", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: Point(x: 10, y: 20)), content: .sticky(StickyContent(text: "a"))))
        #expect(note.formatVersion == 5)
        try note.insert(Block(placement: .canvas(origin: Point(x: 100, y: 100)), content: .stamp(StampContent(symbol: "🔥", size: 60))))
        #expect(note.formatVersion == 6)
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded == note)
    }

    @Test func olderStampsGetADefaultSize() throws {
        let json = Data(#"{"symbol":"⭐️"}"#.utf8)
        let stamp = try JSONDecoder().decode(StampContent.self, from: json)
        #expect(stamp.size == 40)
    }

    @Test func scalingIsClampedAndCenteringWorks() {
        let stamp = StampContent(symbol: "✅", size: 40)
        #expect(stamp.scaled(by: 2).size == 80)
        #expect(stamp.scaled(by: 0.1).size == 16)
        #expect(stamp.scaled(by: 100).size == 240)
        #expect(stamp.origin(centeredOn: Point(x: 100, y: 50)) == Point(x: 80, y: 30))
    }

}
