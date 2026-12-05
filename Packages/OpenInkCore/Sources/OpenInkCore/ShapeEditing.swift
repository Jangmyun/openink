import Foundation

/// Reshaping a recognized shape after it snapped: dragging the pencil while
/// still holding it, or dragging the handles of the selected shape.
extension RecognizedShape {
    /// Bounds of the shape's outline.
    public var bounds: Rect {
        switch self {
        case .line(let a, let b):
            return Rect.bounding([a, b])!
        case .polygon(let corners), .polyline(let corners):
            return Rect.bounding(corners) ?? .zero
        case .arc:
            return Rect.bounding(ShapeRecognizer.outline(of: self, spacing: 1)) ?? .zero
        case .ellipse(let c, let rx, let ry, let rotation):
            // Half extents of a turned ellipse.
            let w = ((rx * cos(rotation)) * (rx * cos(rotation)) + (ry * sin(rotation)) * (ry * sin(rotation))).squareRoot()
            let h = ((rx * sin(rotation)) * (rx * sin(rotation)) + (ry * cos(rotation)) * (ry * cos(rotation))).squareRoot()
            return Rect(x: c.x - w, y: c.y - h, width: 2 * w, height: 2 * h)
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
        case .polyline(let corners):
            return .polyline(corners.map(map))
        case .arc(let c, let rx, let ry, let rotation, let start, let sweep):
            // Stretch the whole ellipse, then find the arc's ends and middle on it again.
            guard case .ellipse(let nc, let nrx, let nry, let nrot) = RecognizedShape.ellipse(center: c, radiusX: rx, radiusY: ry, rotation: rotation)
                    .mapped(from: from, to: to), nrx > 0, nry > 0 else { return self }
            func point(_ angle: Double) -> Point {
                let x = rx * cos(angle), y = ry * sin(angle)
                return map(Point(x: c.x + x * cos(rotation) - y * sin(rotation), y: c.y + x * sin(rotation) + y * cos(rotation)))
            }
            let samples = (0...16).map { point(start + sweep * Double($0) / 16) }
            let (newStart, newSweep) = ShapeRecognizer.sweepAngles(samples, center: nc, radiusX: nrx, radiusY: nry, rotation: nrot)
            return .arc(center: nc, radiusX: nrx, radiusY: nry, rotation: nrot, start: newStart, sweep: newSweep)
        case .ellipse(let c, let rx, let ry, let rotation):
            let sx = from.width == 0 ? 1 : to.width / from.width
            let sy = from.height == 0 ? 1 : to.height / from.height
            if rotation == 0 || abs(sx - sy) < 1e-9 {
                return .ellipse(center: map(c), radiusX: abs(rx * sx), radiusY: abs(ry * sy), rotation: rotation)
            }
            // Stretching a turned ellipse gives another ellipse: A = S·R·D, its axes are the eigenvectors of A·Aᵀ.
            let cr = cos(rotation), sr = sin(rotation)
            let a11 = sx * cr * rx, a12 = -sx * sr * ry, a21 = sy * sr * rx, a22 = sy * cr * ry
            let c11 = a11 * a11 + a12 * a12, c22 = a21 * a21 + a22 * a22, c12 = a11 * a21 + a12 * a22
            let angle = 0.5 * atan2(2 * c12, c11 - c22)
            let ca = cos(angle), sa = sin(angle)
            let along = c11 * ca * ca + 2 * c12 * sa * ca + c22 * sa * sa
            let across = c11 * sa * sa - 2 * c12 * sa * ca + c22 * ca * ca
            return .ellipse(center: map(c), radiusX: max(along, 0).squareRoot(), radiusY: max(across, 0).squareRoot(), rotation: angle)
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
