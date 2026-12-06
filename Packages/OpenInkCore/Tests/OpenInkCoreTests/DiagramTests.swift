import Foundation
import Testing
@testable import OpenInkCore

@Suite struct DiagramTests {
    @Test func mindMapGrowsToTheRight() throws {
        var map = DiagramContent.mindMap()
        let root = try #require(map.nodes.first)
        #expect(map.nodes.count == 3 && map.edges.count == 2 && map.edges.allSatisfy { !$0.arrow })
        let first = try #require(map.children(of: root.id).first)
        let added = map.addChild(of: first, text: "세부")
        let grandchild = try #require(added)
        map.layOutTree()
        let r = try #require(map.node(root.id)), c = try #require(map.node(first)), g = try #require(map.node(grandchild))
        #expect(c.x > r.x + r.width && g.x > c.x + c.width)
        // The root sits in the middle of its children vertically.
        let kids = map.children(of: root.id).compactMap(map.node)
        let middle = (kids.map(\.center.y).min()! + kids.map(\.center.y).max()!) / 2
        #expect(abs(r.center.y - middle) < 30)
        // Normalized: the top-left node is at the padding.
        #expect(map.nodes.map(\.x).min() == DiagramContent.padding && map.nodes.map(\.y).min() == DiagramContent.padding)
    }

    @Test func flowchartEditing() throws {
        var chart = DiagramContent.flowchart()
        #expect(chart.edges.count == 2 && chart.edges.allSatisfy(\.arrow))
        let last = try #require(chart.nodes.last)
        let added = chart.addNext(after: last.id, text: "다음", shape: .diamond)
        let next = try #require(added)
        #expect(chart.node(next)!.y > last.y + last.height)
        // Inserted after the middle step: the end moves down instead of overlapping.
        let middle = chart.nodes[1]
        let end = chart.nodes[2]
        let between = chart.addNext(after: middle.id, text: "확인")
        let inserted = try #require(between.flatMap(chart.node))
        let movedEnd = try #require(chart.node(end.id))
        #expect(movedEnd.y >= inserted.y + inserted.height)
        // The flow runs through it: middle → inserted → end.
        #expect(chart.edges.contains { $0.from == middle.id && $0.to == inserted.id })
        #expect(chart.edges.contains { $0.from == inserted.id && $0.to == end.id })
        #expect(!chart.edges.contains { $0.from == middle.id && $0.to == end.id })
        chart.remove(inserted.id)
        chart.connect(middle.id, end.id, arrow: true)
        chart.connect(next, chart.nodes[0].id, arrow: true)
        chart.connect(next, chart.nodes[0].id, arrow: true)   // no duplicate
        #expect(chart.edges.count == 4)
        chart.remove(last.id)
        #expect(chart.node(last.id) == nil && !chart.edges.contains { $0.from == last.id || $0.to == last.id })
        let size = chart.size
        #expect(size.width > 100 && size.height > 100)
    }

    @Test func diagramsRoundTrip() throws {
        var note = Note(title: "diagram", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: .zero), content: .diagram(.mindMap())))
        #expect(note.formatVersion == 5)
        #expect(try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note)) == note)
    }

    @Test func stickyNotesRoundTripWithDefaults() throws {
        var note = Note(title: "sticky", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: .zero), content: .sticky(StickyContent(text: "할 일", color: StickyContent.colors[2]))))
        #expect(note.formatVersion == 5)
        #expect(try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note)) == note)
        let partial = try JSONDecoder().decode(StickyContent.self, from: Data(#"{"text":"hi"}"#.utf8))
        #expect(partial == StickyContent(text: "hi"))
    }
}
