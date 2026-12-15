import Foundation
import Observation
import OpenInkCore
import PencilKit
import UIKit

/// State behind the tool bar: the selected tool, each tool's remembered
/// settings, and undo/redo for the canvas it is attached to.
@Observable @MainActor
final class ToolController {
    private(set) var settings: ToolSettings {
        didSet { if settings != oldValue { save() } }
    }
    private(set) var canUndo = false
    private(set) var canRedo = false

    /// Covers (false) or reveals (true) every cover tape of the note (set by the editor).
    @ObservationIgnored var setAllTapes: ((Bool) -> Void)?
    /// Pastes ink copied with the lasso into the middle of the screen (set by the canvas).
    @ObservationIgnored var pasteInk: (() -> Void)?
    @ObservationIgnored weak var canvas: PKCanvasView? {
        didSet { canvas?.isRulerActive = isRulerActive }
    }

    /// PencilKit's ruler: two fingers move and turn it, ink snaps to its edge.
    var isRulerActive = false {
        didSet { canvas?.isRulerActive = isRulerActive }
    }

    /// Where the tool bar sits. Persisted separately from tool settings.
    var layout: ToolbarLayout {
        didSet {
            if layout != oldValue, let data = try? JSONEncoder().encode(layout) {
                UserDefaults.standard.set(data, forKey: Self.layoutKey)
            }
        }
    }

    private static let defaultsKey = "toolSettings"
    private static let layoutKey = "toolbarLayout"

    init() {
        settings = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(ToolSettings.self, from: $0) } ?? ToolSettings()
        let stored = UserDefaults.standard.data(forKey: Self.layoutKey)
            .flatMap { try? JSONDecoder().decode(ToolbarLayout.self, from: $0) } ?? ToolbarLayout()
        // Assigned once, here, so a debug override is never saved. (A second
        // assignment in init would go through the setter and persist it.)
        layout = DebugLaunch.toolbar.map(Self.debugLayout) ?? stored
    }

    private static func debugLayout(_ override: String) -> ToolbarLayout {
        var layout = ToolbarLayout()
        if override == "floatingVertical" {
            layout.placement = .floating
            layout.floatingVertical = true
            layout.floatingCenter = CGPoint(x: 0.9, y: 0.5)
        } else if let placement = ToolbarPlacement(rawValue: override) {
            layout.placement = placement
        }
        return layout
    }

    // MARK: Selection

    var current: ToolKind { settings.current }

    func select(_ tool: ToolKind) {
        guard tool != settings.current else { return }
        settings.previous = settings.current
        settings.current = tool
    }

    func setPenType(_ type: InkTool) { settings.pen.inkType = type }

    func setColor(_ hex: String) {
        switch settings.current {
        case .pen: settings.pen.color = hex
        case .highlighter: settings.highlighter.color = hex
        case .tape: settings.tape.color = hex
        case .eraser, .lasso, .stamp: break
        }
    }

    // MARK: Color slots

    private func updateCurrentInk(_ change: (inout InkToolSettings) -> Void) {
        switch settings.current {
        case .pen: change(&settings.pen)
        case .highlighter: change(&settings.highlighter)
        case .tape: change(&settings.tape)
        case .eraser, .lasso, .stamp: break
        }
    }

    /// Recolors slot `index` and draws with the new color.
    func setSwatch(_ index: Int, to hex: String) {
        updateCurrentInk { ink in
            guard ink.swatches.indices.contains(index) else { return }
            ink.swatches[index] = hex
            ink.color = hex
        }
    }

    /// Appends a slot and selects it. Returns its index, or nil when full.
    @discardableResult
    func addSwatch(_ hex: String) -> Int? {
        var added: Int?
        updateCurrentInk { ink in
            guard ink.swatches.count < InkToolSettings.maxSwatches else { return }
            ink.swatches.append(hex)
            ink.color = hex
            added = ink.swatches.count - 1
        }
        return added
    }

    func removeSwatch(_ index: Int) {
        updateCurrentInk { ink in
            guard ink.swatches.count > 1, ink.swatches.indices.contains(index) else { return }
            ink.swatches.remove(at: index)
        }
    }

    /// Called when the canvas changes, so drawn-with colors become recents.
    func noteColorUsed() {
        updateCurrentInk { ink in ink.noteUsed(ink.color) }
    }

    func setWidthIndex(_ index: Int) {
        switch settings.current {
        case .pen: settings.pen.widthIndex = index
        case .highlighter: settings.highlighter.widthIndex = index
        case .eraser: settings.eraser.widthIndex = index
        case .tape: settings.tape.widthIndex = index
        case .lasso, .stamp: break
        }
    }

    func setEraserMode(_ mode: EraserMode) { settings.eraser.mode = mode }

    func setEraserReturnsToPrevious(_ on: Bool) { settings.eraser.returnsToPrevious = on }

    /// An eraser stroke ended: with "erase once" on, back to the tool used before.
    func eraserStrokeEnded() {
        guard settings.current == .eraser, settings.eraser.returnsToPrevious, settings.previous != .eraser else { return }
        select(settings.previous)
    }

    func setStamp(_ symbol: String) { settings.stamp.symbol = symbol }
    func setStampSize(_ size: Double) { settings.stamp.size = size }

    /// Settings of the selected tool if it inks, for the color/width controls.
    var currentInk: InkToolSettings? {
        switch settings.current {
        case .pen: settings.pen
        case .highlighter: settings.highlighter
        case .tape: settings.tape
        case .eraser, .lasso, .stamp: nil
        }
    }

    var currentWidthIndex: Int {
        switch settings.current {
        case .pen: settings.pen.widthIndex
        case .highlighter: settings.highlighter.widthIndex
        case .eraser: settings.eraser.widthIndex
        case .tape: settings.tape.widthIndex
        case .lasso, .stamp: 0
        }
    }

    var currentWidths: [CGFloat] {
        if settings.current == .eraser { return ToolPalette.eraserWidths(settings.eraser.mode) }
        return currentInk?.widths ?? ToolPalette.widths(for: settings.current, inkType: currentInk?.inkType ?? .pen)
    }

    /// The width the eraser erases with, in canvas points: the selected slot,
    /// within what the pixel eraser (PencilKit's `.fixedWidthBitmap`) takes.
    /// Readable whatever tool is selected.
    var eraserWidth: CGFloat {
        let widths = ToolPalette.eraserWidths(settings.eraser.mode)
        let width = widths[min(max(settings.eraser.widthIndex, 0), widths.count - 1)]
        guard settings.eraser.mode == .pixel else { return width }
        let range = PKEraserTool.EraserType.fixedWidthBitmap.validWidthRange
        // An empty range (0...0) means PencilKit takes no width: keep ours.
        return range.upperBound > 0 ? min(max(width, range.lowerBound), range.upperBound) : width
    }

    /// The selected width in points.
    var currentWidth: CGFloat {
        let widths = currentWidths
        return widths.isEmpty ? 1 : widths[min(max(currentWidthIndex, 0), widths.count - 1)]
    }

    /// Widths a pen or highlighter can take, in points.
    var currentWidthRange: ClosedRange<CGFloat> {
        if settings.current == .tape { return 6...80 }
        let type: PKInk.InkType = settings.current == .highlighter ? .marker : PKInk.InkType(currentInk?.inkType ?? .pen)
        return type.validWidthRange
    }

    // MARK: Width slots (pen and highlighter)

    /// Changes the width of slot `index` and draws with it.
    func setWidth(_ index: Int, to width: CGFloat) {
        let presets = currentWidths
        let range = currentWidthRange
        updateCurrentInk { ink in
            var widths = ink.widths ?? presets
            guard widths.indices.contains(index) else { return }
            widths[index] = min(max(width, range.lowerBound), range.upperBound)
            ink.widths = widths
            ink.widthIndex = index
        }
    }

    /// Appends a width slot and selects it. Returns its index, or nil when full.
    @discardableResult
    func addWidth(_ width: CGFloat) -> Int? {
        let presets = currentWidths
        let range = currentWidthRange
        var added: Int?
        updateCurrentInk { ink in
            var widths = ink.widths ?? presets
            guard widths.count < InkToolSettings.maxWidths else { return }
            widths.append(min(max(width, range.lowerBound), range.upperBound))
            ink.widths = widths
            ink.widthIndex = widths.count - 1
            added = widths.count - 1
        }
        return added
    }

    func removeWidth(_ index: Int) {
        let presets = currentWidths
        updateCurrentInk { ink in
            var widths = ink.widths ?? presets
            guard widths.count > 1, widths.indices.contains(index) else { return }
            widths.remove(at: index)
            ink.widths = widths
            if ink.widthIndex >= index { ink.widthIndex = max(ink.widthIndex - 1, 0) }
        }
    }

    /// The PencilKit tool for the current selection.
    var pkTool: PKTool {
        let widths = currentWidths
        let width = widths.isEmpty ? 1 : widths[min(max(currentWidthIndex, 0), widths.count - 1)]
        switch settings.current {
        case .pen, .highlighter:
            let ink = currentInk!
            let type: PKInk.InkType = settings.current == .highlighter ? .marker : PKInk.InkType(ink.inkType)
            let range = type.validWidthRange
            return PKInkingTool(type, color: UIColor(hexRGBA: ink.color) ?? .black, width: min(max(width, range.lowerBound), range.upperBound))
        case .eraser:
            // Only `.fixedWidthBitmap` takes a width: `.vector` and `.bitmap`
            // have a valid range of 0...0 and ignore it. So the stroke eraser
            // is OpenInk's (`StrokeEraser`), with PencilKit's drawing switched
            // off; the tool only stands in.
            if settings.eraser.mode == .pixel { return PKEraserTool(.fixedWidthBitmap, width: eraserWidth) }
            return PKEraserTool(.vector)
        case .lasso:
            // OpenInk draws the lasso and handles its touches.
            return PKLassoTool()
        case .tape, .stamp:
            // OpenInk handles their touches (PencilKit's drawing is switched off).
            // Not PencilKit's lasso, whose taps would open its Select All menu.
            return PKInkingTool(.monoline, color: .clear, width: 1)
        }
    }

    // MARK: Favorites

    var canAddFavorite: Bool {
        guard let ink = currentInk, settings.favorites.count < ToolSettings.maxFavorites else { return false }
        return !settings.favorites.contains { $0.matches(settings.current, ink, width: currentWidth) }
    }

    func addFavorite() {
        guard canAddFavorite, let ink = currentInk else { return }
        settings.favorites.append(FavoritePen(tool: settings.current, inkType: ink.inkType, color: ink.color,
                                              widthIndex: ink.widthIndex, width: currentWidth))
    }

    func removeFavorite(_ id: UUID) {
        settings.favorites.removeAll { $0.id == id }
    }

    func moveFavorites(fromOffsets source: IndexSet, toOffset destination: Int) {
        settings.favorites.move(fromOffsets: source, toOffset: destination)
    }

    func isCurrent(_ favorite: FavoritePen) -> Bool {
        guard let ink = currentInk else { return false }
        return favorite.matches(settings.current, ink, width: currentWidth)
    }

    func apply(_ favorite: FavoritePen) {
        select(favorite.tool)
        let apply = { (ink: inout InkToolSettings) in
            ink.inkType = favorite.inkType
            ink.color = favorite.color
            ink.widthIndex = favorite.widthIndex
            // The slot with the favorite's width, or one added for it.
            if let width = favorite.width {
                let tool: ToolKind = favorite.tool
                var widths = ink.widths ?? ToolPalette.widths(for: tool, inkType: ink.inkType)
                if let index = widths.firstIndex(where: { abs($0 - width) < 0.01 }) {
                    ink.widthIndex = index
                } else if widths.count < InkToolSettings.maxWidths {
                    widths.append(width)
                    ink.widths = widths
                    ink.widthIndex = widths.count - 1
                }
            }
        }
        switch favorite.tool {
        case .pen: apply(&settings.pen)
        case .highlighter: apply(&settings.highlighter)
        case .tape: apply(&settings.tape)
        case .eraser, .lasso, .stamp: break
        }
    }

    // MARK: Apple Pencil

    /// Where to show the quick palette (squeeze), in canvas view coordinates.
    var paletteLocation: CGPoint?

    /// Runs the action the user chose for double-tap / squeeze in Settings.
    func perform(_ action: UIPencilPreferredAction, at location: CGPoint? = nil) {
        switch action {
        case .switchEraser:
            select(settings.current == .eraser ? settings.previous : .eraser)
        case .switchPrevious:
            select(settings.previous)
        case .showColorPalette, .showInkAttributes, .showContextualPalette:
            paletteLocation = paletteLocation == nil ? location : nil
        default:
            // Shortcuts and "ignore" have no OpenInk equivalent.
            break
        }
    }

    // MARK: Undo

    func undo() {
        canvas?.undoManager?.undo()
        refreshUndoState()
    }

    func redo() {
        canvas?.undoManager?.redo()
        refreshUndoState()
    }

    // MARK: Finger gestures

    struct Feedback: Equatable {
        let id = UUID()
        let text: String
        let symbol: String
    }

    /// Brief on-screen confirmation after a gesture; clears itself.
    private(set) var feedback: Feedback?
    @ObservationIgnored private var feedbackTask: Task<Void, Never>?

    /// Two-finger tap.
    func undoFromGesture() {
        refreshUndoState()
        if canUndo {
            undo()
            show(Feedback(text: String(localized: "실행 취소"), symbol: "arrow.uturn.backward"))
        } else {
            show(Feedback(text: String(localized: "실행 취소할 항목 없음"), symbol: "arrow.uturn.backward"))
        }
    }

    /// Three-finger tap.
    func redoFromGesture() {
        refreshUndoState()
        if canRedo {
            redo()
            show(Feedback(text: String(localized: "다시 실행"), symbol: "arrow.uturn.forward"))
        } else {
            show(Feedback(text: String(localized: "다시 실행할 항목 없음"), symbol: "arrow.uturn.forward"))
        }
    }

    /// A brief on-screen message, like gesture feedback.
    func notify(_ text: String, symbol: String) {
        show(Feedback(text: text, symbol: symbol))
    }

    private func show(_ new: Feedback) {
        feedback = new
        feedbackTask?.cancel()
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.feedback = nil
        }
    }

    func refreshUndoState() {
        canUndo = canvas?.undoManager?.canUndo ?? false
        canRedo = canvas?.undoManager?.canRedo ?? false
    }

    private func save() {
        #if DEBUG
        // Debug launches (sample library, debug scenes) change tools freely; the user's settings stay as they were.
        if DebugLaunch.sampleLibrary || DebugLaunch.ui != nil { return }
        #endif
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
