/// How a note's sheet looks. Stored per note and independent of the
/// system light/dark appearance.
public struct PaperStyle: Codable, Hashable, Sendable {
    public var color: PaperColor
    public var pattern: PaperPattern
    public var spacing: PaperSpacing

    public init(color: PaperColor, pattern: PaperPattern, spacing: PaperSpacing) {
        self.color = color
        self.pattern = pattern
        self.spacing = spacing
    }

    public static let `default` = PaperStyle(color: .white, pattern: .dots, spacing: .medium)
}

public enum PaperColor: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case white, ivory, mist, slate, black

    public var id: Self { self }

    /// sRGB hex, "#RRGGBBAA".
    public var hex: String {
        switch self {
        case .white: "#FFFFFFFF"
        case .ivory: "#FBF6E9FF"
        case .mist: "#ECEFF3FF"
        case .slate: "#2C2F36FF"
        case .black: "#121212FF"
        }
    }

    /// Dark sheets render ink in dark appearance (black ink shows as white).
    public var isDark: Bool {
        switch self {
        case .white, .ivory, .mist: false
        case .slate, .black: true
        }
    }
}

public enum PaperPattern: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case blank, dots, grid, lines

    public var id: Self { self }
}

public enum PaperSpacing: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case narrow, medium, wide

    public var id: Self { self }

    /// Distance between lines or dots, in canvas points at 100% zoom.
    public var points: Double {
        switch self {
        case .narrow: 24
        case .medium: 32
        case .wide: 44
        }
    }
}
