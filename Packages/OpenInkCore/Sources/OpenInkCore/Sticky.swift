import Foundation

/// A sticky note block (decision 0022): a colored square with text.
public struct StickyContent: Codable, Hashable, Sendable {
    public var text: String
    /// sRGB hex "#RRGGBBAA" of the paper.
    public var color: String
    public var width: Double
    public var height: Double
    public var fontSize: Double

    public static let colors = ["#FFE066FF", "#FFB3C1FF", "#A5D8FFFF", "#B2F2BBFF", "#D0BFFFFF", "#FFD8A8FF"]

    public init(text: String = "", color: String = StickyContent.colors[0], width: Double = 200, height: Double = 200,
                fontSize: Double = 20) {
        self.text = text
        self.color = color
        self.width = width
        self.height = height
        self.fontSize = fontSize
    }

    private enum CodingKeys: String, CodingKey { case text, color, width, height, fontSize }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? Self.colors[0]
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 200
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 200
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 20
    }
}
