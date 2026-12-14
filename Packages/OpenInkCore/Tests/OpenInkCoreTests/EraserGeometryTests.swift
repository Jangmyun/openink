import Testing
@testable import OpenInkCore

@Suite struct EraserGeometryTests {
    let path = [Point(x: 0, y: 0), Point(x: 50, y: 0), Point(x: 100, y: 0)]

    private func line(atY y: Double, from x0: Double = 20, to x1: Double = 80) -> [Point] {
        stride(from: x0, through: x1, by: 5).map { Point(x: $0, y: y) }
    }

    @Test func distanceBetweenSegments() {
        #expect(EraserGeometry.distance(Point(x: 0, y: 0), Point(x: 10, y: 0), Point(x: 5, y: -5), Point(x: 5, y: 5)) == 0)
        #expect(EraserGeometry.distance(Point(x: 0, y: 0), Point(x: 10, y: 0), Point(x: 0, y: 3), Point(x: 10, y: 3)) == 3)
        #expect(EraserGeometry.distance(Point(x: 0, y: 0), Point(x: 10, y: 0), Point(x: 13, y: 4), Point(x: 20, y: 4)) == 5)
        // Points stand in for segments.
        #expect(EraserGeometry.distance(Point(x: 0, y: 0), Point(x: 0, y: 0), Point(x: 3, y: 4), Point(x: 3, y: 4)) == 5)
    }

    @Test func lineJustInsideTheTipIsTouched() {
        // Radius 10, the line 1 wide on each side: reached up to 11 away.
        #expect(EraserGeometry.touches(path: path, radius: 10, line: line(atY: 10.5), halfWidths: [1]))
        #expect(EraserGeometry.touches(path: path, radius: 10, line: line(atY: -10.5), halfWidths: [1]))
    }

    @Test func lineJustOutsideTheTipIsKept() {
        #expect(!EraserGeometry.touches(path: path, radius: 10, line: line(atY: 11.5), halfWidths: [1]))
        #expect(!EraserGeometry.touches(path: path, radius: 10, line: line(atY: -11.5), halfWidths: [1]))
        #expect(!EraserGeometry.touches(path: path, radius: 10, line: line(atY: 10.5), halfWidths: []))
    }

    @Test func crossingLineIsTouchedBetweenItsPoints() {
        // Only two points, far from the path, but the segment crosses it.
        let crossing = [Point(x: 50, y: -100), Point(x: 50, y: 100)]
        #expect(EraserGeometry.touches(path: path, radius: 1, line: crossing, halfWidths: [0]))
    }

    @Test func pathEndsAreRound() {
        // Beyond the end of the path, the tip reaches as far as its radius.
        #expect(EraserGeometry.touches(path: path, radius: 10, line: line(atY: 0, from: 109, to: 150), halfWidths: [0]))
        #expect(!EraserGeometry.touches(path: path, radius: 10, line: line(atY: 0, from: 111, to: 150), halfWidths: [0]))
        #expect(!EraserGeometry.touches(path: path, radius: 10, line: [Point(x: 108, y: 8)], halfWidths: [0]))
        #expect(EraserGeometry.touches(path: path, radius: 10, line: [Point(x: 106, y: 6)], halfWidths: [0]))
    }

    @Test func tapIsOnePoint() {
        let tap = [Point(x: 0, y: 0)]
        #expect(EraserGeometry.touches(path: tap, radius: 5, line: line(atY: 4, from: -20, to: 20), halfWidths: [0.5]))
        #expect(!EraserGeometry.touches(path: tap, radius: 5, line: line(atY: 6, from: -20, to: 20), halfWidths: [0.5]))
    }

    @Test func widthPerPoint() {
        // Thick where it passes the path, thin elsewhere.
        let points = [Point(x: 40, y: 12), Point(x: 50, y: 12), Point(x: 60, y: 12)]
        #expect(EraserGeometry.touches(path: path, radius: 10, line: points, halfWidths: [3, 3, 0]))
        #expect(!EraserGeometry.touches(path: path, radius: 10, line: points, halfWidths: [1, 1, 1]))
    }

    @Test func emptyInputsTouchNothing() {
        #expect(!EraserGeometry.touches(path: [], radius: 10, line: line(atY: 0), halfWidths: [1]))
        #expect(!EraserGeometry.touches(path: path, radius: 10, line: [], halfWidths: [1]))
    }
}
