import Foundation
import OpenInkCore
import PencilKit

enum ToolKind: String, Codable, CaseIterable, Identifiable {
    case pen, highlighter, eraser, lasso

    var id: Self { self }

    var label: String {
        switch self {
        case .pen: "펜"
        case .highlighter: "형광펜"
        case .eraser: "지우개"
        case .lasso: "올가미"
        }
    }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        case .lasso: "lasso"
        }
    }
}

enum EraserMode: String, Codable, CaseIterable, Identifiable {
    /// Removes whole strokes it touches.
    case stroke
    /// Erases only the area it passes over.
    case pixel

    var id: Self { self }

    var label: String {
        switch self {
        case .stroke: "획 지우개"
        case .pixel: "부분 지우개"
        }
    }
}

/// Settings each inking tool remembers on its own.
struct InkToolSettings: Codable, Equatable {
    var inkType: InkTool
    /// sRGB hex, "#RRGGBBAA".
    var color: String
    /// Index into the tool's width presets.
    var widthIndex: Int
}

struct EraserSettings: Codable, Equatable {
    var mode: EraserMode
    var widthIndex: Int
}

/// Everything the tool bar remembers between notes and launches.
struct ToolSettings: Codable, Equatable {
    var current: ToolKind = .pen
    /// Tool to return to for "switch to previous" and eraser toggles.
    var previous: ToolKind = .eraser
    var pen = InkToolSettings(inkType: .pen, color: ToolPalette.pen[0], widthIndex: 1)
    var highlighter = InkToolSettings(inkType: .marker, color: ToolPalette.highlighter[0], widthIndex: 1)
    var eraser = EraserSettings(mode: .stroke, widthIndex: 1)
}

/// Where the tool bar sits in the editor.
enum ToolbarPlacement: String, Codable, CaseIterable, Identifiable {
    case top, bottom, leading, trailing, floating

    var id: Self { self }

    var label: String {
        switch self {
        case .top: "위쪽"
        case .bottom: "아래쪽"
        case .leading: "왼쪽"
        case .trailing: "오른쪽"
        case .floating: "플로팅"
        }
    }

    var symbol: String {
        switch self {
        case .top: "rectangle.tophalf.inset.filled"
        case .bottom: "rectangle.bottomhalf.inset.filled"
        case .leading: "rectangle.lefthalf.inset.filled"
        case .trailing: "rectangle.righthalf.inset.filled"
        case .floating: "rectangle.inset.filled.on.rectangle"
        }
    }

    var isVertical: Bool { self == .leading || self == .trailing }
}

struct ToolbarLayout: Codable, Equatable {
    var placement: ToolbarPlacement = .top
    /// Center of the floating bar as a fraction of the editor size, so it
    /// keeps a sensible spot across rotation and window sizes.
    var floatingCenter = CGPoint(x: 0.5, y: 0.85)
}

enum ToolPalette {
    static let pen = ["#1C1C1EFF", "#1E5AD6FF", "#D7263DFF", "#1E8E3EFF", "#8E44ADFF"]
    static let highlighter = ["#FFE066FF", "#8CE99AFF", "#FFA8C5FF", "#74C0FCFF", "#FFC078FF"]

    /// Three width presets (thin, medium, thick) per tool, in points.
    static func widths(for tool: ToolKind, inkType: InkTool = .pen) -> [CGFloat] {
        let presets: [CGFloat]
        switch tool {
        case .pen: presets = inkType == .pencil ? [2, 4, 8] : [1.5, 3, 6]
        case .highlighter: presets = [10, 18, 30]
        case .eraser: presets = [8, 20, 40]
        case .lasso: presets = []
        }
        guard tool == .pen || tool == .highlighter else { return presets }
        let range = PKInk.InkType(inkType).validWidthRange
        return presets.map { min(max($0, range.lowerBound), range.upperBound) }
    }

    static let penTypes: [InkTool] = [.pen, .fountainPen, .pencil, .monoline]
}

extension InkTool {
    var penLabel: String {
        switch self {
        case .pen: "볼펜"
        case .fountainPen: "만년필"
        case .pencil: "연필"
        case .monoline: "모노라인"
        case .marker: "형광펜"
        case .watercolor: "수채화"
        case .crayon: "크레용"
        }
    }
}
