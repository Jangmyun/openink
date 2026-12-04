import Foundation
import Testing
@testable import OpenInkCore

@Suite struct ShapeRecognizerTests {
    /// Deterministic wobble so tests are repeatable.
    private func wobble(_ i: Int, _ amount: Double) -> Double { sin(Double(i) * 1.7) * amount }

    private func handLine() -> [Point] {
        (0...60).map { i in Point(x: 100 + Double(i) * 5, y: 200 + Double(i) * 1.5 + wobble(i, 2)) }
    }

    private func handEllipse(rx: Double, ry: Double, overshoot: Double = 0.05) -> [Point] {
        let count = 120
        return (0...Int(Double(count) * (1 + overshoot))).map { i in
            let a = 2 * Double.pi * Double(i) / Double(count)
            return Point(x: 300 + (rx + wobble(i, 3)) * cos(a), y: 300 + (ry + wobble(i + 5, 3)) * sin(a))
        }
    }

    private func handPolygon(_ corners: [Point]) -> [Point] {
        var points: [Point] = []
        for (a, b) in zip(corners, corners.dropFirst() + [corners[0]]) {
            for s in 0..<30 {
                let t = Double(s) / 30
                points.append(Point(x: a.x + (b.x - a.x) * t + wobble(points.count, 1.5),
                                    y: a.y + (b.y - a.y) * t + wobble(points.count + 3, 1.5)))
            }
        }
        points.append(Point(x: corners[0].x + 3, y: corners[0].y + 2))
        return points
    }

    @Test func recognizesLine() {
        guard case .line(let a, let b)? = ShapeRecognizer.recognize(handLine()) else {
            Issue.record("not a line"); return
        }
        #expect(abs(a.x - 100) < 1 && abs(b.x - 400) < 1)
    }

    @Test func recognizesCircle() {
        guard case .ellipse(_, let rx, let ry)? = ShapeRecognizer.recognize(handEllipse(rx: 100, ry: 104)) else {
            Issue.record("not an ellipse"); return
        }
        #expect(rx == ry)
        #expect(abs(rx - 103) < 8)
    }

    @Test func recognizesEllipse() {
        guard case .ellipse(_, let rx, let ry)? = ShapeRecognizer.recognize(handEllipse(rx: 160, ry: 80)) else {
            Issue.record("not an ellipse"); return
        }
        #expect(rx > ry * 1.5)
    }

    @Test func recognizesLevelRectangleAsExactRectangle() {
        let corners = [Point(x: 100, y: 100), Point(x: 400, y: 104), Point(x: 398, y: 300), Point(x: 102, y: 296)]
        guard case .polygon(let result)? = ShapeRecognizer.recognize(handPolygon(corners)) else {
            Issue.record("not a polygon"); return
        }
        #expect(result.count == 4)
        #expect(result[0].y == result[1].y && result[1].x == result[2].x)
    }

    @Test func recognizesTriangle() {
        let corners = [Point(x: 200, y: 100), Point(x: 350, y: 350), Point(x: 50, y: 350)]
        guard case .polygon(let result)? = ShapeRecognizer.recognize(handPolygon(corners)) else {
            Issue.record("not a polygon"); return
        }
        #expect(result.count == 3)
    }

    @Test func leavesScribblesAlone() {
        // An open zigzag: not a line, not closed.
        let zigzag = (0...40).map { i in Point(x: Double(i) * 10, y: i % 2 == 0 ? 0 : 60) }
        #expect(ShapeRecognizer.recognize(zigzag) == nil)
        // A spiral is closed-ish but neither ellipse nor polygon.
        let spiral = (0...200).map { i -> Point in
            let a = Double(i) / 10, r = 20 + Double(i) * 0.8
            return Point(x: r * cos(a), y: r * sin(a))
        }
        #expect(ShapeRecognizer.recognize(spiral) == nil)
    }

    @Test func outlinesCloseOnThemselves() {
        let outline = ShapeRecognizer.outline(of: .ellipse(center: .zero, radiusX: 50, radiusY: 30))
        #expect(ShapeRecognizer.distance(outline.first!, outline.last!) < 0.001)
        let square = ShapeRecognizer.outline(of: .polygon([.zero, Point(x: 100, y: 0), Point(x: 100, y: 100), Point(x: 0, y: 100)]))
        #expect(square.first == square.last)
        #expect(square.count > 90)
    }
}
