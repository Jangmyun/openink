import Foundation

/// A typed formula: LaTeX math, typeset by the app (decision 0021).
public struct MathContent: Codable, Hashable, Sendable {
    /// LaTeX math-mode source, without `$` delimiters.
    public var latex: String
    public var fontSize: Double
    /// sRGB hex "#RRGGBBAA"; nil follows the paper (black, or white on dark paper).
    public var color: String?

    public init(latex: String, fontSize: Double = 28, color: String? = nil) {
        self.latex = latex
        self.fontSize = fontSize
        self.color = color
    }

    private enum CodingKeys: String, CodingKey { case latex, fontSize, color }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        latex = try c.decode(String.self, forKey: .latex)
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 28
        color = try c.decodeIfPresent(String.self, forKey: .color)
    }
}
