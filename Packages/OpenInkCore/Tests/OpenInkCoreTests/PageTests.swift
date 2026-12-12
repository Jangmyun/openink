import Foundation
import Testing
@testable import OpenInkCore

@Suite struct PageTests {
    let layout = PageLayout()

    private func stroke(atY y: Double, x: Double = 100) -> InkStroke {
        InkStroke(tool: .pen, color: "#000000FF", width: 2, points: [
            InkPoint(location: Point(x: x, y: y), timeOffset: 0, size: Size(width: 2, height: 2)),
            InkPoint(location: Point(x: x + 10, y: y + 4), timeOffset: 0.01, size: Size(width: 2, height: 2)),
        ])
    }

    @Test func pageFramesStackWithGap() {
        let first = layout.frame(ofPage: 0)
        let second = layout.frame(ofPage: 1)
        #expect(first.minY == layout.margin)
        #expect(second.minY == first.maxY + layout.gap)
        #expect(layout.contentSize(pageCount: 2).height == second.maxY + layout.margin)
    }

    @Test func pageIndexClampsAndSplitsGapInHalf() {
        let first = layout.frame(ofPage: 0)
        #expect(layout.pageIndex(atY: -500, pageCount: 3) == 0)
        #expect(layout.pageIndex(atY: first.maxY + layout.gap / 2 - 1, pageCount: 3) == 0)
        #expect(layout.pageIndex(atY: first.maxY + layout.gap / 2 + 1, pageCount: 3) == 1)
        #expect(layout.pageIndex(atY: 1_000_000, pageCount: 3) == 2)
    }

    @Test func splitThenJoinRoundTrips() {
        let strokes = [stroke(atY: 100), stroke(atY: layout.frame(ofPage: 1).minY + 50), stroke(atY: 300)]
        let pages = layout.split(strokes, pageCount: 2)
        #expect(pages.map(\.count) == [2, 1])
        // Page-local: the second page's stroke starts 50pt below its top.
        #expect(pages[1][0].points[0].location.y == 50)
        #expect(Set(layout.join(pages)) == Set(strokes))
    }

    @Test func setPagesStoresInkPerPageAndKeepsIDs() throws {
        var note = Note(title: "p", kind: .page)
        try note.setPages([[stroke(atY: 10)], []], size: PageLayout.a4)
        let ids = note.pages.map(\.id)
        #expect(ids.count == 2)
        #expect(note.pageInk.map(\.count) == [1, 0])

        try note.setPages([[stroke(atY: 10), stroke(atY: 20)], [stroke(atY: 30)], []], size: PageLayout.a4)
        #expect(Array(note.pages.map(\.id).prefix(2)) == ids)
        #expect(note.pageInk.map(\.count) == [2, 1, 0])

        try note.setPages([[]], size: PageLayout.a4)
        #expect(note.pages.count == 1)
        #expect(note.pages.first?.id == ids[0])
    }
}

@Suite struct MarginPaperTests {
    @Test func marginLinePaperReadsAsPlainLinesWithoutTheField() throws {
        let paper = PaperStyle(color: .white, pattern: .lines, spacing: .medium, marginLine: true)
        #expect(paper.hasMarginLine)
        let data = try JSONEncoder().encode(paper)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["pattern"] as? String == "lines")
        #expect(json["marginLine"] as? Bool == true)
        #expect(try JSONDecoder().decode(PaperStyle.self, from: data) == paper)
        // Papers saved before have no field and no margin line.
        let old = try JSONDecoder().decode(PaperStyle.self, from: Data(#"{"color":"white","pattern":"lines","spacing":"medium"}"#.utf8))
        #expect(!old.hasMarginLine)
        let oldJSON = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        #expect(!oldJSON.contains("marginLine"))
        // Only ruled paper has it.
        var dots = paper
        dots.pattern = .dots
        #expect(!dots.hasMarginLine)
        #expect(PaperStyle.marginX(pageWidth: 595) == 119)
    }
}
