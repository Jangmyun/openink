import Foundation

/// A stamp (decision 0024): an emoji placed on the canvas to mark something.
/// Its block's placement is the stamp's top-left corner.
public struct StampContent: Codable, Hashable, Sendable {
    /// The emoji drawn.
    public var symbol: String
    /// Width and height, in points.
    public var size: Double

    public static let symbols = ["👍", "❤️", "⭐️", "✅", "❓", "❗️", "🔥", "💡"]
    public static let sizes: [Double] = [28, 40, 60]

    public init(symbol: String = StampContent.symbols[0], size: Double = 40) {
        self.symbol = symbol
        self.size = size
    }

    private enum CodingKeys: String, CodingKey { case symbol, size }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        symbol = try c.decode(String.self, forKey: .symbol)
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? 40
    }

    /// The same stamp `scale` times as large (the lasso's resize).
    public func scaled(by scale: Double) -> StampContent {
        var copy = self
        copy.size = min(max(size * scale, 16), 240)
        return copy
    }

    /// The corner that centers a stamp of this size on `center`.
    public func origin(centeredOn center: Point) -> Point {
        Point(x: center.x - size / 2, y: center.y - size / 2)
    }
}
