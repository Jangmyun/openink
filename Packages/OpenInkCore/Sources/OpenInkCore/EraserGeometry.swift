/// Geometry for OpenInk's stroke eraser: whether the eraser, dragged along a
/// path with a round tip, touches a line with a width of its own (an ink
/// stroke or a cover tape).
public enum EraserGeometry {
    /// Shortest distance between the segments `a`–`b` and `c`–`d` (either may
    /// be a single point).
    public static func distance(_ a: Point, _ b: Point, _ c: Point, _ d: Point) -> Double {
        if segmentsCross(a, b, c, d) { return 0 }
        return min(min(pointToSegment(a, c, d), pointToSegment(b, c, d)),
                   min(pointToSegment(c, a, b), pointToSegment(d, a, b)))
    }

    /// Whether a tip `radius` wide on each side of `path` (the tip's centre;
    /// one point for a tap) touches `line`, which is `halfWidths` wide on each
    /// side of its points: one value per point, or one for the whole line
    /// (none means no width).
    public static func touches(path: [Point], radius: Double, line: [Point], halfWidths: [Double]) -> Bool {
        guard let first = path.first, !line.isEmpty else { return false }
        let maxHalf = halfWidths.max() ?? 0
        // The path's box, grown by everything that can reach it.
        var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
        for p in path {
            minX = min(minX, p.x); minY = min(minY, p.y)
            maxX = max(maxX, p.x); maxY = max(maxY, p.y)
        }
        let reach = radius + maxHalf
        minX -= reach; minY -= reach; maxX += reach; maxY += reach
        let half: (Int) -> Double = { index in
            halfWidths.isEmpty ? 0 : halfWidths.count == 1 ? halfWidths[0] : halfWidths[min(index, halfWidths.count - 1)]
        }
        let pathSegments = path.count == 1 ? [(first, first)] : Array(zip(path, path.dropFirst()))
        let lineCount = max(line.count - 1, 1)
        for index in 0..<lineCount {
            let c = line[index], d = line.count == 1 ? c : line[index + 1]
            // Segments wholly outside the path's box can't be reached.
            if max(c.x, d.x) < minX || min(c.x, d.x) > maxX || max(c.y, d.y) < minY || min(c.y, d.y) > maxY { continue }
            let limit = radius + max(half(index), half(index + 1))
            for (a, b) in pathSegments where distance(a, b, c, d) <= limit {
                return true
            }
        }
        return false
    }

    static func pointToSegment(_ p: Point, _ a: Point, _ b: Point) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length2 = dx * dx + dy * dy
        let t = length2 > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length2, 0), 1) : 0
        let x = a.x + t * dx - p.x, y = a.y + t * dy - p.y
        return (x * x + y * y).squareRoot()
    }

    /// Whether the segments properly cross or touch (collinear overlaps are
    /// left to the endpoint distances, which are then 0).
    static func segmentsCross(_ a: Point, _ b: Point, _ c: Point, _ d: Point) -> Bool {
        let d1 = cross(c, d, a), d2 = cross(c, d, b), d3 = cross(a, b, c), d4 = cross(a, b, d)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    private static func cross(_ o: Point, _ a: Point, _ b: Point) -> Double {
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    }
}
