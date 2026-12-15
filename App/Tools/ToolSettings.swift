import Foundation
import OpenInkCore
import PencilKit

enum ToolKind: String, Codable, CaseIterable, Identifiable {
    case pen, highlighter, eraser, lasso, tape, stamp

    var id: Self { self }

    var label: String {
        switch self {
        case .pen: String(localized: "펜")
        case .highlighter: String(localized: "형광펜")
        case .eraser: String(localized: "지우개")
        case .lasso: String(localized: "올가미")
        case .tape: String(localized: "가림 테이프")
        case .stamp: String(localized: "스탬프")
        }
    }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        case .lasso: "lasso"
        case .tape: "bandage"
        case .stamp: "hand.thumbsup"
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
        case .stroke: String(localized: "획 지우개")
        case .pixel: String(localized: "부분 지우개")
        }
    }
}

/// Settings each inking tool remembers on its own.
struct InkToolSettings: Codable, Equatable {
    var inkType: InkTool
    /// sRGB hex, "#RRGGBBAA".
    var color: String
    /// Index into the tool's widths.
    var widthIndex: Int
    /// The user's width slots in points; nil until edited (then the presets for the ink apply).
    var widths: [CGFloat]?
    /// The user's color slots shown in the bar.
    var swatches: [String]
    /// Colors recently drawn with, newest first.
    var recent: [String] = []

    static let maxSwatches = 8
    static let maxWidths = 6
    static let maxRecent = 10

    init(inkType: InkTool, color: String, widthIndex: Int, swatches: [String]) {
        self.inkType = inkType
        self.color = color
        self.widthIndex = widthIndex
        self.swatches = swatches
    }

    private enum CodingKeys: String, CodingKey { case inkType, color, widthIndex, widths, swatches, recent }

    // Older settings have no swatches or recents; default them per tool.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inkType = try c.decode(InkTool.self, forKey: .inkType)
        color = try c.decode(String.self, forKey: .color)
        widthIndex = try c.decode(Int.self, forKey: .widthIndex)
        widths = try c.decodeIfPresent([CGFloat].self, forKey: .widths)
        let defaults = inkType == .marker ? ToolPalette.highlighterDefaults : ToolPalette.penDefaults
        swatches = try c.decodeIfPresent([String].self, forKey: .swatches) ?? defaults
        recent = try c.decodeIfPresent([String].self, forKey: .recent) ?? []
    }

    /// Moves `hex` to the front of the recent colors.
    mutating func noteUsed(_ hex: String) {
        guard recent.first != hex else { return }
        recent.removeAll { $0 == hex }
        recent.insert(hex, at: 0)
        if recent.count > Self.maxRecent { recent.removeLast(recent.count - Self.maxRecent) }
    }
}

struct EraserSettings: Codable, Equatable {
    var mode: EraserMode
    var widthIndex: Int
    /// After one eraser stroke, go back to the tool used before it.
    var returnsToPrevious = false

    init(mode: EraserMode, widthIndex: Int, returnsToPrevious: Bool = false) {
        self.mode = mode
        self.widthIndex = widthIndex
        self.returnsToPrevious = returnsToPrevious
    }

    private enum CodingKeys: String, CodingKey { case mode, widthIndex, returnsToPrevious }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decode(EraserMode.self, forKey: .mode)
        widthIndex = try c.decode(Int.self, forKey: .widthIndex)
        returnsToPrevious = try c.decodeIfPresent(Bool.self, forKey: .returnsToPrevious) ?? false
    }
}

struct StampToolSettings: Codable, Equatable {
    var symbol: String = StampContent.symbols[0]
    var size: Double = StampContent.sizes[1]
}

/// A saved pen or highlighter setup, one tap away in the tool bar.
struct FavoritePen: Codable, Equatable, Identifiable {
    var id = UUID()
    var tool: ToolKind
    var inkType: InkTool
    var color: String
    var widthIndex: Int
    /// The width in points (width slots can be edited, so the index alone may drift).
    var width: CGFloat?

    func matches(_ tool: ToolKind, _ ink: InkToolSettings, width current: CGFloat) -> Bool {
        self.tool == tool && inkType == ink.inkType && color == ink.color
            && (width.map { abs($0 - current) < 0.01 } ?? (widthIndex == ink.widthIndex))
    }
}

/// Everything the tool bar remembers between notes and launches.
struct ToolSettings: Codable, Equatable {
    var current: ToolKind = .pen
    /// Tool to return to for "switch to previous" and eraser toggles.
    var previous: ToolKind = .eraser
    var pen = InkToolSettings(inkType: .pen, color: ToolPalette.penDefaults[0], widthIndex: 1, swatches: ToolPalette.penDefaults)
    var highlighter = InkToolSettings(inkType: .marker, color: ToolPalette.highlighterDefaults[0], widthIndex: 1, swatches: ToolPalette.highlighterDefaults)
    /// Cover tape (decision 0023): colors and widths like an ink tool.
    var tape = InkToolSettings(inkType: .marker, color: TapeContent.colors[0], widthIndex: 1, swatches: TapeContent.colors)
    var eraser = EraserSettings(mode: .stroke, widthIndex: 1)
    /// Stamps (decision 0024): the one placed next and its size.
    var stamp = StampToolSettings()
    var favorites: [FavoritePen] = []

    static let maxFavorites = 8

    init() {}

    private enum CodingKeys: String, CodingKey { case current, previous, pen, highlighter, tape, eraser, stamp, favorites }

    // Every field is optional on decode, so settings saved by older builds
    // keep what they have and get defaults for the rest.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ToolSettings()
        current = try c.decodeIfPresent(ToolKind.self, forKey: .current) ?? defaults.current
        previous = try c.decodeIfPresent(ToolKind.self, forKey: .previous) ?? defaults.previous
        pen = try c.decodeIfPresent(InkToolSettings.self, forKey: .pen) ?? defaults.pen
        highlighter = try c.decodeIfPresent(InkToolSettings.self, forKey: .highlighter) ?? defaults.highlighter
        tape = try c.decodeIfPresent(InkToolSettings.self, forKey: .tape) ?? defaults.tape
        eraser = try c.decodeIfPresent(EraserSettings.self, forKey: .eraser) ?? defaults.eraser
        stamp = (try? c.decodeIfPresent(StampToolSettings.self, forKey: .stamp)) ?? defaults.stamp
        favorites = try c.decodeIfPresent([FavoritePen].self, forKey: .favorites) ?? []
    }
}

/// Where the tool bar sits in the editor.
enum ToolbarPlacement: String, Codable, CaseIterable, Identifiable {
    case top, bottom, leading, trailing, floating

    var id: Self { self }

    var label: String {
        switch self {
        case .top: String(localized: "위쪽")
        case .bottom: String(localized: "아래쪽")
        case .leading: String(localized: "왼쪽")
        case .trailing: String(localized: "오른쪽")
        case .floating: String(localized: "플로팅")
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

/// Things the tool bar can show, in an order the user picks.
enum ToolbarItemKind: String, Codable, CaseIterable, Identifiable {
    case undo, redo, pen, highlighter, tape, stamp, eraser, lasso, ruler, favorites

    var id: Self { self }

    var label: String {
        switch self {
        case .undo: String(localized: "실행 취소")
        case .redo: String(localized: "다시 실행")
        case .pen: ToolKind.pen.label
        case .highlighter: ToolKind.highlighter.label
        case .eraser: ToolKind.eraser.label
        case .lasso: ToolKind.lasso.label
        case .tape: ToolKind.tape.label
        case .stamp: ToolKind.stamp.label
        case .ruler: String(localized: "자")
        case .favorites: String(localized: "즐겨찾기 펜")
        }
    }

    var symbol: String {
        switch self {
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .pen: ToolKind.pen.symbol
        case .highlighter: ToolKind.highlighter.symbol
        case .eraser: ToolKind.eraser.symbol
        case .lasso: ToolKind.lasso.symbol
        case .tape: ToolKind.tape.symbol
        case .stamp: ToolKind.stamp.symbol
        case .ruler: "ruler"
        case .favorites: "star"
        }
    }

    var tool: ToolKind? {
        switch self {
        case .pen: .pen
        case .highlighter: .highlighter
        case .eraser: .eraser
        case .lasso: .lasso
        case .tape: .tape
        case .stamp: .stamp
        default: nil
        }
    }

    /// The pen can't be hidden: something has to write.
    var canHide: Bool { self != .pen }

    /// Items of different groups get a separator between them.
    var group: Int {
        switch self {
        case .undo, .redo: 0
        case .pen, .highlighter, .tape, .stamp, .eraser, .lasso, .ruler: 1
        case .favorites: 2
        }
    }
}

struct ToolbarLayout: Codable, Equatable {
    var placement: ToolbarPlacement = .top
    /// Every item, in the order shown; items added in later versions go last.
    var order: [ToolbarItemKind] = ToolbarItemKind.allCases {
        didSet { order = Self.normalized(order) }
    }
    var hidden: Set<ToolbarItemKind> = []

    var visibleItems: [ToolbarItemKind] { order.filter { !hidden.contains($0) || !$0.canHide } }

    static func normalized(_ order: [ToolbarItemKind]) -> [ToolbarItemKind] {
        var seen: Set<ToolbarItemKind> = []
        let known = order.filter { seen.insert($0).inserted }
        return known + ToolbarItemKind.allCases.filter { !seen.contains($0) }
    }
    /// Center of the floating bar as a fraction of the editor size, so it
    /// keeps a sensible spot across rotation and window sizes.
    var floatingCenter = CGPoint(x: 0.5, y: 0.85)
    /// The floating bar can stand upright too.
    var floatingVertical = false

    init() {}

    private enum CodingKeys: String, CodingKey { case placement, floatingCenter, floatingVertical, order, hidden }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        placement = try c.decodeIfPresent(ToolbarPlacement.self, forKey: .placement) ?? .top
        floatingCenter = try c.decodeIfPresent(CGPoint.self, forKey: .floatingCenter) ?? CGPoint(x: 0.5, y: 0.85)
        floatingVertical = try c.decodeIfPresent(Bool.self, forKey: .floatingVertical) ?? false
        // Unknown item names (from a newer build) are skipped, not fatal.
        let names = try c.decodeIfPresent([String].self, forKey: .order) ?? []
        order = Self.normalized(names.compactMap(ToolbarItemKind.init(rawValue:)))
        hidden = Set((try c.decodeIfPresent([String].self, forKey: .hidden) ?? []).compactMap(ToolbarItemKind.init(rawValue:)))
    }
}

enum ToolPalette {
    /// Starting color slots; the user can edit, add and remove them.
    static let penDefaults = ["#1C1C1EFF", "#1E5AD6FF", "#D7263DFF"]
    static let highlighterDefaults = ["#FFE066FF", "#8CE99AFF", "#FFA8C5FF"]

    /// Three width presets (thin, medium, thick) per tool, in points.
    static func widths(for tool: ToolKind, inkType: InkTool = .pen) -> [CGFloat] {
        let presets: [CGFloat]
        switch tool {
        case .pen: presets = inkType == .pencil ? [2, 4, 8] : [1.5, 3, 6]
        case .highlighter: presets = [10, 18, 30]
        case .eraser: presets = eraserWidths(.stroke)
        case .lasso, .stamp: presets = []
        case .tape: presets = [14, 24, 36]
        }
        guard tool == .pen || tool == .highlighter else { return presets }
        let range = PKInk.InkType(inkType).validWidthRange
        return presets.map { min(max($0, range.lowerBound), range.upperBound) }
    }

    /// The eraser's three widths (thin, medium, thick), in points. The pixel
    /// eraser is PencilKit's `.fixedWidthBitmap`, which takes 16.4...80.4 on
    /// iPadOS 26, so its slots are spread over that range; the stroke eraser
    /// is OpenInk's own and takes any width.
    static func eraserWidths(_ mode: EraserMode) -> [CGFloat] {
        switch mode {
        case .stroke: [8, 20, 40]
        case .pixel: [18, 36, 72]
        }
    }

    static let penTypes: [InkTool] = [.pen, .fountainPen, .pencil, .monoline]
}

extension InkTool {
    var penLabel: String {
        switch self {
        case .pen: String(localized: "볼펜")
        case .fountainPen: String(localized: "만년필")
        case .pencil: String(localized: "연필")
        case .monoline: String(localized: "모노라인")
        case .marker: String(localized: "형광펜")
        case .watercolor: String(localized: "수채화")
        case .crayon: String(localized: "크레용")
        }
    }
}
