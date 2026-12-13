import Foundation

/// A clean shape recognized from a hand-drawn stroke.
public enum RecognizedShape: Equatable, Sendable {
    case line(Point, Point)
    /// Closed polygon (triangle, rectangle, …), corners in drawing order.
    case polygon([Point])
    /// `rotation` (radians) turns the x radius away from the horizontal.
    case ellipse(center: Point, radiusX: Double, radiusY: Double, rotation: Double = 0)
    /// Part of an ellipse (or circle): from angle `start`, turning by `sweep`
    /// (radians, negative turns the other way), in the ellipse's own frame.
    case arc(center: Point, radiusX: Double, radiusY: Double, rotation: Double, start: Double, sweep: Double)
    /// Open line with corners, like "<" or "Z".
    case polyline([Point])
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

        // Open strokes: arcs and bent lines.
        guard chord < diagonal * 0.25 else { return recognizeOpen(points, diagonal: diagonal) }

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

    // MARK: Open shapes

    /// An arc (part of a circle, or half an ellipse on the stroke's chord) or
    /// a line with 1–3 corners, whichever fits the open stroke best.
    static func recognizeOpen(_ points: [Point], diagonal: Double) -> RecognizedShape? {
        let threshold = 0.035
        var best: (shape: RecognizedShape, error: Double)?
        func consider(_ shape: RecognizedShape?, _ error: Double) {
            guard let shape, error < threshold, error < (best?.error ?? .infinity) else { return }
            best = (shape, error)
        }
        let circle = circularArc(points)
        consider(circle?.shape, (circle?.error ?? .infinity) / diagonal)
        let half = halfEllipse(points)
        consider(half?.shape, (half?.error ?? .infinity) / diagonal)

        // A bent line wins only if its corners are real corners and it fits clearly better.
        let corners = simplify(points, epsilon: diagonal * 0.06)
        if corners.count >= 3, corners.count <= 4,
           zip(zip(corners, corners.dropFirst()), corners.dropFirst(2)).allSatisfy({ turnAngle($0.0, $0.1, $1) > .pi / 6 }) {
            let error = meanDistance(points, toPath: corners) / diagonal
            if error < threshold, error < (best?.error ?? .infinity) * 0.7 { best = (.polyline(corners), error) }
        }
        return best?.shape
    }

    /// Least-squares circle (Kåsa), as an arc from the first point to the last.
    static func circularArc(_ points: [Point]) -> (shape: RecognizedShape, error: Double)? {
        // Solve x² + y² + D·x + E·y + F = 0 in the normal equations.
        var sxx = 0.0, sxy = 0.0, syy = 0.0, sx = 0.0, sy = 0.0, sxz = 0.0, syz = 0.0, sz = 0.0
        let n = Double(points.count)
        for p in points {
            let z = p.x * p.x + p.y * p.y
            sxx += p.x * p.x; sxy += p.x * p.y; syy += p.y * p.y; sx += p.x; sy += p.y
            sxz += p.x * z; syz += p.y * z; sz += z
        }
        let m: [[Double]] = [[sxx, sxy, sx], [sxy, syy, sy], [sx, sy, n]]
        guard let solution = solve3(m, [-sxz, -syz, -sz]) else { return nil }
        let center = Point(x: -solution[0] / 2, y: -solution[1] / 2)
        let r2 = center.x * center.x + center.y * center.y - solution[2]
        guard r2 > 0 else { return nil }
        let r = r2.squareRoot()
        let error = points.map { abs(distance($0, center) - r) }.reduce(0, +) / n
        let (start, sweep) = sweepAngles(points, center: center, radiusX: r, radiusY: r, rotation: 0)
        // A nearly straight or nearly closed curve isn't an arc.
        guard abs(sweep) > .pi / 6, abs(sweep) < 1.9 * .pi else { return nil }
        return (.arc(center: center, radiusX: r, radiusY: r, rotation: 0, start: start, sweep: sweep), error)
    }

    /// Half an ellipse whose axis is the chord between the stroke's ends: an
    /// arch, a "U", a "(".
    static func halfEllipse(_ points: [Point]) -> (shape: RecognizedShape, error: Double)? {
        let first = points[0], last = points[points.count - 1]
        let chord = distance(first, last)
        guard chord > 0 else { return nil }
        let rotation = atan2(last.y - first.y, last.x - first.x)
        let c = cos(rotation), s = sin(rotation)
        let center = Point(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2)
        let local = points.map { p in
            (u: (p.x - center.x) * c + (p.y - center.y) * s, v: -(p.x - center.x) * s + (p.y - center.y) * c)
        }
        // Which side of the chord the curve bulges to, and how far.
        let side: Double = local.map(\.v).reduce(0, +) >= 0 ? 1 : -1
        let height = local.map { $0.v * side }.max() ?? 0
        let a = chord / 2
        guard height > chord * 0.08 else { return nil }
        let mean = (a + height) / 2
        let error = local.map { abs(hypot($0.u / a, $0.v * side / height) - 1) * mean }.reduce(0, +) / Double(local.count)
        // From the first end (angle π) over the bulge to the other end (angle 0 or 2π).
        return (.arc(center: center, radiusX: a, radiusY: height, rotation: rotation, start: .pi, sweep: -side * .pi), error)
    }

    /// Start angle and signed sweep of the arc through `points`, measured in
    /// the ellipse's own frame.
    static func sweepAngles(_ points: [Point], center: Point, radiusX: Double, radiusY: Double, rotation: Double) -> (Double, Double) {
        let c = cos(rotation), s = sin(rotation)
        func angle(_ p: Point) -> Double {
            let u = (p.x - center.x) * c + (p.y - center.y) * s
            let v = -(p.x - center.x) * s + (p.y - center.y) * c
            return atan2(v / radiusY, u / radiusX)
        }
        // Unwrap along the stroke so the sweep counts every turn.
        var total = 0.0
        var previous = angle(points[0])
        for p in points.dropFirst() {
            let a = angle(p)
            var d = a - previous
            if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
            total += d
            previous = a
        }
        return (angle(points[0]), total)
    }

    static func meanDistance(_ points: [Point], toPath corners: [Point]) -> Double {
        points.reduce(0.0) { sum, p in
            sum + zip(corners, corners.dropFirst()).map { distanceToSegment(p, $0, $1) }.min()!
        } / Double(points.count)
    }

    /// Gaussian elimination for a 3×3 system.
    static func solve3(_ m: [[Double]], _ b: [Double]) -> [Double]? {
        var a = m.enumerated().map { $1 + [b[$0]] }
        for col in 0..<3 {
            guard let pivot = (col..<3).max(by: { abs(a[$0][col]) < abs(a[$1][col]) }), abs(a[pivot][col]) > 1e-12 else { return nil }
            a.swapAt(col, pivot)
            for row in 0..<3 where row != col {
                let f = a[row][col] / a[col][col]
                for k in col..<4 { a[row][k] -= f * a[col][k] }
            }
        }
        return (0..<3).map { a[$0][3] / a[$0][$0] }
    }

    /// Control points for a stroke of the shape, for a renderer that runs a
    /// smoothing spline through them (PencilKit). Like `outline(of:)`, but
    /// every corner is repeated so the spline goes through it: a lone
    /// control point at a corner is cut off (about 0.7 pt at 3 pt spacing),
    /// while a stroke's own start and end are not, so the corner a rectangle
    /// started and ended at looked sharper than the other three.
    public static func strokePoints(of shape: RecognizedShape, spacing: Double = 3) -> [Point] {
        outline(of: shape, spacing: spacing, cornerRepeats: 3)
    }

    /// Points along the shape's outline, about `spacing` apart, ready to
    /// become a stroke. Closed shapes end where they start.
    ///
    /// Polygons start and end in the middle of their first edge, so every
    /// corner is a bend inside the path rather than one of its ends, and
    /// the points next to each corner sit at the same distances from it.
    public static func outline(of shape: RecognizedShape, spacing: Double = 4) -> [Point] {
        outline(of: shape, spacing: spacing, cornerRepeats: 1)
    }

    static func outline(of shape: RecognizedShape, spacing: Double, cornerRepeats: Int) -> [Point] {
        switch shape {
        case .line(let a, let b):
            return resample([a, b], spacing: spacing)
        case .polygon(let corners):
            return polygonPath(corners, spacing: spacing, cornerRepeats: cornerRepeats)
        case .polyline(let corners):
            return polylinePath(corners, spacing: spacing, cornerRepeats: cornerRepeats)
        case .arc(let center, let rx, let ry, let rotation, let start, let sweep):
            let length = abs(sweep) * (rx + ry) / 2
            let count = max(Int(length / spacing), 8)
            return (0...count).map { i in
                let angle = start + sweep * Double(i) / Double(count)
                let x = rx * cos(angle), y = ry * sin(angle)
                return Point(x: center.x + x * cos(rotation) - y * sin(rotation),
                             y: center.y + x * sin(rotation) + y * cos(rotation))
            }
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

    /// Points strictly between `a` and `b`, laid out from both ends at
    /// exactly `spacing`, so each end has the same neighbours whatever the
    /// edge's length; the middle of the edge takes up the remainder.
    static func edgeInterior(_ a: Point, _ b: Point, spacing: Double) -> [Point] {
        let length = distance(a, b)
        guard length > 0 else { return [] }
        func at(_ d: Double) -> Point {
            let t = d / length
            return Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        let half = length / 2
        // The last point on each side stays at least half a step from the middle.
        let perSide = max(Int(((half - spacing / 2) / spacing).rounded(.down)), 0)
        let fromA = (0..<perSide).map { at(Double($0 + 1) * spacing) }
        let fromB = (0..<perSide).reversed().map { at(length - Double($0 + 1) * spacing) }
        return fromA + [at(half)] + fromB
    }

    /// A closed polygon, from the middle of its first edge round to the same point.
    static func polygonPath(_ corners: [Point], spacing: Double, cornerRepeats: Int) -> [Point] {
        guard corners.count >= 2 else { return corners }
        let edges = corners.indices.map { edgeInterior(corners[$0], corners[($0 + 1) % corners.count], spacing: spacing) }
        guard !edges[0].isEmpty else { return corners + [corners[0]] }
        // edgeInterior always has an odd count, with the middle point at its centre.
        let middle = edges[0].count / 2
        var path = Array(edges[0][middle...])
        for i in 1..<corners.count {
            path += Array(repeating: corners[i], count: cornerRepeats) + edges[i]
        }
        path += Array(repeating: corners[0], count: cornerRepeats) + edges[0][...middle]
        return path
    }

    /// An open line with corners: each end once, each bend `cornerRepeats` times.
    static func polylinePath(_ corners: [Point], spacing: Double, cornerRepeats: Int) -> [Point] {
        guard let first = corners.first else { return [] }
        var path = [first]
        for i in corners.indices.dropFirst() {
            path += edgeInterior(corners[i - 1], corners[i], spacing: spacing)
            path += Array(repeating: corners[i], count: i == corners.count - 1 ? 1 : cornerRepeats)
        }
        return path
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
