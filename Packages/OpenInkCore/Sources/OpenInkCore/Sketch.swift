import Foundation

/// A sketch strip of a text document (0033, proposed spike): a full-width
/// handwriting area of fixed height in the flow, its ink in points relative
/// to the strip's top-left corner.
public struct SketchContent: Codable, Hashable, Sendable {
    public static let defaultHeight = 240.0
    public static let heightRange = 80.0...1600.0

    public var height: Double
    public var ink: InkContent

    public init(height: Double = SketchContent.defaultHeight, ink: InkContent = InkContent()) {
        self.height = min(max(height, Self.heightRange.lowerBound), Self.heightRange.upperBound)
        self.ink = ink
    }

    private enum CodingKeys: String, CodingKey { case height, ink }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(height: try c.decodeIfPresent(Double.self, forKey: .height) ?? Self.defaultHeight,
                  ink: try c.decodeIfPresent(InkContent.self, forKey: .ink) ?? InkContent())
    }
}
