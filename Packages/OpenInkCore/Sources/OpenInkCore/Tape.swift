import Foundation

/// A cover tape stroke (decision 0023): an opaque band that hides what's
/// under it until tapped. Points are relative to the block's corner.
public struct TapeContent: Codable, Hashable, Sendable {
    public var points: [Point]
    public var width: Double
    /// sRGB hex "#RRGGBBAA".
    public var color: String
    /// Shown as an outline, with what's under it visible.
    public var revealed: Bool

    public static let colors = ["#F59F00FF", "#4DABF7FF", "#69DB7CFF", "#ADB5BDFF"]

    public init(points: [Point], width: Double = 24, color: String = TapeContent.colors[0], revealed: Bool = false) {
        self.points = points
        self.width = width
        self.color = color
        self.revealed = revealed
    }

    /// A tape from points in canvas coordinates: the points move to be
    /// relative to the returned origin (the band's top-left corner).
    public static func from(canvasPoints: [Point], width: Double, color: String) -> (origin: Point, tape: TapeContent) {
        let canvasPoints = thinned(canvasPoints, spacing: max(width / 8, 1.5))
        let half = width / 2
        let minX = (canvasPoints.map(\.x).min() ?? 0) - half
        let minY = (canvasPoints.map(\.y).min() ?? 0) - half
        let local = canvasPoints.map { Point(x: $0.x - minX, y: $0.y - minY) }
        return (Point(x: minX, y: minY), TapeContent(points: local, width: width, color: color))
    }

    /// Drops points closer than `spacing` to the last one kept (keeping the
    /// final point), so a touch's many samples make a light, smooth band.
    static func thinned(_ points: [Point], spacing: Double) -> [Point] {
        guard var last = points.first else { return [] }
        var kept = [last]
        for point in points.dropFirst() where hypot(point.x - last.x, point.y - last.y) >= spacing {
            kept.append(point)
            last = point
        }
        if let end = points.last, kept.last != end { kept.append(end) }
        return kept
    }

    /// The band's size (points plus half the width all round).
    public var size: Size {
        let half = width / 2
        let maxX = (points.map(\.x).max() ?? 0) + half
        let maxY = (points.map(\.y).max() ?? 0) + half
        return Size(width: max(maxX, width), height: max(maxY, width))
    }

    /// Whether `point` (relative to the corner) is on the band, give or take `slop`.
    public func contains(_ point: Point, slop: Double = 6) -> Bool {
        let reach = width / 2 + slop
        guard points.count > 1 else {
            return points.first.map { hypot($0.x - point.x, $0.y - point.y) <= reach } ?? false
        }
        for (a, b) in zip(points, points.dropFirst()) {
            let dx = b.x - a.x, dy = b.y - a.y
            let length2 = dx * dx + dy * dy
            let t = length2 > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length2, 0), 1) : 0
            if hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy)) <= reach { return true }
        }
        return false
    }

    /// The same tape `scale` times as large (the lasso's resize).
    public func scaled(by scale: Double) -> TapeContent {
        var copy = self
        copy.points = points.map { Point(x: $0.x * scale, y: $0.y * scale) }
        copy.width = min(max(width * scale, 6), 200)
        return copy
    }
}
