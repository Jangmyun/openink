import Testing
@testable import OpenInkCore

@Suite struct ShapeEditingTests {
    let square = RecognizedShape.polygon([Point(x: 0, y: 0), Point(x: 100, y: 0), Point(x: 100, y: 100), Point(x: 0, y: 100)])

    @Test func dragFromBottomRightStretchesFromTopLeft() {
        let shape = square.dragged(from: Point(x: 100, y: 100), to: Point(x: 200, y: 150))
        #expect(shape.bounds == Rect(x: 0, y: 0, width: 200, height: 150))
    }

    @Test func dragFromTopLeftKeepsBottomRight() {
        let shape = square.dragged(from: Point(x: 0, y: 0), to: Point(x: -50, y: 20))
        #expect(shape.bounds == Rect(x: -50, y: 20, width: 150, height: 80))
    }

    @Test func dragCantFlipOrCollapse() {
        let shape = square.dragged(from: Point(x: 100, y: 100), to: Point(x: -40, y: -40))
        #expect(shape.bounds == Rect(x: 0, y: 0, width: 8, height: 8))
    }

    @Test func lineEndFollowsThePencil() {
        let line = RecognizedShape.line(Point(x: 0, y: 0), Point(x: 100, y: 0))
        #expect(line.dragged(from: Point(x: 98, y: 1), to: Point(x: 150, y: 50)) == .line(Point(x: 0, y: 0), Point(x: 150, y: 50)))
        #expect(line.dragged(from: Point(x: 2, y: 0), to: Point(x: -10, y: -10)) == .line(Point(x: -10, y: -10), Point(x: 100, y: 0)))
    }

    @Test func ellipseScalesItsRadii() {
        let circle = RecognizedShape.ellipse(center: Point(x: 50, y: 50), radiusX: 50, radiusY: 50)
        let shape = circle.resized(anchor: Point(x: 0, y: 0), to: Point(x: 200, y: 100))
        #expect(shape == .ellipse(center: Point(x: 100, y: 50), radiusX: 100, radiusY: 50))
    }

    @Test func horizontalLineKeepsItsHeightWhenMoved() {
        let line = RecognizedShape.line(Point(x: 0, y: 10), Point(x: 100, y: 10))
        #expect(line.moved(by: Point(x: 5, y: 5)) == .line(Point(x: 5, y: 15), Point(x: 105, y: 15)))
    }

    @Test func stretchedTiltedEllipseFillsTheNewBounds() {
        let tilted = RecognizedShape.ellipse(center: Point(x: 0, y: 0), radiusX: 100, radiusY: 30, rotation: .pi / 5)
        let target = Rect(x: 10, y: 20, width: 300, height: 120)
        let b = tilted.mapped(from: tilted.bounds, to: target).bounds
        #expect(abs(b.minX - 10) < 0.01 && abs(b.minY - 20) < 0.01 && abs(b.width - 300) < 0.01 && abs(b.height - 120) < 0.01)
    }

    @Test func stretchedArcKeepsItsEndsOnTheNewBounds() {
        let arch = RecognizedShape.arc(center: Point(x: 0, y: 0), radiusX: 100, radiusY: 40, rotation: 0, start: .pi, sweep: -.pi)
        let target = Rect(x: 0, y: 0, width: 400, height: 100)
        let stretched = arch.mapped(from: arch.bounds, to: target)
        let b = stretched.bounds
        #expect(abs(b.width - 400) < 1 && abs(b.height - 100) < 1)
        let outline = ShapeRecognizer.outline(of: stretched)
        // y grows downward: this arc bulges down, and still does after stretching.
        #expect(outline[outline.count / 2].y > 99)
    }
}
