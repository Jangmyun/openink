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
        guard case .ellipse(_, let rx, let ry, _)? = ShapeRecognizer.recognize(handEllipse(rx: 100, ry: 104)) else {
            Issue.record("not an ellipse"); return
        }
        #expect(rx == ry)
        #expect(abs(rx - 103) < 8)
    }

    @Test func recognizesEllipse() {
        guard case .ellipse(_, let rx, let ry, _)? = ShapeRecognizer.recognize(handEllipse(rx: 160, ry: 80)) else {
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

    /// A long ellipse drawn on a slant (like a hand-drawn oval at -35°) stays an ellipse with that tilt.
    @Test func recognizesTiltedEllipse() throws {
        let tilt = -35 * Double.pi / 180
        let points = handEllipse(rx: 180, ry: 60).map { p -> Point in
            let x = p.x - 300, y = p.y - 300
            return Point(x: 300 + x * cos(tilt) - y * sin(tilt), y: 300 + x * sin(tilt) + y * cos(tilt))
        }
        guard case .ellipse(let center, let rx, let ry, let rotation)? = ShapeRecognizer.recognize(points) else {
            Issue.record("not an ellipse: \(String(describing: ShapeRecognizer.recognize(points)))"); return
        }
        #expect(abs(center.x - 300) < 8 && abs(center.y - 300) < 8)
        #expect(abs(rx - 180) < 10 && abs(ry - 60) < 10)
        // The axis direction is the same line either way round.
        let degrees = (rotation * 180 / .pi).truncatingRemainder(dividingBy: 180)
        #expect(abs(degrees + 35) < 4 || abs(degrees - 145) < 4)
    }

    @Test func nearlyLevelEllipseIsLevelled() throws {
        let tilt = 4 * Double.pi / 180
        let points = handEllipse(rx: 160, ry: 80).map { p -> Point in
            let x = p.x - 300, y = p.y - 300
            return Point(x: 300 + x * cos(tilt) - y * sin(tilt), y: 300 + x * sin(tilt) + y * cos(tilt))
        }
        guard case .ellipse(_, _, _, let rotation)? = ShapeRecognizer.recognize(points) else { Issue.record("not an ellipse"); return }
        #expect(abs(rotation.truncatingRemainder(dividingBy: .pi / 2)) < 1e-9)
    }

    /// Real hand-drawn ovals, also with the pile of samples that holding the
    /// pencil still at the end adds, stay ellipses.
    @Test func handDrawnOvalsStayEllipsesWhenHeld() {
        for (index, oval) in handDrawnOvals.enumerated() {
            for held in [oval, oval + Array(repeating: oval.last!, count: 150)] {
                guard case .ellipse? = ShapeRecognizer.recognize(held) else {
                    Issue.record("oval \(index) (\(held.count) points): \(String(describing: ShapeRecognizer.recognize(held)))")
                    continue
                }
            }
        }
    }

    @Test func evenlySpacedDropsPiles() {
        let path = [Point(x: 0, y: 0)] + Array(repeating: Point(x: 10, y: 0), count: 50)
        let spaced = ShapeRecognizer.evenlySpaced(path, spacing: 1)
        #expect(spaced.count == 11)
        #expect(spaced.last == Point(x: 10, y: 0))
    }

    /// Real hand-drawn "(", arch and "U" become arcs; "<" becomes a bent line;
    /// also with the samples that holding the pencil still adds.
    @Test func recognizesHandDrawnOpenShapes() {
        for (name, stroke) in handDrawnOpenShapes {
            for held in [stroke, stroke + Array(repeating: stroke.last!, count: 150)] {
                let shape = ShapeRecognizer.recognize(held)
                switch (name, shape) {
                case ("angle", .polyline(let corners)?): #expect(corners.count == 3)
                case ("paren", .arc?), ("arch", .arc?), ("cup", .arc?): break
                default: Issue.record("\(name) (\(held.count) points): \(String(describing: shape))")
                }
            }
        }
    }

    @Test func arcsBulgeTheRightWay() throws {
        // Arch: the middle of the outline is above the ends (smaller y).
        guard case .arc? = ShapeRecognizer.recognize(handDrawnOpenShapes["arch"]!) else { Issue.record("not an arc"); return }
        let arch = ShapeRecognizer.outline(of: ShapeRecognizer.recognize(handDrawnOpenShapes["arch"]!)!)
        #expect(arch[arch.count / 2].y < min(arch.first!.y, arch.last!.y) - 20)
        let cup = ShapeRecognizer.outline(of: ShapeRecognizer.recognize(handDrawnOpenShapes["cup"]!)!)
        #expect(cup[cup.count / 2].y > max(cup.first!.y, cup.last!.y) + 20)
    }

    @Test func straightLinesStayLines() {
        let line = (0...40).map { Point(x: Double($0) * 5, y: Double($0) * 2 + (($0 % 2 == 0) ? 0.5 : -0.5)) }
        guard case .line? = ShapeRecognizer.recognize(line) else { Issue.record("\(String(describing: ShapeRecognizer.recognize(line)))"); return }
    }

    // MARK: Corners of snapped shapes

    /// Distances from a corner to the 4 points before and after its run of repeats.
    private func neighbourhood(of corner: Point, in path: [Point]) -> (repeats: Int, before: [Double], after: [Double])? {
        guard let first = path.firstIndex(of: corner) else { return nil }
        var last = first
        while last + 1 < path.count, path[last + 1] == corner { last += 1 }
        guard first >= 4, last + 4 < path.count else { return nil }
        let before = (1...4).map { (ShapeRecognizer.distance(path[first - $0], corner) * 1000).rounded() / 1000 }
        let after = (1...4).map { (ShapeRecognizer.distance(path[last + $0], corner) * 1000).rounded() / 1000 }
        return (last - first + 1, before, after)
    }

    /// A closed polygon's stroke starts and ends mid-edge, so no corner is
    /// an end of the stroke; and every corner gets the same treatment.
    @Test(arguments: [
        [Point(x: 50, y: 50), Point(x: 350, y: 50), Point(x: 350, y: 250), Point(x: 50, y: 250)],
        [Point(x: 0, y: 0), Point(x: 101, y: 0), Point(x: 101, y: 37.5), Point(x: 0, y: 37.5)],
        [Point(x: 10, y: 200), Point(x: 110, y: 20), Point(x: 230, y: 190)],
    ])
    func closedShapesTreatEveryCornerAlike(corners: [Point]) throws {
        let path = ShapeRecognizer.strokePoints(of: .polygon(corners), spacing: 3)
        let start = Point(x: (corners[0].x + corners[1].x) / 2, y: (corners[0].y + corners[1].y) / 2)
        #expect(ShapeRecognizer.distance(path.first!, start) < 1e-9)
        #expect(path.first == path.last)
        for corner in corners {
            let local = try #require(neighbourhood(of: corner, in: path), "corner \(corner) at the path's end")
            #expect(local.repeats == 3)
            #expect(local.before == [3, 6, 9, 12])
            #expect(local.after == [3, 6, 9, 12])
        }
        // No gaps along the edges.
        for (a, b) in zip(path, path.dropFirst()) { #expect(ShapeRecognizer.distance(a, b) <= 4.5) }
        // The plain outline has the same order, each corner once.
        let outline = ShapeRecognizer.outline(of: .polygon(corners), spacing: 3)
        #expect(outline.first == path.first && outline.last == path.last)
        for corner in corners { #expect(outline.filter { $0 == corner }.count == 1) }
    }

    @Test func polylineBendsAreRepeatedButNotItsEnds() {
        let corners = [Point(x: 0, y: 0), Point(x: 100, y: 50), Point(x: 0, y: 100)]
        let path = ShapeRecognizer.strokePoints(of: .polyline(corners), spacing: 3)
        #expect(path.first == corners[0] && path.last == corners[2])
        #expect(path.filter { $0 == corners[0] }.count == 1)
        #expect(path.filter { $0 == corners[1] }.count == 3)
        #expect(path.filter { $0 == corners[2] }.count == 1)
    }

    @Test func tinyPolygonsStillClose() {
        let corners = [Point(x: 0, y: 0), Point(x: 2, y: 0), Point(x: 2, y: 2), Point(x: 0, y: 2)]
        let path = ShapeRecognizer.strokePoints(of: .polygon(corners), spacing: 3)
        #expect(path.first == path.last)
        for corner in corners { #expect(path.contains(corner)) }
    }
}
