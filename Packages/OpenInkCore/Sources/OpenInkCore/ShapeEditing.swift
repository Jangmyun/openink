import Foundation

/// Reshaping a recognized shape after it snapped: dragging the pencil while
/// still holding it, or dragging the handles of the selected shape.
extension RecognizedShape {
    /// Bounds of the shape's outline.
    public var bounds: Rect {
        switch self {
        case .line(let a, let b):
            Rect.bounding([a, b])!
        case .polygon(let corners):
            Rect.bounding(corners) ?? .zero
        case .ellipse(let c, let rx, let ry):
            Rect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry)
        }
    }

    /// The shape stretched so that `from` lands on `to` (each axis on its own).
    /// A zero-width or zero-height `from` keeps that axis as it is.
    public func mapped(from: Rect, to: Rect) -> RecognizedShape {
        func map(_ p: Point) -> Point {
            let x = from.width == 0 ? p.x + (to.minX - from.minX) : to.minX + (p.x - from.minX) / from.width * to.width
            let y = from.height == 0 ? p.y + (to.minY - from.minY) : to.minY + (p.y - from.minY) / from.height * to.height
            return Point(x: x, y: y)
        }
        switch self {
        case .line(let a, let b):
            return .line(map(a), map(b))
        case .polygon(let corners):
            return .polygon(corners.map(map))
        case .ellipse(let c, let rx, let ry):
            let sx = from.width == 0 ? 1 : to.width / from.width
            let sy = from.height == 0 ? 1 : to.height / from.height
            return .ellipse(center: map(c), radiusX: abs(rx * sx), radiusY: abs(ry * sy))
        }
    }

    public func moved(by delta: Point) -> RecognizedShape {
        let b = bounds
        return mapped(from: b, to: Rect(x: b.minX + delta.x, y: b.minY + delta.y, width: b.width, height: b.height))
    }

    /// Follows the pencil after the shape snapped while it is still held at
    /// `hold`: a line's end follows the pencil; other shapes stretch from the
    /// corner of their bounds opposite `hold`.
    public func dragged(from hold: Point, to pencil: Point, minimumSize: Double = 8) -> RecognizedShape {
        if case .line(let a, let b) = self {
            // Move the end nearer to where the pencil was held.
            return distance(a, hold) < distance(b, hold) ? .line(pencil, b) : .line(a, pencil)
        }
        let b = bounds
        let anchor = Point(x: hold.x < b.minX + b.width / 2 ? b.maxX : b.minX,
                           y: hold.y < b.minY + b.height / 2 ? b.maxY : b.minY)
        return resized(anchor: anchor, to: pencil, minimumSize: minimumSize)
    }

    /// The shape fitted between `anchor` (a corner of its bounds that stays)
    /// and `point` (where the opposite corner goes).
    public func resized(anchor: Point, to point: Point, minimumSize: Double = 8) -> RecognizedShape {
        let b = bounds
        // Keep the side of the anchor the corner was on, so it can't flip.
        let signX: Double = anchor.x <= b.minX + b.width / 2 ? 1 : -1
        let signY: Double = anchor.y <= b.minY + b.height / 2 ? 1 : -1
        let width = max((point.x - anchor.x) * signX, minimumSize)
        let height = max((point.y - anchor.y) * signY, minimumSize)
        let target = Rect(x: signX > 0 ? anchor.x : anchor.x - width, y: signY > 0 ? anchor.y : anchor.y - height,
                          width: width, height: height)
        return mapped(from: b, to: target)
    }

    private func distance(_ a: Point, _ b: Point) -> Double { hypot(a.x - b.x, a.y - b.y) }
}
