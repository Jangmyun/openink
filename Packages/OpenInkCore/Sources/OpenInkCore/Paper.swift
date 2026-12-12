import Foundation

/// How a note's sheet looks. Stored per note and independent of the
/// system light/dark appearance.
public struct PaperStyle: Codable, Hashable, Sendable {
    public var color: PaperColor
    public var pattern: PaperPattern
    public var spacing: PaperSpacing
    /// A user-picked sheet color ("#RRGGBBAA") that overrides `color`.
    public var customColor: String?
    /// Ruled pages with a margin line down the left (decision 0026). Stored
    /// beside `.lines`, so older versions show plain ruled pages.
    public var marginLine: Bool?

    public init(color: PaperColor, pattern: PaperPattern, spacing: PaperSpacing, customColor: String? = nil,
                marginLine: Bool? = nil) {
        self.color = color
        self.pattern = pattern
        self.spacing = spacing
        self.customColor = customColor
        self.marginLine = marginLine
    }

    /// Whether pages show the margin line.
    public var hasMarginLine: Bool { pattern == .lines && marginLine == true }

    /// Where the margin line sits on a page, in page points.
    public static func marginX(pageWidth: Double) -> Double { (pageWidth * 0.2).rounded() }

    public static let `default` = PaperStyle(color: .white, pattern: .dots, spacing: .medium)

    /// The sheet color actually shown, sRGB "#RRGGBBAA".
    public var backgroundHex: String { customColor ?? color.hex }

    /// Dark sheets render ink in dark appearance (black ink shows as white).
    public var isDark: Bool {
        guard let customColor else { return color.isDark }
        return (PaperStyle.luminance(ofHex: customColor) ?? 1) < 0.45
    }

    /// Relative luminance (0–1) of an sRGB hex color.
    static func luminance(ofHex hex: String) -> Double? {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count >= 6, let value = UInt64(digits.prefix(6), radix: 16) else { return nil }
        func linear(_ channel: UInt64) -> Double {
            let c = Double(channel) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(value >> 16 & 0xFF) + 0.7152 * linear(value >> 8 & 0xFF) + 0.0722 * linear(value & 0xFF)
    }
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
    /// Cornell notes: ruled, with a cue column, a title band and a summary
    /// area. Needs pages; on an endless sheet it shows as plain lines.
    case cornell

    public var id: Self { self }

    public var needsPages: Bool { self == .cornell }
}

/// Where the Cornell layout's dividing lines sit on a page, in page points.
public struct CornellLayout: Equatable, Sendable {
    public var titleBottom: Double
    public var cueRight: Double
    public var summaryTop: Double

    public init(pageSize: Size, spacing: PaperSpacing) {
        titleBottom = spacing.points * 3
        cueRight = (pageSize.width * 0.3).rounded()
        // On a ruled line, so the summary starts where writing would.
        summaryTop = ((pageSize.height * 0.78) / spacing.points).rounded() * spacing.points
    }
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
