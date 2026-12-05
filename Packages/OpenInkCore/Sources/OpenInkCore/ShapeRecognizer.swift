import Foundation

/// A clean shape recognized from a hand-drawn stroke.
public enum RecognizedShape: Equatable, Sendable {
    case line(Point, Point)
    /// Closed polygon (triangle, rectangle, …), corners in drawing order.
    case polygon([Point])
    /// `rotation` (radians) turns the x radius away from the horizontal.
    case ellipse(center: Point, radiusX: Double, radiusY: Double, rotation: Double = 0)
}

/// Recognizes lines, polygons and ellipses in a stroke's centerline. Used
/// for "draw and hold" shape correction.
public enum ShapeRecognizer {
    public static func recognize(_ input: [Point]) -> RecognizedShape? {
        guard input.count >= 4, let bounds = Rect.bounding(input) else { return nil }
        let diagonal = hypot(bounds.width, bounds.height)
        guard diagonal > 12 else { return nil }
        // Evenly spaced along the stroke: holding the pencil still piles up
        // samples in one spot, which would pull every fit toward it.
        let points = evenlySpaced(input, spacing: max(diagonal / 200, 0.5))
        guard points.count >= 4 else { return nil }
        let first = points[0], last = points[points.count - 1]

        // Straight line: everything stays close to the chord.
        let chord = distance(first, last)
        if chord > diagonal * 0.8 {
            let deviation = points.map { distanceToSegment($0, first, last) }.max() ?? 0
            if deviation < max(chord * 0.06, 3) { return .line(first, last) }
        }

        // Everything else must be (nearly) closed.
        guard chord < diagonal * 0.25 else { return nil }

        let polygon = corners(of: points, epsilon: diagonal * 0.07)
        let polygonError = polygon.count >= 3 && polygon.count <= 6
            ? meanDistance(points, toPolygon: polygon) / diagonal : .infinity

        // Ellipse along the stroke's main axes, so tilted ellipses are found too.
        var fit = fitEllipse(points)
        let ellipseError = fit.map { meanEllipseDistance(points, $0) / diagonal } ?? .infinity

        let threshold = 0.035
        if var ellipse = fit, ellipseError < polygonError, ellipseError < threshold {
            if max(ellipse.radiusX, ellipse.radiusY) / min(ellipse.radiusX, ellipse.radiusY) < 1.15 {
                // Nearly round: make it a circle.
                let radius = (ellipse.radiusX + ellipse.radiusY) / 2
                ellipse = EllipseFit(center: ellipse.center, radiusX: radius, radiusY: radius, rotation: 0)
            } else if let level = levelRotation(ellipse.rotation) {
                // Nearly level or upright: make it exactly so.
                ellipse.rotation = level
            }
            fit = ellipse
            return .ellipse(center: ellipse.center, radiusX: ellipse.radiusX, radiusY: ellipse.radiusY, rotation: ellipse.rotation)
        }
        if polygonError < threshold {
            return .polygon(squared(polygon))
        }
        return nil
    }

    /// Points along the shape's outline, about `spacing` apart, ready to
    /// become a stroke. Closed shapes end where they start.
    public static func outline(of shape: RecognizedShape, spacing: Double = 4) -> [Point] {
        switch shape {
        case .line(let a, let b):
            return resample([a, b], spacing: spacing)
        case .polygon(let corners):
            return resample(corners + [corners[0]], spacing: spacing)
        case .ellipse(let center, let rx, let ry, let rotation):
            // Ramanujan's approximation.
            let product: Double = (3 * rx + ry) * (rx + 3 * ry)
            let circumference: Double = Double.pi * (3 * (rx + ry) - product.squareRoot())
            let count = max(Int(circumference / spacing), 24)
            return (0...count).map { i in
                // Start at the top so the stroke closes there.
                let angle = -Double.pi / 2 + 2 * Double.pi * Double(i) / Double(count)
                let x = rx * cos(angle), y = ry * sin(angle)
                return Point(x: center.x + x * cos(rotation) - y * sin(rotation),
                             y: center.y + x * sin(rotation) + y * cos(rotation))
            }
        }
    }

    // MARK: Polygons

    /// Corners of a closed stroke: Douglas–Peucker, then corners that are
    /// nearly straight or too close together are dropped.
    static func corners(of points: [Point], epsilon: Double) -> [Point] {
        // Split the loop at the point farthest from the start so both halves are open curves.
        let start = points[0]
        let farIndex = points.indices.max { distance(points[$0], start) < distance(points[$1], start) } ?? 0
        let firstHalf = simplify(Array(points[0...farIndex]), epsilon: epsilon)
        let secondHalf = simplify(Array(points[farIndex...]) + [start], epsilon: epsilon)
        var corners = Array(firstHalf.dropLast()) + Array(secondHalf.dropLast())

        var changed = true
        while changed && corners.count > 3 {
            changed = false
            for i in corners.indices {
                let previous = corners[(i + corners.count - 1) % corners.count]
                let next = corners[(i + 1) % corners.count]
                let current = corners[i]
                let straight = turnAngle(previous, current, next) < .pi / 7
                let close = distance(current, next) < epsilon * 1.2
                if straight || close {
                    corners.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        return corners
    }

    /// Rectangles drawn roughly level become exact rectangles.
    static func squared(_ corners: [Point]) -> [Point] {
        guard corners.count == 4 else { return corners }
        let levelEdges = corners.indices.allSatisfy { i in
            let a = corners[i], b = corners[(i + 1) % 4]
            let angle = abs(atan2(b.y - a.y, b.x - a.x))
            let offAxis = min(angle, abs(angle - .pi / 2), abs(angle - .pi))
            return offAxis < .pi / 12
        }
        guard levelEdges, let box = Rect.bounding(corners) else { return corners }
        return [Point(x: box.minX, y: box.minY), Point(x: box.maxX, y: box.minY),
                Point(x: box.maxX, y: box.maxY), Point(x: box.minX, y: box.maxY)]
    }

    static func simplify(_ points: [Point], epsilon: Double) -> [Point] {
        guard points.count > 2 else { return points }
        let first = points[0], last = points[points.count - 1]
        var farthest = 0, maxDistance = 0.0
        for i in 1..<(points.count - 1) {
            let d = distanceToSegment(points[i], first, last)
            if d > maxDistance { maxDistance = d; farthest = i }
        }
        guard maxDistance > epsilon else { return [first, last] }
        let left = simplify(Array(points[0...farthest]), epsilon: epsilon)
        let right = simplify(Array(points[farthest...]), epsilon: epsilon)
        return left.dropLast() + right
    }

    // MARK: Geometry

    static func distance(_ a: Point, _ b: Point) -> Double { hypot(a.x - b.x, a.y - b.y) }

    static func distanceToSegment(_ p: Point, _ a: Point, _ b: Point) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(p, a) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1)
        return distance(p, Point(x: a.x + t * dx, y: a.y + t * dy))
    }

    /// How sharply the path turns at `b`, 0 for straight on.
    static func turnAngle(_ a: Point, _ b: Point, _ c: Point) -> Double {
        let angle1 = atan2(b.y - a.y, b.x - a.x), angle2 = atan2(c.y - b.y, c.x - b.x)
        var turn = abs(angle2 - angle1)
        if turn > .pi { turn = 2 * .pi - turn }
        return turn
    }

    static func meanDistance(_ points: [Point], toPolygon corners: [Point]) -> Double {
        let total = points.reduce(0.0) { sum, p in
            sum + corners.indices.map { distanceToSegment(p, corners[$0], corners[($0 + 1) % corners.count]) }.min()!
        }
        return total / Double(points.count)
    }

    struct EllipseFit {
        var center: Point
        var radiusX: Double
        var radiusY: Double
        var rotation: Double
    }

    /// The ellipse along the points' principal axes (from their covariance),
    /// sized to their extent along each axis.
    static func fitEllipse(_ points: [Point]) -> EllipseFit? {
        let n = Double(points.count)
        let mx = points.map(\.x).reduce(0, +) / n, my = points.map(\.y).reduce(0, +) / n
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for p in points {
            sxx += (p.x - mx) * (p.x - mx); syy += (p.y - my) * (p.y - my); sxy += (p.x - mx) * (p.y - my)
        }
        let rotation = 0.5 * atan2(2 * sxy, sxx - syy)
        let c = cos(rotation), s = sin(rotation)
        var minU = Double.infinity, maxU = -Double.infinity, minV = Double.infinity, maxV = -Double.infinity
        for p in points {
            let u = (p.x - mx) * c + (p.y - my) * s
            let v = -(p.x - mx) * s + (p.y - my) * c
            minU = min(minU, u); maxU = max(maxU, u); minV = min(minV, v); maxV = max(maxV, v)
        }
        let rx = (maxU - minU) / 2, ry = (maxV - minV) / 2
        guard rx > 0, ry > 0 else { return nil }
        // Center of the extent, back in drawing coordinates.
        let cu = (maxU + minU) / 2, cv = (maxV + minV) / 2
        return EllipseFit(center: Point(x: mx + cu * c - cv * s, y: my + cu * s + cv * c), radiusX: rx, radiusY: ry, rotation: rotation)
    }

    /// 0 or π/2 when `rotation` is within 8° of level or upright.
    static func levelRotation(_ rotation: Double) -> Double? {
        let quarter = Double.pi / 2
        let nearest = (rotation / quarter).rounded() * quarter
        return abs(rotation - nearest) < 8 * .pi / 180 ? nearest : nil
    }

    static func meanEllipseDistance(_ points: [Point], _ e: EllipseFit) -> Double {
        let mean = (e.radiusX + e.radiusY) / 2
        let c = cos(e.rotation), s = sin(e.rotation)
        let total = points.reduce(0.0) { sum, p in
            let u = (p.x - e.center.x) * c + (p.y - e.center.y) * s
            let v = -(p.x - e.center.x) * s + (p.y - e.center.y) * c
            return sum + abs(hypot(u / e.radiusX, v / e.radiusY) - 1) * mean
        }
        return total / Double(points.count)
    }

    /// Points every `spacing` along the path, plus its last point.
    static func evenlySpaced(_ path: [Point], spacing: Double) -> [Point] {
        guard var previous = path.first else { return [] }
        var result = [previous]
        var carried = 0.0
        for next in path.dropFirst() {
            var segment = distance(previous, next)
            var start = previous
            while carried + segment >= spacing {
                let t = (spacing - carried) / segment
                let point = Point(x: start.x + (next.x - start.x) * t, y: start.y + (next.y - start.y) * t)
                result.append(point)
                segment -= spacing - carried
                start = point
                carried = 0
            }
            carried += segment
            previous = next
        }
        if let last = path.last, result.last != last, carried > spacing * 0.1 { result.append(last) }
        return result
    }

    static func resample(_ path: [Point], spacing: Double) -> [Point] {
        var result = [path[0]]
        for (a, b) in zip(path, path.dropFirst()) {
            let steps = max(Int(distance(a, b) / spacing), 1)
            for s in 1...steps {
                let t = Double(s) / Double(steps)
                result.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return result
    }
}
