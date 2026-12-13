import OpenInkCore
import PencilKit
import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// OpenInk's lasso. PencilKit's own lasso can't be resized and doesn't tell
/// the app what it selected, so the lasso tool is handled here: draw around
/// ink with the pencil (or a finger when finger drawing is on), and the
/// selection shows at once as a dashed box with a handle at its bottom-right
/// corner. Drag inside the box (finger or pencil) to move it, drag the handle
/// to resize it (proportions kept), tap it for copy, duplicate and delete.
/// Pictures, text boxes and tables in a lasso selection.
struct LassoObjects: Equatable {
    var images: Set<BlockID> = []
    var texts: Set<BlockID> = []
    var tables: Set<BlockID> = []
    var maths: Set<BlockID> = []
    var items: Set<BlockID> = []
    var tapes: Set<BlockID> = []
    var isEmpty: Bool { images.isEmpty && texts.isEmpty && tables.isEmpty && maths.isEmpty && items.isEmpty && tapes.isEmpty }
}

enum LassoObjectKind { case image, text, table, math, item, tape }

@MainActor
final class LassoController {
    weak var canvas: PKCanvasView?
    weak var view: LassoView?
    /// Replaces the canvas drawing as one undoable step.
    var commit: (_ drawing: PKDrawing, _ previous: PKDrawing) -> Void = { _, _ in }
    /// The note's pictures, text boxes and tables, with their frames (canvas points).
    var objectFrames: () -> [(kind: LassoObjectKind, id: BlockID, frame: CGRect)] = { [] }
    /// Shows objects moved by a transform while dragging (nil puts them back).
    var previewObjects: (LassoObjects, CGAffineTransform?) -> Void = { _, _ in }
    /// Moves or resizes objects in the note (registered in the same undo step as the ink).
    var transformObjects: (LassoObjects, CGAffineTransform) -> Void = { _, _ in }
    var deleteObjects: (LassoObjects) -> Void = { _ in }
    /// The pen's color slots (then recent colors) and its width slots per pen type, for Style.
    var penSwatches: () -> [String] = { ToolPalette.penDefaults }
    var penWidths: (InkTool) -> [CGFloat] = { ToolPalette.widths(for: .pen, inkType: $0) }
    /// How an ink color looks on this paper.
    var displayColor: (String) -> UIColor = { UIColor(hexRGBA: $0) ?? .black }

    /// Selected pictures, text boxes and tables.
    private(set) var objects = LassoObjects()

    /// Indices of the selected strokes in the canvas drawing.
    private(set) var selection: [Int] = []
    /// The drawing before the selected strokes were lifted off for a drag.
    private var lifted: PKDrawing?
    /// Set while the lasso itself changes the canvas drawing.
    private(set) var isChangingCanvas = false

    /// The canvas drawing shouldn't be reported to the note: the selection
    /// is lifted off for a drag, or the lasso is putting it back.
    var holdsChanges: Bool { lifted != nil || isChangingCanvas }

    var hasSelection: Bool { !selection.isEmpty || !objects.isEmpty }

    func attach(to view: LassoView) {
        self.view = view
        view.onLasso = { [weak self] points in self?.select(inside: points) }
        view.onClear = { [weak self] in self?.clear() }
        view.onLift = { [weak self] in self?.lift() }
        view.onDrop = { [weak self] transform in self?.drop(transform) }
        view.onDragChanged = { [weak self] transform in
            guard let self, !self.objects.isEmpty else { return }
            self.previewObjects(self.objects, transform)
        }
        view.onCancelDrag = { [weak self] in self?.cancelDrag() }
        view.onCopy = { [weak self] in self?.copy() }
        view.onCut = { [weak self] in
            self?.copy()
            self?.delete()
        }
        view.onDuplicate = { [weak self] in self?.duplicate() }
        view.onDelete = { [weak self] in self?.delete() }
        view.onStyle = { [weak self] anchor in self?.showStyle(from: anchor) }
        view.onText = { [weak self] anchor in self?.showText(from: anchor) }
        view.onPaste = { [weak self] point in self?.paste(at: point) }
    }

    func clear() {
        if lifted != nil { cancelDrag() }
        selection = []
        objects = LassoObjects()
        view?.showSelection(nil)
    }

    /// The note's objects changed (moved by the lasso, undo, …): the box follows.
    func objectsChanged() {
        guard !objects.isEmpty, lifted == nil else { return }
        let existing = Set(objectFrames().map(\.id))
        objects.images.formIntersection(existing)
        objects.texts.formIntersection(existing)
        objects.tables.formIntersection(existing)
        objects.maths.formIntersection(existing)
        objects.items.formIntersection(existing)
        objects.tapes.formIntersection(existing)
        view?.settle(at: bounds())
    }

    /// Tells the view what the selection allows, then shows its box.
    private func showBox() {
        view?.allowsRotation = objects.isEmpty && !selection.isEmpty
        view?.allowsCopy = objects.isEmpty && !selection.isEmpty
        view?.allowsStyle = InkRestyle.style(of: selectedStrokes) != nil
        view?.allowsText = !selection.isEmpty
        view?.showSelection(bounds())
    }

    // MARK: Selecting

    /// Selects the strokes mostly inside the lasso (canvas points), and the
    /// pictures, text boxes and tables whose middle is inside it.
    private func select(inside points: [CGPoint]) {
        guard let canvas, points.count > 2 else { return clear() }
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        let lassoBounds = path.boundingBox
        var picked: [Int] = []
        for (index, stroke) in canvas.drawing.strokes.enumerated() where stroke.renderBounds.intersects(lassoBounds) {
            let samples = stroke.path.interpolatedPoints(by: .distance(4)).map { $0.location.applying(stroke.transform) }
            guard !samples.isEmpty else { continue }
            let inside = samples.filter { path.contains($0) }.count
            if inside * 10 >= samples.count * 6 { picked.append(index) }
        }
        selection = picked
        var found = LassoObjects()
        for object in objectFrames() where path.contains(CGPoint(x: object.frame.midX, y: object.frame.midY)) {
            switch object.kind {
            case .image: found.images.insert(object.id)
            case .text: found.texts.insert(object.id)
            case .table: found.tables.insert(object.id)
            case .math: found.maths.insert(object.id)
            case .item: found.items.insert(object.id)
            case .tape: found.tapes.insert(object.id)
            }
        }
        objects = found
        showBox()
    }

    /// The selected ink's bounds (canvas points).
    private func inkBounds() -> CGRect? {
        guard let canvas, !selection.isEmpty else { return nil }
        let strokes = canvas.drawing.strokes
        let rect = selection.filter { strokes.indices.contains($0) }
            .map { strokes[$0].renderBounds }
            .reduce(CGRect.null) { $0.union($1) }
        return rect.isNull ? nil : rect
    }

    /// Everything selected, ink and objects (canvas points).
    private func bounds() -> CGRect? {
        var rect = inkBounds() ?? .null
        if !objects.isEmpty {
            for object in objectFrames() {
                let picked = switch object.kind {
                case .image: objects.images.contains(object.id)
                case .text: objects.texts.contains(object.id)
                case .table: objects.tables.contains(object.id)
                case .math: objects.maths.contains(object.id)
                case .item: objects.items.contains(object.id)
                case .tape: objects.tapes.contains(object.id)
                }
                if picked { rect = rect.union(object.frame) }
            }
        }
        return rect.isNull ? nil : rect
    }

    private var selectedStrokes: [PKStroke] {
        guard let canvas else { return [] }
        let strokes = canvas.drawing.strokes
        return selection.filter { strokes.indices.contains($0) }.map { strokes[$0] }
    }

    // MARK: Moving and resizing

    /// Takes the selected strokes off the canvas while a preview image
    /// follows the drag; returns that image and the area it shows. (Objects
    /// follow the drag in their own layers.)
    private func lift() -> (image: UIImage, rect: CGRect)? {
        guard let canvas, let rect = inkBounds(), lifted == nil else { return nil }
        let before = canvas.drawing
        let scale = min(canvas.zoomScale * (canvas.window?.screen.scale ?? 2), 4)
        var image = UIImage()
        #if DEBUG
        var mark = CACurrentMediaTime()
        #endif
        canvas.traitCollection.performAsCurrent {
            image = PKDrawing(strokes: selectedStrokes).image(from: rect, scale: scale)
        }
        #if DEBUG
        debugTimes["lift image \(Int(rect.width * scale))x\(Int(rect.height * scale))"] = CACurrentMediaTime() - mark
        mark = CACurrentMediaTime()
        #endif
        lifted = before
        let without = Self.editing(before, at: selection) { _ in nil }
        #if DEBUG
        debugTimes["lift remove"] = CACurrentMediaTime() - mark
        mark = CACurrentMediaTime()
        #endif
        canvas.drawing = without
        #if DEBUG
        debugTimes["lift set drawing"] = CACurrentMediaTime() - mark
        #endif
        // The picture shows once the canvas has drawn the strokes away, so
        // they're never on screen twice (bold) for a frame.
        whenRendered { [weak self] in self?.view?.revealPreview() }
        return (image, rect)
    }

    /// Runs `action` once PencilKit has drawn the latest drawing (it draws
    /// asynchronously, a few frames after the drawing is set).
    private func whenRendered(_ action: @escaping () -> Void) {
        afterRender = action
        // In case no rendering pass comes (nothing visible changed).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.canvasDidRender(byCanvas: false) }
    }

    private var afterRender: (() -> Void)?

    /// Called by the canvas delegate when PencilKit finished drawing.
    func canvasDidRender(byCanvas: Bool = true) {
        #if DEBUG
        if byCanvas, let probe = renderProbe {
            renderProbe = nil
            probe()
        }
        #endif
        let action = afterRender
        afterRender = nil
        action?()
    }

    /// Puts the strokes back moved/resized by `transform` (canvas points), as one undo step.
    private func drop(_ transform: CGAffineTransform) {
        guard let canvas else { return }
        if let before = lifted {
            let after = Self.editing(before, at: selection) { Self.transformed($0, by: transform) }
            // Straight from the lifted drawing to the moved one (one undoable step);
            // going back to `before` first made the strokes jump for a frame.
            lifted = nil
            #if DEBUG
            let mark = CACurrentMediaTime()
            #endif
            if transform.isIdentity {
                isChangingCanvas = true
                canvas.drawing = before
                isChangingCanvas = false
            } else {
                commit(after, before)
            }
            #if DEBUG
            debugTimes["drop commit"] = CACurrentMediaTime() - mark
            #endif
        }
        // Objects: in the same touch, so the same undo step. Their layers show
        // the new places when the note updates them.
        if !objects.isEmpty {
            if transform.isIdentity { previewObjects(objects, nil) } else { transformObjects(objects, transform) }
        }
        // The picture stays in place until the canvas has drawn the strokes there.
        view?.settle(at: bounds())
        whenRendered { [weak self] in self?.view?.clearPreview() }
    }

    private func cancelDrag() {
        if !objects.isEmpty { previewObjects(objects, nil) }
        guard let canvas, let before = lifted else { return view?.settle(at: bounds()) ?? () }
        isChangingCanvas = true
        canvas.drawing = before
        isChangingCanvas = false
        lifted = nil
        view?.settle(at: bounds())
        whenRendered { [weak self] in self?.view?.clearPreview() }
    }

    /// `drawing` with each stroke at `indices` changed, or removed where
    /// `change` gives nil. `PKDrawing.strokes` copies every stroke each time
    /// it's read or written, so it's read and written once here: editing it
    /// stroke by stroke took seconds for a lasso of a thousand strokes.
    static func editing(_ drawing: PKDrawing, at indices: [Int], _ change: (PKStroke) -> PKStroke?) -> PKDrawing {
        let picked = Set(indices)
        var strokes: [PKStroke] = []
        let all = drawing.strokes
        strokes.reserveCapacity(all.count)
        for (index, stroke) in all.enumerated() {
            if picked.contains(index) {
                if let changed = change(stroke) { strokes.append(changed) }
            } else {
                strokes.append(stroke)
            }
        }
        var result = drawing
        result.strokes = strokes
        return result
    }

    /// A new stroke rather than a copy with a new transform: the canvas skips
    /// redrawing a stroke it has already drawn.
    static func transformed(_ stroke: PKStroke, by transform: CGAffineTransform) -> PKStroke {
        PKStroke(ink: stroke.ink, path: stroke.path, transform: stroke.transform.concatenating(transform),
                 mask: stroke.mask, randomSeed: stroke.randomSeed)
    }

    #if DEBUG
    var debugTimes: [String: CFTimeInterval] = [:]

    /// `-debugUI lassoBench` (with a `-debugStress` note): lassoes what's on
    /// screen, drags it through the box like a finger, and logs how long each
    /// step blocks the main thread and how long PencilKit takes to draw it.
    func debugBench() async {
        guard let canvas, let view else { return }
        let total = canvas.drawing.strokes.count
        var mark = CACurrentMediaTime()
        debugSelectVisible()
        let selectTime = CACurrentMediaTime() - mark
        guard let rect = bounds() else { return print("[OpenInk] lasso bench: nothing selected") }
        let start = CGPoint(x: (rect.midX * canvas.zoomScale) - canvas.contentOffset.x,
                            y: (rect.midY * canvas.zoomScale) - canvas.contentOffset.y)
        debugTimes = [:]
        view.began(at: start)
        mark = CACurrentMediaTime()
        view.moved(to: CGPoint(x: start.x + 10, y: start.y))
        let liftTime = CACurrentMediaTime() - mark
        var rendered = false
        let renderStart = CACurrentMediaTime()
        whenRenderedProbe { rendered = true }
        while !rendered, CACurrentMediaTime() - renderStart < 10 { try? await Task.sleep(for: .milliseconds(4)) }
        let liftRender = CACurrentMediaTime() - renderStart
        var moves: [CFTimeInterval] = []
        for step in 1...30 {
            mark = CACurrentMediaTime()
            view.moved(to: CGPoint(x: start.x + 10 + CGFloat(step) * 4, y: start.y + CGFloat(step) * 2))
            moves.append(CACurrentMediaTime() - mark)
            try? await Task.sleep(for: .milliseconds(16))
        }
        mark = CACurrentMediaTime()
        view.ended()
        let dropTime = CACurrentMediaTime() - mark
        rendered = false
        let dropStart = CACurrentMediaTime()
        whenRenderedProbe { rendered = true }
        while !rendered, CACurrentMediaTime() - dropStart < 10 { try? await Task.sleep(for: .milliseconds(4)) }
        let dropRender = CACurrentMediaTime() - dropStart
        func ms(_ t: CFTimeInterval) -> String { String(format: "%.0f ms", t * 1000) }
        print("[OpenInk] lasso bench: \(selection.count) of \(total) strokes, select \(ms(selectTime))")
        print("[OpenInk] lasso bench: lift (main thread) \(ms(liftTime)) = \(debugTimes.sorted { $0.key < $1.key }.map { "\($0.key) \(ms($0.value))" }.joined(separator: ", "))")
        print("[OpenInk] lasso bench: lift → strokes drawn away \(ms(liftRender))")
        print("[OpenInk] lasso bench: move per frame max \(ms(moves.max() ?? 0)), avg \(ms(moves.reduce(0, +) / Double(moves.count)))")
        print("[OpenInk] lasso bench: drop (main thread) \(ms(dropTime)), drop → strokes drawn \(ms(dropRender))")
        canvas.undoManager?.undo()
    }

    /// Like `whenRendered`, without the 0.3 s fallback (to time PencilKit itself).
    private func whenRenderedProbe(_ action: @escaping () -> Void) {
        renderProbe = action
    }

    private var renderProbe: (() -> Void)?

    /// `-debugUI lasso`: lassoes the first strokes of the note,
    /// moves and enlarges them, then undoes; logs `lasso PASS/FAIL`.
    func debugRun() {
        guard let canvas else { return }
        // Around the first few strokes.
        let area = canvas.drawing.strokes.prefix(5).map(\.renderBounds).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -20, dy: -20)
        guard !area.isNull else { return print("[OpenInk] lasso FAIL: no ink") }
        select(inside: [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
                        CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: area.minX, y: area.maxY)])
        guard let before = bounds() else { return print("[OpenInk] lasso FAIL: nothing selected") }
        let count = canvas.drawing.strokes.count, picked = selection.count
        let image = lift()
        let liftedCount = canvas.drawing.strokes.count
        let move = CGAffineTransform(translationX: -before.minX, y: -before.minY)
            .concatenating(CGAffineTransform(scaleX: 1.5, y: 1.5))
            .concatenating(CGAffineTransform(translationX: before.minX + 120, y: before.minY + 80))
        drop(move)
        let after = bounds() ?? .null
        let stillSelected = selection.count
        canvas.undoManager?.undo()
        let undone = canvas.drawing.strokes.count == count
            && canvas.drawing.strokes.map(\.renderBounds).reduce(CGRect.null) { $0.union($1) }.contains(before.insetBy(dx: 1, dy: 1))
        canvas.undoManager?.redo()
        let ok = picked > 0 && image != nil && liftedCount == count - picked && abs(after.width - before.width * 1.5) < 4
            && abs(after.minX - (before.minX + 120)) < 4 && stillSelected == picked && undone && canvas.drawing.strokes.count == count
        print("[OpenInk] lasso \(ok ? "PASS" : "FAIL"): \(picked)/\(count) strokes, lifted leaves \(liftedCount), box \(before.integral) → \(after.integral), undo \(undone)")
        // Select the moved strokes again to show the box (undo/redo cleared it).
        let moved = after.insetBy(dx: -10, dy: -10)
        select(inside: [CGPoint(x: moved.minX, y: moved.minY), CGPoint(x: moved.maxX, y: moved.minY),
                        CGPoint(x: moved.maxX, y: moved.maxY), CGPoint(x: moved.minX, y: moved.maxY)])
    }

    /// `-debugUI lassoObjects`: lassoes everything on screen (ink, a picture,
    /// a text box), moves it, checks the objects moved with the ink and that one
    /// undo puts all back; then turns the first strokes 30°. Logs `lasso objects PASS/FAIL`.
    func debugSelectVisible() {
        guard let canvas else { return }
        let v = CGRect(x: canvas.contentOffset.x / canvas.zoomScale, y: canvas.contentOffset.y / canvas.zoomScale,
                       width: canvas.bounds.width / canvas.zoomScale, height: canvas.bounds.height / canvas.zoomScale).insetBy(dx: 80, dy: 80)
        select(inside: [CGPoint(x: v.minX, y: v.minY), CGPoint(x: v.maxX, y: v.minY), CGPoint(x: v.maxX, y: v.maxY), CGPoint(x: v.minX, y: v.maxY)])
    }

    /// Lassoes a rectangle (canvas points) and returns the selected strokes.
    func debugSelect(_ rect: CGRect) -> [PKStroke] {
        select(inside: [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                        CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)])
        return selectedStrokes
    }

    /// `-debugUI lassoStyle`: lassoes what's on screen, makes it a red
    /// fountain pen 6 pt wide, checks it, undoes, then opens Style.
    func debugRunStyle() {
        guard let canvas else { return }
        debugSelectVisible()
        let before = canvas.drawing
        let count = selection.count
        restyle(type: .fountainPen)
        restyle(color: "#D7263DFF")
        restyle(width: 6)
        let changed = selectedStrokes.filter(InkRestyle.canRestyle)
        let typed = changed.allSatisfy { $0.ink.inkType == .fountainPen }
        let colored = changed.allSatisfy { $0.ink.color.hexRGBA == "#D7263DFF" }
        let widths = changed.map(InkRestyle.width(of:))
        let wide = widths.allSatisfy { abs($0 - 6) < 0.6 }
        for _ in 0..<3 { canvas.undoManager?.undo() }
        let undone = canvas.drawing == before
        print("[OpenInk] lasso style \(count > 0 && typed && colored && wide && undone ? "PASS" : "FAIL"): \(count) strokes, type \(typed), color \(colored), widths \(widths.prefix(4).map { String(format: "%.2f", $0) }), undo \(undone)")
        debugSelectVisible()
        if let view { showStyle(from: CGRect(x: view.bounds.midX, y: 120, width: 1, height: 1)) }
    }

    func debugRunObjects() {
        guard let canvas else { return }
        let visible = CGRect(x: canvas.contentOffset.x / canvas.zoomScale, y: canvas.contentOffset.y / canvas.zoomScale,
                             width: canvas.bounds.width / canvas.zoomScale, height: canvas.bounds.height / canvas.zoomScale)
        select(inside: [CGPoint(x: visible.minX, y: visible.minY), CGPoint(x: visible.maxX, y: visible.minY),
                        CGPoint(x: visible.maxX, y: visible.maxY), CGPoint(x: visible.minX, y: visible.maxY)])
        let picked = (ink: selection.count, objects: objects.images.count + objects.texts.count)
        let framesBefore = Dictionary(objectFrames().map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        let inkBefore = inkBounds() ?? .null
        _ = lift()
        drop(CGAffineTransform(translationX: 150, y: 100))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
            let moved = objectFrames().filter { object in framesBefore[object.id].map { old in abs(object.frame.minX - old.minX - 150) < 1 } ?? false }.count
            let inkMoved = abs((inkBounds()?.minX ?? 0) - inkBefore.minX - 150) < 2
            canvas.undoManager?.undo()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                let back = objectFrames().filter { framesBefore[$0.id] == $0.frame }.count
                let inkBack = canvas.drawing.strokes.map(\.renderBounds).reduce(CGRect.null) { $0.union($1) }.contains(inkBefore.insetBy(dx: 1, dy: 1))
                let ok = picked.ink > 0 && picked.objects >= 2 && moved == picked.objects && inkMoved && back == framesBefore.count && inkBack
                print("[OpenInk] lasso objects \(ok ? "PASS" : "FAIL"): picked \(picked.ink) strokes + \(picked.objects) objects, moved \(moved), ink moved \(inkMoved), one undo restores objects \(back)/\(framesBefore.count), ink \(inkBack)")
                // Turn the first strokes 30° and leave them selected for a screenshot.
                let area = canvas.drawing.strokes.prefix(5).map(\.renderBounds).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -20, dy: -20)
                select(inside: [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
                                CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: area.minX, y: area.maxY)])
                guard let rect = bounds() else { return }
                let c = CGPoint(x: rect.midX, y: rect.midY)
                _ = lift()
                drop(CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(rotationAngle: .pi / 6))
                    .concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
            }
        }
    }
    #endif

    // MARK: Menu

    private func copy() {
        guard let rect = bounds() else { return }
        let drawing = PKDrawing(strokes: selectedStrokes)
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = drawing.image(from: rect.insetBy(dx: -8, dy: -8), scale: 2)
        }
        // OpenInk's own type (not PencilKit's), so pasting goes through `paste`
        // and the pasted ink gets the same box; a picture for other apps.
        var item: [String: Any] = [Self.inkType: drawing.dataRepresentation()]
        if let png = image.pngData() { item[UTType.png.identifier] = png }
        UIPasteboard.general.items = [item]
    }

    /// Pasteboard type of copied ink.
    static let inkType = "io.github.jangmyun.openink.ink"

    static var canPaste: Bool { canPaste(from: .general) }

    /// Whether `pasteboard` holds ink copied in OpenInk (doesn't read it).
    static func canPaste(from pasteboard: UIPasteboard) -> Bool { pasteboard.contains(pasteboardTypes: [inkType]) }

    /// Pastes copied ink centered on `point` (canvas points; the middle of the
    /// screen when nil), as one undo step, and selects it.
    @discardableResult
    func paste(at point: CGPoint? = nil, from pasteboard: UIPasteboard = .general) -> Bool {
        guard let canvas, let data = pasteboard.data(forPasteboardType: Self.inkType),
              let pasted = try? PKDrawing(data: data), !pasted.strokes.isEmpty else { return false }
        let target = point ?? CGPoint(x: (canvas.contentOffset.x + canvas.bounds.midX) / canvas.zoomScale,
                                      y: (canvas.contentOffset.y + canvas.bounds.midY) / canvas.zoomScale)
        let bounds = pasted.bounds
        let shift = CGAffineTransform(translationX: target.x - bounds.midX, y: target.y - bounds.midY)
        let before = canvas.drawing
        var after = before
        after.strokes.append(contentsOf: pasted.strokes.map { Self.transformed($0, by: shift) })
        commit(after, before)
        selection = Array(before.strokes.count..<after.strokes.count)
        objects = LassoObjects()
        showBox()
        return true
    }

    // MARK: Style

    /// Gives the selected strokes (not highlighter strokes) another pen type,
    /// color or width, as one undo step; the box follows their new bounds.
    func restyle(type: InkTool? = nil, color: String? = nil, width: CGFloat? = nil) {
        guard let canvas, !selection.isEmpty, lifted == nil else { return }
        let before = canvas.drawing
        let after = Self.editing(before, at: selection) {
            InkRestyle.restyled($0, type: type, color: color, width: width)
        }
        commit(after, before)
        view?.settle(at: bounds())
    }

    private func showStyle(from anchor: CGRect) {
        guard let view, let style = InkRestyle.style(of: selectedStrokes),
              let presenter = view.hostingController else { return }
        var swatches = penSwatches()
        if !swatches.contains(style.color) { swatches.insert(style.color, at: 0) }
        let popover = UIHostingController(rootView: LassoStyleView(
            style: style, swatches: swatches, widths: penWidths, displayColor: displayColor,
            onType: { [weak self] in self?.restyle(type: $0) },
            onColor: { [weak self] in self?.restyle(color: $0) },
            onWidth: { [weak self] in self?.restyle(width: $0) }))
        popover.modalPresentationStyle = .popover
        popover.preferredContentSize = popover.sizeThatFits(in: CGSize(width: 300, height: 600))
        popover.popoverPresentationController?.sourceView = view
        popover.popoverPresentationController?.sourceRect = anchor
        popover.popoverPresentationController?.permittedArrowDirections = [.up, .down]
        presenter.present(popover, animated: true)
    }

    // MARK: Convert to text

    /// Reads the selected ink as text (off the main thread) in a popover
    /// where it can be fixed, then copied or shared.
    @discardableResult
    func showText(from anchor: CGRect) -> InkTextModel? {
        guard let view, !selection.isEmpty, let presenter = view.hostingController else { return nil }
        let model = InkTextModel(drawing: PKDrawing(strokes: selectedStrokes),
                                 choice: AppSettings.shared.textRecognitionLanguage)
        weak var shown: UIViewController?
        let popover = UIHostingController(rootView: InkTextSheet(model: model, onDone: {
            model.cancel()
            shown?.dismiss(animated: true)
        }))
        shown = popover
        popover.modalPresentationStyle = .popover
        popover.preferredContentSize = CGSize(width: 440, height: 380)
        popover.popoverPresentationController?.sourceView = view
        popover.popoverPresentationController?.sourceRect = anchor
        popover.popoverPresentationController?.permittedArrowDirections = [.up, .down]
        presenter.present(popover, animated: true)
        return model
    }

    private func duplicate() {
        guard let canvas, !selection.isEmpty else { return }
        let before = canvas.drawing
        var after = before
        let offset = CGAffineTransform(translationX: 24, y: 24)
        let copies = selectedStrokes.map { Self.transformed($0, by: offset) }
        after.strokes.append(contentsOf: copies)
        commit(after, before)
        selection = Array(before.strokes.count..<after.strokes.count)
        showBox()
    }

    private func delete() {
        guard let canvas, hasSelection else { return }
        let removedObjects = objects
        if !selection.isEmpty {
            let before = canvas.drawing
            let after = Self.editing(before, at: selection) { _ in nil }
            selection = []
            commit(after, before)
        }
        objects = LassoObjects()
        if !removedObjects.isEmpty { deleteObjects(removedObjects) }
        view?.showSelection(nil)
    }
}

/// Draws the lasso and the selection box above the canvas and takes the
/// touches for them. Everything else passes through to the canvas.
final class LassoView: UIView {
    /// The lasso tool is selected.
    var isLassoActive = false {
        didSet { if !isLassoActive { lassoPoints = []; pastePoint = nil; update() } }
    }
    /// A finger can draw the lasso too (finger drawing is on).
    var allowsFinger = false

    var onLasso: (([CGPoint]) -> Void)?
    var onClear: (() -> Void)?
    var onLift: (() -> (image: UIImage, rect: CGRect)?)?
    var onDrop: ((CGAffineTransform) -> Void)?
    /// The drag's transform so far (canvas points), for objects that follow it.
    var onDragChanged: ((CGAffineTransform) -> Void)?
    /// A rotation handle above the box (ink only: objects keep no angle).
    var allowsRotation = false
    /// Cut, copy and duplicate work on ink only; with objects selected, only delete shows.
    var allowsCopy = true {
        didSet { for button in copyButtons { button.isHidden = !allowsCopy } }
    }
    private var copyButtons: [UIButton] = []
    /// Style (pen type, color, width) shows when lassoed ink can take it.
    var allowsStyle = false {
        didSet { styleButton?.isHidden = !allowsStyle }
    }
    private var styleButton: UIButton?
    /// Opens the Style popover, pointing at `anchor` (view coordinates).
    var onStyle: ((CGRect) -> Void)?
    /// Convert to Text shows when ink is selected.
    var allowsText = false {
        didSet { textButton?.isHidden = !allowsText }
    }
    private var textButton: UIButton?
    /// Opens the Convert to Text popover, pointing at `anchor` (view coordinates).
    var onText: ((CGRect) -> Void)?
    var onCancelDrag: (() -> Void)?
    var onCopy: (() -> Void)?
    var onCut: (() -> Void)?
    /// Paste copied ink at a point (canvas points).
    var onPaste: ((CGPoint) -> Void)?
    /// Where a tap with the lasso offered to paste (canvas points).
    private var pastePoint: CGPoint?
    private let pasteBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    var onDuplicate: (() -> Void)?
    var onDelete: (() -> Void)?

    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    /// The lasso being drawn (canvas points).
    private var lassoPoints: [CGPoint] = []
    /// The selection's bounds (canvas points).
    private var selection: CGRect?

    /// The view controller that presents popovers for this view.
    var hostingController: UIViewController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let controller = next as? UIViewController {
                var top = controller
                while let presented = top.presentedViewController { top = presented }
                return top
            }
            responder = next
        }
        return nil
    }

    private enum Mode { case lasso, move, resize, rotate }
    private var mode: Mode?
    private var start: CGPoint = .zero
    private var dragging: CGAffineTransform = .identity
    private var isDragging = false
    /// The area the preview picture shows (canvas points) and the transform it
    /// is drawn with; kept after a drop until the canvas has caught up.
    private var previewRect: CGRect?
    private var previewTransform: CGAffineTransform = .identity

    private let lassoLayer = CAShapeLayer()
    private let boxLayer = CAShapeLayer()
    private let handleLayer = CAShapeLayer()
    private let rotateLayer = CAShapeLayer()
    private let previewLayer = CALayer()
    private static let rotateDistance: CGFloat = 32
    private static let handleRadius: CGFloat = 8
    private static let handleHit: CGFloat = 28
    private static let boxInset: CGFloat = 6
    /// Cut, copy, duplicate, delete: shown above the box when it's tapped.
    private let actionBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private var showsActions = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        lassoLayer.fillColor = UIColor.tintColor.withAlphaComponent(0.06).cgColor
        lassoLayer.strokeColor = UIColor.tintColor.cgColor
        lassoLayer.lineWidth = 1.5
        lassoLayer.lineDashPattern = [6, 4]
        lassoLayer.lineJoin = .round
        boxLayer.fillColor = nil
        boxLayer.strokeColor = UIColor.tintColor.cgColor
        boxLayer.lineWidth = 1.5
        boxLayer.lineDashPattern = [6, 4]
        handleLayer.fillColor = UIColor.white.cgColor
        handleLayer.strokeColor = UIColor.tintColor.cgColor
        handleLayer.lineWidth = 2
        rotateLayer.fillColor = UIColor.white.cgColor
        rotateLayer.strokeColor = UIColor.tintColor.cgColor
        rotateLayer.lineWidth = 2
        previewLayer.contentsGravity = .resize
        for sublayer in [previewLayer, lassoLayer, boxLayer, handleLayer, rotateLayer] { layer.addSublayer(sublayer) }
        setUpActionBar()
        setUpPasteBar()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        update()
    }

    /// The lifted strokes are off the canvas: show their picture instead.
    func revealPreview() {
        previewLayer.isHidden = false
    }

    /// A drag ended: the box moves to `rect` (canvas points), and the picture
    /// stays there until `clearPreview`.
    func settle(at rect: CGRect?) {
        selection = rect.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
        dragging = .identity
        previewLayer.isHidden = false
        update()
    }

    func clearPreview() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.contents = nil
        previewRect = nil
        previewTransform = .identity
        CATransaction.commit()
    }

    /// Shows the selection box around `rect` (canvas points), or hides it.
    func showSelection(_ rect: CGRect?) {
        selection = rect.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
        if selection == nil { showsActions = false }
        dragging = .identity
        previewLayer.contents = nil
        previewRect = nil
        previewTransform = .identity
        update()
    }

    private func screen(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * zoomScale - contentOffset.x, y: p.y * zoomScale - contentOffset.y)
    }

    private func canvasPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x + contentOffset.x) / zoomScale, y: (p.y + contentOffset.y) / zoomScale)
    }

    private func screen(_ rect: CGRect) -> CGRect {
        CGRect(origin: screen(rect.origin), size: CGSize(width: rect.width * zoomScale, height: rect.height * zoomScale))
    }

    /// The selection box's corners on screen (top-left, top-right,
    /// bottom-right, bottom-left), with the current drag applied.
    private var corners: [CGPoint]? {
        guard let selection else { return nil }
        let r = selection.insetBy(dx: -Self.boxInset / zoomScale, dy: -Self.boxInset / zoomScale)
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)].map { screen($0.applying(dragging)) }
    }

    /// The box's bounds on screen.
    private var box: CGRect? {
        corners.map { points in points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) } }
    }

    /// The rotation handle: above the middle of the box's top edge.
    private var rotateHandle: CGPoint? {
        guard allowsRotation, let c = corners else { return nil }
        let top = CGPoint(x: (c[0].x + c[1].x) / 2, y: (c[0].y + c[1].y) / 2)
        let up = CGPoint(x: c[0].x - c[3].x, y: c[0].y - c[3].y)
        let length = max(hypot(up.x, up.y), 0.001)
        return CGPoint(x: top.x + up.x / length * Self.rotateDistance, y: top.y + up.y / length * Self.rotateDistance)
    }

    private func update() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        placePasteBar()
        if lassoPoints.count > 1 {
            let path = UIBezierPath()
            path.move(to: screen(lassoPoints[0]))
            for p in lassoPoints.dropFirst() { path.addLine(to: screen(p)) }
            lassoLayer.path = path.cgPath
        } else {
            lassoLayer.path = nil
        }
        placePreview()
        guard let box, let corners else {
            boxLayer.path = nil
            handleLayer.path = nil
            rotateLayer.path = nil
            actionBar.isHidden = true
            return
        }
        placeActionBar(over: box)
        let outline = UIBezierPath()
        outline.move(to: corners[0])
        for p in corners.dropFirst() { outline.addLine(to: p) }
        outline.close()
        boxLayer.path = outline.cgPath
        let r = Self.handleRadius
        handleLayer.path = UIBezierPath(ovalIn: CGRect(x: corners[2].x - r, y: corners[2].y - r, width: 2 * r, height: 2 * r)).cgPath
        if let handle = rotateHandle {
            let path = UIBezierPath()
            let top = CGPoint(x: (corners[0].x + corners[1].x) / 2, y: (corners[0].y + corners[1].y) / 2)
            path.move(to: top)
            path.addLine(to: handle)
            path.append(UIBezierPath(ovalIn: CGRect(x: handle.x - r, y: handle.y - r, width: 2 * r, height: 2 * r)))
            rotateLayer.path = path.cgPath
        } else {
            rotateLayer.path = nil
        }
    }

    /// The picture of the lifted ink, moved, scaled and turned with the drag.
    private func placePreview() {
        guard let previewRect else { return }
        let t = previewTransform
        let center = CGPoint(x: previewRect.midX, y: previewRect.midY).applying(t)
        previewLayer.bounds = CGRect(x: 0, y: 0, width: previewRect.width * zoomScale, height: previewRect.height * zoomScale)
        previewLayer.position = screen(center)
        previewLayer.setAffineTransform(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: 0, ty: 0))
    }

    private func onHandle(_ point: CGPoint) -> Bool {
        guard let corners else { return false }
        return hypot(point.x - corners[2].x, point.y - corners[2].y) <= Self.handleHit
    }

    private func onRotateHandle(_ point: CGPoint) -> Bool {
        guard let handle = rotateHandle else { return false }
        return hypot(point.x - handle.x, point.y - handle.y) <= Self.handleHit
    }

    private func insideBox(_ point: CGPoint) -> Bool {
        guard let corners else { return false }
        let path = UIBezierPath()
        path.move(to: corners[0])
        for p in corners.dropFirst() { path.addLine(to: p) }
        path.close()
        return path.contains(point)
    }

    /// The selection box takes touches (finger or pencil); drawing a lasso
    /// comes from `LassoRecognizer` on the canvas, which knows the touch type.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !pasteBar.isHidden, pasteBar.frame.contains(point) {
            return pasteBar.hitTest(convert(point, to: pasteBar), with: event)
        }
        if !actionBar.isHidden, actionBar.frame.contains(point) {
            return actionBar.hitTest(convert(point, to: actionBar), with: event)
        }
        return onHandle(point) || onRotateHandle(point) || insideBox(point) ? self : nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        began(at: touch.location(in: self))
    }

    /// A tap on the box is the box's (it shows the actions): the editor's own
    /// one-finger tap recognizers (image selection, …) mustn't take it.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer.view !== self, let tap = gestureRecognizer as? UITapGestureRecognizer,
           tap.numberOfTouchesRequired == 1 {
            return false
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        moved(to: touch.location(in: self))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { ended() }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { cancelled() }

    /// A touch starts at `point` (this view's coordinates): on the handle it
    /// resizes, in the box it moves, elsewhere it draws a new lasso.
    func began(at point: CGPoint) {
        guard mode == nil else { return }
        if pastePoint != nil {
            pastePoint = nil
            update()
        }
        start = point
        isDragging = false
        if onHandle(point) {
            mode = .resize
        } else if onRotateHandle(point) {
            mode = .rotate
        } else if insideBox(point) {
            mode = .move
        } else {
            mode = .lasso
            if selection != nil { onClear?() }
            lassoPoints = [canvasPoint(point)]
            update()
        }
    }

    func moved(to point: CGPoint) {
        guard let mode else { return }
        switch mode {
        case .lasso:
            let p = canvasPoint(point)
            if let last = lassoPoints.last, hypot(p.x - last.x, p.y - last.y) * zoomScale < 2 { return }
            lassoPoints.append(p)
        case .move, .resize, .rotate:
            if !isDragging {
                guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
                isDragging = true
                showsActions = false
                previewLayer.isHidden = true
                let lifted = onLift?()
                previewLayer.contents = lifted?.image.cgImage
                previewRect = lifted?.rect
            }
            dragging = dragTransform(to: point)
            previewTransform = dragging
            onDragChanged?(dragging)
        }
        update()
    }

    private func dragTransform(to point: CGPoint) -> CGAffineTransform {
        guard let selection else { return .identity }
        let dx = (point.x - start.x) / zoomScale, dy = (point.y - start.y) / zoomScale
        if mode == .move { return CGAffineTransform(translationX: dx, y: dy) }
        if mode == .rotate {
            // Turn about the middle; snaps to 0°, 90°, 180°, 270° within 4°.
            let center = screen(CGPoint(x: selection.midX, y: selection.midY))
            var angle = atan2(point.y - center.y, point.x - center.x) - atan2(start.y - center.y, start.x - center.x)
            let quarter = CGFloat.pi / 2
            let nearest = (angle / quarter).rounded() * quarter
            if abs(angle - nearest) < 4 * .pi / 180 { angle = nearest }
            let c = CGPoint(x: selection.midX, y: selection.midY)
            return CGAffineTransform(translationX: -c.x, y: -c.y)
                .concatenating(CGAffineTransform(rotationAngle: angle))
                .concatenating(CGAffineTransform(translationX: c.x, y: c.y))
        }
        // Resize from the top-left corner, keeping proportions.
        let anchor = selection.origin
        let diagonal = CGPoint(x: selection.width, y: selection.height)
        let corner = CGPoint(x: diagonal.x + dx, y: diagonal.y + dy)
        let length2 = max(diagonal.x * diagonal.x + diagonal.y * diagonal.y, 0.0001)
        let minimum = 12 / max(selection.width, selection.height, 1)
        let scale = max((corner.x * diagonal.x + corner.y * diagonal.y) / length2, minimum)
        return CGAffineTransform(translationX: -anchor.x, y: -anchor.y)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: anchor.x, y: anchor.y))
    }

    func ended() {
        guard let mode else { return }
        self.mode = nil
        switch mode {
        case .lasso:
            let points = lassoPoints
            lassoPoints = []
            update()
            // A tap rather than a lasso: offer to paste copied ink there.
            let extent = points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
            if points.count > 2, max(extent.width, extent.height) * zoomScale > 8 {
                onLasso?(points)
            } else if LassoController.canPaste, let first = points.first {
                pastePoint = first
                update()
            }
        case .move, .resize, .rotate:
            if isDragging {
                isDragging = false
                onDrop?(dragging)
            } else if box != nil {
                // A tap on the selection shows (or hides) its actions.
                showsActions.toggle()
                update()
            }
        }
    }

    func cancelled() {
        guard let mode else { return }
        self.mode = nil
        if mode == .lasso {
            lassoPoints = []
            update()
        } else if isDragging {
            isDragging = false
            onCancelDrag?()
        }
    }

    // MARK: Action bar

    private func setUpActionBar() {
        actionBar.layer.cornerRadius = 14
        actionBar.clipsToBounds = true
        actionBar.isHidden = true
        let actions: [(String, String, Bool, () -> Void)] = [
            (String(localized: "잘라내기"), "scissors", false, { [weak self] in self?.onCut?() }),
            (String(localized: "복사"), "doc.on.doc", false, { [weak self] in self?.onCopy?() }),
            (String(localized: "복제"), "plus.square.on.square", false, { [weak self] in self?.onDuplicate?() }),
            (String(localized: "삭제"), "trash", true, { [weak self] in self?.onDelete?() }),
        ]
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (title, symbol, destructive, run) in actions {
            var config = UIButton.Configuration.plain()
            config.title = title
            config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
            config.imagePadding = 5
            config.baseForegroundColor = destructive ? .systemRed : .label
            config.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = .systemFont(ofSize: 14, weight: .medium)
                return attributes
            }
            let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                run()
                // The selection stays (copy, duplicate); the bar goes until the next tap.
                self?.showsActions = false
                self?.update()
            })
            if !destructive { copyButtons.append(button) }
            stack.addArrangedSubview(button)
        }
        // Style first: it opens a popover pointing at the button, so it keeps its frame.
        var config = UIButton.Configuration.plain()
        config.title = String(localized: "스타일")
        config.image = UIImage(systemName: "paintpalette", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        config.imagePadding = 5
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 14, weight: .medium)
            return attributes
        }
        let style = UIButton(configuration: config)
        style.addAction(UIAction { [weak self, weak style] _ in
            guard let self, let style else { return }
            let anchor = style.convert(style.bounds, to: self)
            self.showsActions = false
            self.update()
            self.onStyle?(anchor)
        }, for: .primaryActionTriggered)
        style.isHidden = !allowsStyle
        styleButton = style
        stack.insertArrangedSubview(style, at: 0)
        // Convert to Text next to it, a popover too.
        config.title = String(localized: "텍스트로 변환")
        config.image = UIImage(systemName: "text.viewfinder", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        let text = UIButton(configuration: config)
        text.addAction(UIAction { [weak self, weak text] _ in
            guard let self, let text else { return }
            let anchor = text.convert(text.bounds, to: self)
            self.showsActions = false
            self.update()
            self.onText?(anchor)
        }, for: .primaryActionTriggered)
        text.isHidden = !allowsText
        textButton = text
        stack.insertArrangedSubview(text, at: 1)
        actionBar.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: actionBar.contentView.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: actionBar.contentView.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: actionBar.contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: actionBar.contentView.bottomAnchor),
        ])
        addSubview(actionBar)
    }

    private func setUpPasteBar() {
        pasteBar.layer.cornerRadius = 14
        pasteBar.clipsToBounds = true
        pasteBar.isHidden = true
        var config = UIButton.Configuration.plain()
        config.title = String(localized: "붙여넣기")
        config.image = UIImage(systemName: "doc.on.clipboard", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        config.imagePadding = 5
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 14)
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            guard let self, let point = self.pastePoint else { return }
            self.pastePoint = nil
            self.update()
            self.onPaste?(point)
        })
        button.translatesAutoresizingMaskIntoConstraints = false
        pasteBar.contentView.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: pasteBar.contentView.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: pasteBar.contentView.trailingAnchor),
            button.topAnchor.constraint(equalTo: pasteBar.contentView.topAnchor),
            button.bottomAnchor.constraint(equalTo: pasteBar.contentView.bottomAnchor),
        ])
        addSubview(pasteBar)
    }

    /// Just above where the lasso tapped.
    private func placePasteBar() {
        guard let pastePoint, isLassoActive else {
            pasteBar.isHidden = true
            return
        }
        pasteBar.isHidden = false
        let size = pasteBar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let p = screen(pastePoint)
        pasteBar.frame = CGRect(x: min(max(p.x - size.width / 2, 8), bounds.width - size.width - 8),
                                y: max(p.y - size.height - 12, safeAreaInsets.top + 8),
                                width: size.width, height: size.height)
    }

    /// Above the box, or below it when there's no room; kept on screen.
    private func placeActionBar(over box: CGRect) {
        actionBar.isHidden = !showsActions || isDragging
        guard !actionBar.isHidden else { return }
        let size = actionBar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        var y = box.minY - size.height - 10
        if y < safeAreaInsets.top + 8 { y = box.maxY + 14 }
        let x = min(max(box.midX - size.width / 2, 8), bounds.width - size.width - 8)
        actionBar.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}

/// Draws the lasso on the canvas while the lasso tool is selected: pencil
/// touches (and finger ones when finger drawing is on), one at a time, handed
/// to the `LassoView`. PencilKit's own drawing gesture is off meanwhile.
final class LassoRecognizer: UIGestureRecognizer {
    weak var lassoView: LassoView?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, touches.count == 1, let touch = touches.first, let lassoView else {
            for touch in touches { ignore(touch, for: event) }
            return
        }
        lassoView.began(at: touch.location(in: lassoView))
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let lassoView else { return }
        lassoView.moved(to: touch.location(in: lassoView))
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lassoView?.ended()
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lassoView?.cancelled()
        state = .cancelled
    }
}
