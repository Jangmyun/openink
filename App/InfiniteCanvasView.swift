import OpenInkCore
import PencilKit
import SwiftUI

/// A PencilKit canvas with a very large content area and 10%–800% zoom,
/// standing in for the tiled infinite canvas until the Metal renderer exists.
/// The sheet is drawn by a paper view behind the transparent canvas; tools
/// come from OpenInk's own tool bar via `ToolController`.
struct InfiniteCanvasView: UIViewRepresentable {
    nonisolated static let canvasSize = CGSize(width: 20_000, height: 20_000)

    var initialDrawing: PKDrawing
    var paper: PaperStyle
    /// Pages of a page note; `nil` for an infinite canvas.
    var pages: PaperPages? = nil
    /// PDF whose pages sit behind the ink of a page note.
    var pdf: CGPDFDocument? = nil
    /// Read in the parent's body so SwiftUI re-runs `updateUIView` on tool changes.
    var tool: PKTool
    var tools: ToolController
    /// A drawing to swap in (page insert/delete); applied once per id.
    var replacement: DrawingReplacement? = nil
    /// A page to scroll to; applied once per id.
    var pageJump: PageJump? = nil
    /// A view change to apply (fit ink, 100%); applied once per id.
    var viewCommand: CanvasViewCommand? = nil
    /// Zoom while it changes, nil when it settles.
    var onZoom: ((CGFloat?) -> Void)? = nil
    /// Pictures behind the ink, and the one selected for editing.
    var images: [CanvasImage] = []
    var selectedImage: BlockID? = nil
    var imageURL: (String) -> URL = { URL(filePath: $0) }
    var onSelectImage: ((BlockID?) -> Void)? = nil
    var onChangeImage: ((BlockID, CGRect) -> Void)? = nil
    var onDeleteImage: ((BlockID) -> Void)? = nil
    /// A move or resize finished, with the frame it started from.
    var onCommitImage: ((BlockID, CGRect) -> Void)? = nil
    /// Opens the picture editor; the rotation handle turns a picture live, then commits with the angle it started from.
    var onEditImage: ((BlockID) -> Void)? = nil
    var onRotateImage: ((BlockID, Double) -> Void)? = nil
    var onImageRotated: ((BlockID, Double) -> Void)? = nil
    /// Typed text boxes and the one being edited.
    var texts: [CanvasText] = []
    var editingText: BlockID? = nil
    var onEditText: ((BlockID?) -> Void)? = nil
    var onChangeText: ((BlockID, String) -> Void)? = nil
    var onMoveText: ((BlockID, CGPoint) -> Void)? = nil
    var onTextFontSize: ((BlockID, CGFloat) -> Void)? = nil
    var onTextStyle: ((BlockID, TextBoxStyle?) -> Void)? = nil
    var onEndText: ((BlockID) -> Void)? = nil
    /// The page under the middle of the screen, for page notes.
    var onVisiblePage: ((Int) -> Void)? = nil
    /// Show the zoom window (magnified writing panel).
    var zoomWindow = false
    /// Fed with the ink and the visible area, for the minimap.
    var minimap: MinimapModel? = nil
    /// Tables; a finger tap opens one, touch and hold then drag moves it.
    var tables: [CanvasTable] = []
    var onOpenTable: ((BlockID) -> Void)? = nil
    var onMoveTable: ((BlockID, CGPoint) -> Void)? = nil
    var onTableMoved: ((BlockID, CGPoint) -> Void)? = nil
    /// Typed formulas; a finger tap opens one.
    var maths: [CanvasMath] = []
    var onOpenMath: ((BlockID) -> Void)? = nil
    /// Touch and hold then drag moves a formula: live, then once more when it ends (for undo).
    var onMoveMath: ((BlockID, CGPoint) -> Void)? = nil
    var onMathMoved: ((BlockID, CGPoint) -> Void)? = nil
    /// Graphs, charts, diagrams and sticky notes: tap to edit, touch and hold to move.
    var items: [CanvasItem] = []
    var onOpenItem: ((BlockID) -> Void)? = nil
    var onMoveItem: ((BlockID, CGPoint) -> Void)? = nil
    var onItemMoved: ((BlockID, CGPoint) -> Void)? = nil
    /// Cover tapes (decision 0023): drawn with the tape tool, tapped to reveal or cover.
    var tapes: [CanvasTape] = []
    var onAddTape: (([CGPoint], CGFloat, String) -> BlockID?)? = nil
    /// A snapped tape's shape was resized or moved with its handles.
    var onReshapeTape: ((BlockID, [CGPoint]) -> Void)? = nil
    var onToggleTape: ((BlockID) -> Void)? = nil
    var onEraseTapes: ((Set<BlockID>) -> Void)? = nil
    /// A tap with the stamp tool (decision 0024), in canvas points.
    var onStamp: ((CGPoint) -> Void)? = nil
    /// Frames of an infinite note and what their tabs can do.
    var frames: [CanvasFrame] = []
    var frameActions = FrameActions()
    /// The lasso moved or deleted pictures, text boxes and tables.
    var onTransformObjects: ((LassoObjects, CGAffineTransform) -> Void)? = nil
    var onDeleteObjects: ((LassoObjects) -> Void)? = nil
    /// Paste a picture or text at a point (canvas points); true when it was added.
    var onPaste: ((CanvasPasteContent, CGPoint) -> Bool)? = nil
    var onChange: (PKDrawing) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(tools: tools, onChange: onChange)
    }

    func makeUIView(context: Context) -> CanvasContainerView {
        let container = CanvasContainerView()
        let canvas = container.canvas
        canvas.drawing = initialDrawing
        context.coordinator.strokeCount = initialDrawing.strokes.count
        canvas.delegate = context.coordinator
        canvas.tool = tool
        context.coordinator.container = container
        container.apply(paper)
        container.apply(pages)
        container.pdfView.show(pdf, pages: pages)

        let pencil = UIPencilInteraction(delegate: context.coordinator)
        container.addInteraction(pencil)
        context.coordinator.installFingerTaps(on: container)
        context.coordinator.installShapeSnapping(on: canvas)
        #if DEBUG
        if DebugLaunch.ui == "shapeEdit" || DebugLaunch.ui == "shapeResize" || DebugLaunch.ui == "shapeArc" {
            let resize = DebugLaunch.ui == "shapeResize"
            let arc = DebugLaunch.ui == "shapeArc"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { context.coordinator.debugShapeEdit(resize: resize, arc: arc) }
        }
        #endif
        context.coordinator.installImageSelection(on: container)
        context.coordinator.installLasso(on: container)
        context.coordinator.installTape(on: container)
        context.coordinator.installPaste(on: container)
        #if DEBUG
        if DebugLaunch.ui == "lasso" {
            tools.select(.lasso)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { context.coordinator.lasso.debugRun() }
        }
        if DebugLaunch.ui == "tapeShape" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { context.coordinator.debugTapeShapes() }
        }
        if DebugLaunch.ui == "tapeErase" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { context.coordinator.debugEraserHover() }
        }
        if DebugLaunch.ui == "blockTapMenu" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { context.coordinator.debugBlockTapMenu() }
        }
        if DebugLaunch.ui == "eraserCursor" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.5))
                await context.coordinator.debugEraserCursor()
            }
        }
        if DebugLaunch.ui == "eraserWidth" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.5))
                await context.coordinator.debugEraserWidth()
            }
        }
        if DebugLaunch.ui == "tapeLasso" {
            // Everything on screen selected, for a touch test that drags the box.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { context.coordinator.lasso.debugSelectVisible() }
        }
        if DebugLaunch.ui == "lassoBench" {
            tools.select(.lasso)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                await context.coordinator.lasso.debugBench()
            }
        }
        if DebugLaunch.ui == "lassoSelect" {
            // What's on screen selected with the lasso, for touch tests of its box and menu.
            tools.select(.lasso)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { context.coordinator.lasso.debugSelectVisible() }
        }
        if DebugLaunch.ui == "inkToText" || DebugLaunch.ui == "inkToTextSheet" {
            tools.select(.lasso)
            let sheet = DebugLaunch.ui == "inkToTextSheet"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { context.coordinator.lasso.debugInkToText(openSheet: sheet) }
        }
        if DebugLaunch.ui == "lassoStyle" {
            tools.select(.lasso)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { context.coordinator.lasso.debugRunStyle() }
        }
        if DebugLaunch.ui == "pasteClipboard" {
            tools.select(.pen)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { context.coordinator.debugPaste() }
        }
        if DebugLaunch.ui == "lassoObjects" {
            tools.select(.lasso)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { context.coordinator.lasso.debugRunObjects() }
        }
        #endif

        tools.canvas = canvas
        tools.refreshUndoState()

        let focus = initialDrawing.strokes.isEmpty
            ? CGPoint(x: Self.canvasSize.width / 2, y: Self.canvasSize.height / 2)
            : CGPoint(x: initialDrawing.bounds.midX, y: initialDrawing.bounds.midY)

        DispatchQueue.main.async {
            if pages != nil {
                // Page notes open at the top of the first page, fitted to the width.
                container.fitPageWidth()
                return
            }
            // Center on existing ink, or on the middle of the canvas for a new note.
            canvas.contentOffset = CGPoint(
                x: min(max(focus.x - canvas.bounds.width / 2, 0), Self.canvasSize.width - canvas.bounds.width),
                y: min(max(focus.y - canvas.bounds.height / 2, 0), Self.canvasSize.height - canvas.bounds.height)
            )
        }
        return container
    }

    func updateUIView(_ container: CanvasContainerView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onVisiblePage = onVisiblePage
        container.apply(paper)
        container.apply(pages)
        container.pdfView.show(pdf, pages: pages)
        container.canvas.tool = tool
        container.setZoomWindow(zoomWindow)
        container.zoomWindow?.setTool(tool)
        let strokeEraser = tools.current == .eraser && tools.settings.eraser.mode == .stroke
        container.canvas.drawingPolicy = AppSettings.shared.fingerDrawing ? .anyInput : .default
        #if DEBUG
        // UI tests draw with a finger: `-debugFingerDraw` allows it for this launch (settings untouched).
        if ProcessInfo.processInfo.arguments.contains("-debugFingerDraw") { container.canvas.drawingPolicy = .anyInput }
        #endif
        let lassoActive = tools.current == .lasso
        if !lassoActive, container.lassoView.isLassoActive { context.coordinator.lasso.clear() }
        container.lassoView.isLassoActive = lassoActive
        container.lassoView.allowsFinger = AppSettings.shared.fingerDrawing
        var lassoFinger = AppSettings.shared.fingerDrawing
        #if DEBUG
        // UI tests touch with a finger only: `-debugFingerLasso` lets it draw the lasso (settings untouched).
        if ProcessInfo.processInfo.arguments.contains("-debugFingerLasso")
            || ProcessInfo.processInfo.arguments.contains("-debugFingerDraw") { lassoFinger = true }
        #endif
        context.coordinator.configureLasso(active: lassoActive, tape: tools.current == .tape || tools.current == .stamp,
                                           strokeEraser: strokeEraser, finger: lassoFinger, canvas: container.canvas)
        context.coordinator.eraserWatcher.isEnabled = tools.current == .eraser
        context.coordinator.eraserHover.isEnabled = tools.current == .eraser
        if tools.current != .eraser {
            container.tapeLayer.markErasing([])
            context.coordinator.hideEraserCursor()
        }
        let eraserTouches = lassoFinger
            ? [NSNumber(value: UITouch.TouchType.pencil.rawValue), NSNumber(value: UITouch.TouchType.direct.rawValue)]
            : [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        context.coordinator.eraserWatcher.allowedTouchTypes = eraserTouches
        if let window = container.zoomWindow {
            context.coordinator.configureZoomEraser(window, eraser: tools.current == .eraser, strokeEraser: strokeEraser, touches: eraserTouches)
        }
        context.coordinator.onZoom = onZoom
        if context.coordinator.minimap !== minimap {
            context.coordinator.minimap = minimap
            minimap?.inkChanged(container.canvas.drawing, style: paper.inkStyle)
            context.coordinator.reportViewport()
        }
        context.coordinator.images = images
        context.coordinator.onSelectImage = onSelectImage
        context.coordinator.texts = texts
        context.coordinator.onEditText = onEditText
        let textColor = paper.isDark ? UIColor.white : UIColor.black
        container.textLayer.show(texts, editing: editingText, color: textColor)
        let editor = container.textEditor
        editor.onChange = onChangeText
        editor.onMove = onMoveText
        editor.onEnd = onEndText
        editor.onFontSize = onTextFontSize
        editor.onStyle = onTextStyle
        let edited = editingText.flatMap { id in texts.first { $0.id == id } }
        if edited?.id != editor.editing?.id { editor.edit(edited, color: textColor) }
        container.imageView.show(images, url: imageURL)
        container.tableLayer.show(tables, color: paper.isDark ? .white : .black)
        context.coordinator.tables = tables
        container.mathLayer.show(maths, dark: paper.isDark)
        context.coordinator.maths = maths
        context.coordinator.onOpenMath = onOpenMath
        context.coordinator.onMoveMath = onMoveMath
        context.coordinator.onMathMoved = onMathMoved
        container.itemLayer.show(items.filter { !$0.content.isStamp }, dark: paper.isDark)
        container.tapeLayer.showStamps(items.filter(\.content.isStamp))
        context.coordinator.items = items
        container.tapeLayer.show(tapes)
        context.coordinator.tapes = tapes
        context.coordinator.onAddTape = onAddTape
        context.coordinator.onReshapeTape = onReshapeTape
        if let edited = context.coordinator.tapeEdit?.id, !tapes.contains(where: { $0.id == edited }) {
            context.coordinator.endShapeEdit()   // the tape went (undo, eraser)
        }
        context.coordinator.onToggleTape = onToggleTape
        context.coordinator.onEraseTapes = onEraseTapes
        context.coordinator.onStamp = onStamp
        context.coordinator.onOpenItem = onOpenItem
        context.coordinator.onMoveItem = onMoveItem
        context.coordinator.onItemMoved = onItemMoved
        context.coordinator.onTransformObjects = onTransformObjects
        context.coordinator.onDeleteObjects = onDeleteObjects
        context.coordinator.onPaste = onPaste
        context.coordinator.lasso.objectsChanged()
        context.coordinator.onOpenTable = onOpenTable
        context.coordinator.onMoveTable = onMoveTable
        context.coordinator.onTableMoved = onTableMoved
        container.frameLayer.show(frames, dark: paper.isDark, actions: frameActions)
        let selection = container.selectionView
        selection.onChange = onChangeImage
        selection.onDelete = onDeleteImage
        selection.onCommit = onCommitImage
        selection.onEdit = onEditImage
        selection.onRotate = onRotateImage
        selection.onRotateCommit = onImageRotated
        selection.onDeselect = { onSelectImage?(nil) }
        let selected = selectedImage.flatMap { id in images.first { $0.id == id } }
        // Keep the live frame while a drag is in progress.
        if selected != selection.selection {
            selection.select(selected)
        }
        if let viewCommand, viewCommand.id != context.coordinator.appliedCommand {
            context.coordinator.appliedCommand = viewCommand.id
            container.apply(viewCommand.kind)
        }
        if let pageJump, pageJump.id != context.coordinator.appliedJump {
            context.coordinator.appliedJump = pageJump.id
            container.scroll(toPage: pageJump.page)
        }
        if let replacement, replacement.id != context.coordinator.appliedReplacement {
            context.coordinator.appliedReplacement = replacement.id
            context.coordinator.strokeCount = replacement.drawing.strokes.count
            container.canvas.drawing = replacement.drawing
        }
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
        let tools: ToolController
        weak var container: CanvasContainerView?
        var onChange: (PKDrawing) -> Void
        var onVisiblePage: ((Int) -> Void)?
        var appliedReplacement: UUID?
        var appliedJump: UUID?
        var appliedCommand: UUID?
        weak var minimap: MinimapModel?

        func reportViewport() {
            guard let minimap, let canvas = container?.canvas, canvas.zoomScale > 0 else { return }
            minimap.viewport = CGRect(x: canvas.contentOffset.x / canvas.zoomScale, y: canvas.contentOffset.y / canvas.zoomScale,
                                      width: canvas.bounds.width / canvas.zoomScale, height: canvas.bounds.height / canvas.zoomScale)
        }
        var onZoom: ((CGFloat?) -> Void)?
        var images: [CanvasImage] = []
        var onSelectImage: ((BlockID?) -> Void)?
        var texts: [CanvasText] = []
        var onEditText: ((BlockID?) -> Void)?
        var tables: [CanvasTable] = []
        var onOpenTable: ((BlockID) -> Void)?
        var onMoveTable: ((BlockID, CGPoint) -> Void)?
        var onTableMoved: ((BlockID, CGPoint) -> Void)?
        var maths: [CanvasMath] = []
        var onOpenMath: ((BlockID) -> Void)?
        var onMoveMath: ((BlockID, CGPoint) -> Void)?
        var onMathMoved: ((BlockID, CGPoint) -> Void)?
        private var mathDrag: (id: BlockID, origin: CGPoint, start: CGPoint)?
        var items: [CanvasItem] = []
        var onOpenItem: ((BlockID) -> Void)?
        var onMoveItem: ((BlockID, CGPoint) -> Void)?
        var onItemMoved: ((BlockID, CGPoint) -> Void)?
        private var itemDrag: (id: BlockID, origin: CGPoint, start: CGPoint)?
        var tapes: [CanvasTape] = []
        var onAddTape: (([CGPoint], CGFloat, String) -> BlockID?)?
        var onReshapeTape: ((BlockID, [CGPoint]) -> Void)?
        var onToggleTape: ((BlockID) -> Void)?
        var onEraseTapes: ((Set<BlockID>) -> Void)?
        var onStamp: ((CGPoint) -> Void)?
        var onTransformObjects: ((LassoObjects, CGAffineTransform) -> Void)?
        var onDeleteObjects: ((LassoObjects) -> Void)?
        var onPaste: ((CanvasPasteContent, CGPoint) -> Bool)?
        /// A finger held on an empty spot: where it went down (in the container).
        private var pastePress: CGPoint?
        /// The table being dragged: its id, where it started, and where the finger started (canvas points).
        private var tableDrag: (id: BlockID, origin: CGPoint, start: CGPoint)?

        private func canvasLocation(_ point: CGPoint, in container: CanvasContainerView) -> CGPoint {
            let canvas = container.canvas
            return CGPoint(x: (point.x + canvas.contentOffset.x) / canvas.zoomScale, y: (point.y + canvas.contentOffset.y) / canvas.zoomScale)
        }

        // MARK: Pictures

        func installImageSelection(on container: CanvasContainerView) {
            let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
            press.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            press.minimumPressDuration = 0.4
            press.delegate = self
            container.addGestureRecognizer(press)

            let tap = UITapGestureRecognizer(target: self, action: #selector(tapOutside(_:)))
            // Fingers only: a pencil tap is a dot of ink.
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            tap.delegate = self
            tap.cancelsTouchesInView = false
            container.addGestureRecognizer(tap)

            blockTapGate.consumes = { [weak self, weak container] point in
                guard let self, let container else { return false }
                return consumesFingerTap(at: point, in: container)
            }
            container.addGestureRecognizer(blockTapGate)
            DispatchQueue.main.async { [weak self, weak container] in
                guard let self, let container else { return }
                gatePencilKitTapMenu(in: container.canvas)
            }
        }

        // MARK: PencilKit's repeated-tap menu

        /// Recognizes a finger tap that `tapOutside` acts on (a block, a tape, a
        /// stamp, ending text editing, …); PencilKit's repeated-tap menu (Select
        /// All, Insert Space) waits for it to fail, so it never opens over a block
        /// being opened. On empty canvas it fails as the finger lands.
        let blockTapGate = BlockTapGate()
        /// PencilKit recognizers already made to wait for `blockTapGate`.
        private var gatedPencilKitRecognizers: Set<ObjectIdentifier> = []

        /// PencilKit's repeated-tap recognizers in `view`'s subtree.
        static func pencilKitTapMenuRecognizers(in view: UIView) -> [UIGestureRecognizer] {
            (view.gestureRecognizers ?? []).filter { $0.name == "com.apple.PencilKit.progressiveTaps" }
                + view.subviews.flatMap { pencilKitTapMenuRecognizers(in: $0) }
        }

        /// Makes PencilKit's repeated-tap recognizers wait for `blockTapGate`.
        /// PencilKit may add them late (they are looked up again on tool changes).
        func gatePencilKitTapMenu(in canvas: PKCanvasView) {
            for recognizer in Self.pencilKitTapMenuRecognizers(in: canvas)
            where gatedPencilKitRecognizers.insert(ObjectIdentifier(recognizer)).inserted {
                recognizer.require(toFail: blockTapGate)
            }
        }

        /// Whether a finger tap at `point` (in the container) is one `tapOutside`
        /// acts on; it must match the cases there.
        func consumesFingerTap(at point: CGPoint, in container: CanvasContainerView) -> Bool {
            if container.textEditor.editing != nil || container.shapeEditor.isActive || tools.current == .stamp
                || container.selectionView.selection != nil {
                return true
            }
            let location = canvasLocation(point, in: container)
            return tapes.contains { $0.contains(location) }
                || texts.contains { $0.frame.insetBy(dx: -8, dy: -8).contains(location) }
                || maths.contains { $0.frame.contains(location) }
                || items.contains { $0.frame.contains(location) }
                || tables.contains { $0.frame.contains(location) }
                || image(at: point, in: container) != nil
        }

        private func image(at point: CGPoint, in container: CanvasContainerView) -> CanvasImage? {
            let canvas = container.canvas
            let location = CGPoint(x: (point.x + canvas.contentOffset.x) / canvas.zoomScale,
                                   y: (point.y + canvas.contentOffset.y) / canvas.zoomScale)
            return images.last { $0.contains(location) }
        }

        /// While a formula or table is dragged the canvas stays put; otherwise it
        /// scrolls along with the finger and the object never moves on the page.
        private func holdScrolling(_ container: CanvasContainerView) {
            let pan = container.canvas.panGestureRecognizer
            pan.isEnabled = false
        }

        @objc private func longPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let container else { return }
            let location = canvasLocation(recognizer.location(in: container), in: container)
            switch recognizer.state {
            case .began:
                // Formulas sit above tables, so they're found first.
                if let math = maths.last(where: { $0.frame.contains(location) }) {
                    mathDrag = (math.id, math.origin, location)
                    holdScrolling(container)
                    UISelectionFeedbackGenerator().selectionChanged()
                } else if let item = items.last(where: { $0.frame.contains(location) }) {
                    itemDrag = (item.id, item.origin, location)
                    holdScrolling(container)
                    UISelectionFeedbackGenerator().selectionChanged()
                } else if let table = tables.last(where: { $0.frame.contains(location) }) {
                    tableDrag = (table.id, table.origin, location)
                    holdScrolling(container)
                    UISelectionFeedbackGenerator().selectionChanged()
                } else if let hit = image(at: recognizer.location(in: container), in: container) {
                    onSelectImage?(hit.id)
                } else if offersPasteMenu(at: recognizer.location(in: container), location: location, in: container) {
                    pastePress = recognizer.location(in: container)
                }
            case .changed:
                if let drag = itemDrag {
                    onMoveItem?(drag.id, CGPoint(x: drag.origin.x + location.x - drag.start.x, y: drag.origin.y + location.y - drag.start.y))
                    return
                }
                if let drag = mathDrag {
                    onMoveMath?(drag.id, CGPoint(x: drag.origin.x + location.x - drag.start.x, y: drag.origin.y + location.y - drag.start.y))
                    return
                }
                guard let drag = tableDrag else { return }
                onMoveTable?(drag.id, CGPoint(x: drag.origin.x + location.x - drag.start.x, y: drag.origin.y + location.y - drag.start.y))
            case .ended, .cancelled:
                container.canvas.panGestureRecognizer.isEnabled = true
                if let start = pastePress {
                    pastePress = nil
                    // Shown when the finger lifts where it was held (not after scrolling).
                    let end = recognizer.location(in: container)
                    if recognizer.state == .ended, hypot(end.x - start.x, end.y - start.y) < 12 {
                        if container.textEditor.editing != nil { container.textEditor.endEditing() }
                        container.pasteView.showMenu(at: container.convert(end, to: container.pasteView),
                                                     canvasPoint: canvasLocation(end, in: container))
                    }
                    return
                }
                if let drag = itemDrag {
                    itemDrag = nil
                    onItemMoved?(drag.id, drag.origin)
                    return
                }
                if let drag = mathDrag {
                    mathDrag = nil
                    onMathMoved?(drag.id, drag.origin)
                    return
                }
                guard let drag = tableDrag else { return }
                tableDrag = nil
                onTableMoved?(drag.id, drag.origin)
            default:
                break
            }
        }

        // MARK: Paste

        /// Whether a finger held at `point` (in the container; `location` in canvas
        /// points) is on an empty spot where the paste menu may open: not on a
        /// picture, text box, tape or other object, not on the lasso box or a
        /// handle, and not where a finger draws (finger drawing, the lasso or tape
        /// with a finger) or a tap places a stamp.
        func offersPasteMenu(at point: CGPoint, location: CGPoint, in container: CanvasContainerView) -> Bool {
            guard container.canvas.drawingPolicy != .anyInput, !fingerTools,
                  tools.current != .stamp,
                  container.pasteView.canPaste,
                  let hit = container.hitTest(point, with: nil), hit.isDescendant(of: container.canvas) else { return false }
            if texts.contains(where: { $0.frame.insetBy(dx: -8, dy: -8).contains(location) })
                || tapes.contains(where: { $0.contains(location) }) {
                return false
            }
            return true
        }

        /// Pastes what `pasteboard` holds centered on `point` (canvas points; the
        /// middle of the screen when nil): ink copied in OpenInk, else a picture,
        /// else text (or a link) as a text box. Each is one undo step.
        @discardableResult
        func paste(from pasteboard: UIPasteboard, at point: CGPoint?) -> Bool {
            guard let canvas = container?.canvas else { return false }
            let target = point ?? canvas.visibleCenter
            if LassoController.canPaste(from: pasteboard) {
                return lasso.paste(at: target, from: pasteboard)
            }
            if pasteboard.hasImages, let image = pasteboard.image {
                return onPaste?(.image(image), target) ?? false
            }
            if pasteboard.hasStrings, let string = pasteboard.string,
               !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return onPaste?(.text(string), target) ?? false
            }
            if pasteboard.hasURLs, let url = pasteboard.url {
                return onPaste?(.text(url.absoluteString), target) ?? false
            }
            return false
        }

        func installPaste(on container: CanvasContainerView) {
            container.pasteView.onPaste = { [weak self, weak container] point in
                guard let self, let container else { return }
                self.paste(from: container.pasteView.pasteboard, at: point)
            }
        }

        @objc private func tapOutside(_ recognizer: UITapGestureRecognizer) {
            guard let container else { return }
            let point = recognizer.location(in: container)
            if container.shapeEditor.isActive,
               container.shapeEditor.hitTest(container.convert(point, to: container.shapeEditor), with: nil) == nil {
                endShapeEdit()
            }
            // A tap ends text editing, or starts editing the text box under it.
            if container.textEditor.editing != nil {
                if !container.textEditor.contains(screenPoint: point) {
                    container.textEditor.endEditing()
                    container.pasteView.becomeFirstResponder()   // for ⌘V
                }
                return
            }
            let canvas = container.canvas
            let location = CGPoint(x: (point.x + canvas.contentOffset.x) / canvas.zoomScale,
                                   y: (point.y + canvas.contentOffset.y) / canvas.zoomScale)
            // The stamp tool places (or takes off) a stamp wherever it taps.
            if tools.current == .stamp {
                onStamp?(location)
                return
            }
            // Tapes cover everything, so a tap on one reveals or covers it first.
            if let tape = tapes.last(where: { $0.contains(location) }) {
                onToggleTape?(tape.id)
                return
            }
            if let text = texts.last(where: { $0.frame.insetBy(dx: -8, dy: -8).contains(location) }) {
                onEditText?(text.id)
                return
            }
            if let math = maths.last(where: { $0.frame.contains(location) }) {
                onOpenMath?(math.id)
                return
            }
            if let item = items.last(where: { $0.frame.contains(location) }) {
                onOpenItem?(item.id)
                return
            }
            if let table = tables.last(where: { $0.frame.contains(location) }) {
                onOpenTable?(table.id)
                return
            }
            guard container.selectionView.selection != nil else { return }
            if container.selectionView.hitTest(container.convert(point, to: container.selectionView), with: nil) == nil {
                onSelectImage?(nil)
            }
        }
        private var visiblePage = -1

        init(tools: ToolController, onChange: @escaping (PKDrawing) -> Void) {
            self.tools = tools
            self.onChange = onChange
        }

        func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
            lasso.canvasDidRender()
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // The lasso lifted its strokes off for a drag, or the stroke eraser is
            // mid-pass: not a change to the note (yet).
            if lasso.holdsChanges || erasingStrokes { return }
            drawingChanges += 1
            if !committingLasso, lasso.hasSelection { lasso.clear() }
            onChange(canvasView.drawing)
            minimap?.inkChanged(canvasView.drawing, style: canvasView.overrideUserInterfaceStyle)
            container?.zoomWindow?.mainDrawingChanged(canvasView.drawing)
            tools.refreshUndoState()
            // A new stroke (not undo/erase) makes its color a recent color.
            let count = canvasView.drawing.strokes.count
            if count > strokeCount {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-debugInkSequence") {
                    DispatchQueue.main.async { [tools] in DebugExportCompare.nextInk(tools) }
                }
                #endif
                tools.noteColorUsed()
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-debugInkFidelity"), let last = canvasView.drawing.strokes.last {
                    DebugInkFidelity.report(last)
                }
                #endif
                if !changingShape, liveShape == nil { rememberLook(of: canvasView) }
            }
            strokeCount = count
            // Any change but the shape's own (a new stroke, undo, erasing) ends the shape edit.
            // (While the pencil is still down after a snap, PencilKit may report the cancelled stroke.)
            if !changingShape, liveShape == nil { endShapeEdit() }
        }

        // MARK: Draw and hold → clean shape, then reshape it

        private let feedback = UICanvasFeedbackGenerator()
        /// Set while the shape code itself changes the drawing.
        private var changingShape = false
        private var shapeStyle: ShapeStyle?
        /// The shape while the pencil is still down after snapping.
        private var liveShape: (original: RecognizedShape, current: RecognizedShape, hold: Point, strokeCount: Int)?
        /// The placed shape being edited with handles: its stroke's index.
        private var selectedShape: (index: Int, shape: RecognizedShape, created: Date)?
        private var drawingBeforeShapeEdit: PKDrawing?

        func installShapeSnapping(on canvas: PKCanvasView) {
            let hold = HoldToSnapRecognizer(target: nil, action: nil)
            hold.delegate = self
            hold.onPencilDown = { [weak self] in self?.endShapeEdit() }
            hold.onHold = { [weak self, weak canvas] points, anchor in
                guard let self, let canvas else { return false }
                return self.snapLive(points.map { self.drawingPoint($0, canvas) }, hold: self.drawingPoint(anchor, canvas),
                                     feedbackAt: anchor, in: canvas)
            }
            hold.onAdjust = { [weak self, weak canvas] point in
                guard let self, let canvas else { return }
                self.adjustLive(to: self.drawingPoint(point, canvas))
            }
            hold.onAdjustEnded = { [weak self, weak canvas] point in
                guard let self, let canvas else { return }
                self.adjustLive(to: self.drawingPoint(point, canvas))
                self.placeLive(in: canvas)
            }
            hold.onAdjustCancelled = { [weak self] in
                self?.liveShape = nil
                self?.container?.shapeEditor.clear()
            }
            canvas.addGestureRecognizer(hold)
            if let editor = container?.shapeEditor {
                editor.onBegan = { [weak self] in
                    guard let self else { return }
                    tapeEdit != nil ? liftTape() : liftSelectedShape()
                }
                editor.onEnded = { [weak self] shape in
                    guard let self else { return }
                    tapeEdit != nil ? dropTape(shape) : dropSelectedShape(shape)
                }
            }
            feedback.prepare()
        }

        /// How the newest stroke of each pen and width looked, so a shape drawn
        /// with that pen looks the same.
        private var looks: [String: ShapeStyle.Sample] = [:]

        private func lookKey(_ tool: PKInkingTool) -> String { "\(tool.inkType.rawValue)|\(tool.width)" }

        private func rememberLook(of canvas: PKCanvasView) {
            guard let tool = canvas.tool as? PKInkingTool, let stroke = canvas.drawing.strokes.last,
                  stroke.ink.inkType == tool.inkType, let sample = ShapeStyle.Sample(stroke) else { return }
            looks[lookKey(tool)] = sample
        }

        /// The look of this pen: from a stroke just drawn with it, else the
        /// newest stroke in the note with the same ink, else a guess.
        private func sample(for tool: PKInkingTool, in canvas: PKCanvasView) -> ShapeStyle.Sample {
            if let look = looks[lookKey(tool)] { return look }
            if let stroke = canvas.drawing.strokes.last(where: { $0.ink.inkType == tool.inkType }),
               let sample = ShapeStyle.Sample(stroke) { return sample }
            return ShapeStyle.Sample(ink: tool.inkType, width: tool.width)
        }

        /// A point in the canvas view's coordinates → drawing coordinates.
        private func drawingPoint(_ point: CGPoint, _ canvas: PKCanvasView) -> Point {
            Point(x: point.x / canvas.zoomScale, y: point.y / canvas.zoomScale)
        }

        /// The shape's ink as PencilKit shows it on this paper, for the preview.
        private func previewColor(_ style: ShapeStyle, on canvas: PKCanvasView) -> UIColor {
            let color = canvas.overrideUserInterfaceStyle == .dark
                ? PKInkingTool.convertColor(style.ink.color, from: .light, to: .dark) : style.ink.color
            var alpha: CGFloat = 1
            color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
            return color.withAlphaComponent(alpha * style.sample.opacity)
        }

        /// The pencil is held still mid-stroke: if the stroke so far is a
        /// shape, PencilKit's stroke is dropped and the shape shown instead.
        private func snapLive(_ points: [Point], hold: Point, feedbackAt location: CGPoint, in canvas: PKCanvasView) -> Bool {
            guard AppSettings.shared.shapeSnapping, tools.currentInk != nil, let tool = canvas.tool as? PKInkingTool,
                  let shape = ShapeRecognizer.recognize(points) else { return false }
            endShapeEdit()
            let count = canvas.drawing.strokes.count
            // Cancels the stroke in progress.
            canvas.drawingGestureRecognizer.isEnabled = false
            canvas.drawingGestureRecognizer.isEnabled = true
            let style = ShapeStyle(ink: tool.ink, sample: sample(for: tool, in: canvas))
            shapeStyle = style
            liveShape = (shape, shape, hold, count)
            container?.shapeEditor.preview(shape, color: previewColor(style, on: canvas), width: style.width)
            feedback.alignmentOccurred(at: location)
            return true
        }

        private func adjustLive(to point: Point) {
            guard var live = liveShape, let style = shapeStyle, let canvas = container?.canvas else { return }
            live.current = live.original.dragged(from: live.hold, to: point)
            liveShape = live
            container?.shapeEditor.preview(live.current, color: previewColor(style, on: canvas), width: style.width)
        }

        /// The pencil lifted: the shape becomes a stroke and stays selected.
        private func placeLive(in canvas: PKCanvasView) {
            guard let live = liveShape, let style = shapeStyle else { return }
            liveShape = nil
            var before = canvas.drawing
            // In case PencilKit kept part of the cancelled stroke.
            if before.strokes.count > live.strokeCount { before.strokes.removeLast(before.strokes.count - live.strokeCount) }
            var after = before
            let created = Date.now
            after.strokes.append(style.stroke(live.current, creationDate: created))
            changingShape = true
            setDrawing(after, previous: before, on: canvas)
            changingShape = false
            selectedShape = (after.strokes.count - 1, live.current, created)
            container?.shapeEditor.select(live.current)
        }

        /// A handle or the shape's body is being dragged: lift the stroke off
        /// the canvas while the preview follows the finger.
        private func liftSelectedShape() {
            guard let selected = selectedShape, let canvas = container?.canvas,
                  canvas.drawing.strokes.indices.contains(selected.index) else { return endShapeEdit() }
            drawingBeforeShapeEdit = canvas.drawing
            var lifted = canvas.drawing
            lifted.strokes.remove(at: selected.index)
            changingShape = true
            canvas.drawing = lifted
            changingShape = false
            if let style = shapeStyle {
                container?.shapeEditor.preview(selected.shape, color: previewColor(style, on: canvas), width: style.width)
                container?.shapeEditor.select(selected.shape)
            }
        }

        private func dropSelectedShape(_ shape: RecognizedShape) {
            guard let selected = selectedShape, let before = drawingBeforeShapeEdit, let style = shapeStyle,
                  let canvas = container?.canvas else { return }
            drawingBeforeShapeEdit = nil
            changingShape = true
            if shape == selected.shape {
                // A tap without a change: put it back, nothing to undo.
                canvas.drawing = before
            } else {
                var after = before
                after.strokes[selected.index] = style.stroke(shape, creationDate: selected.created)
                canvas.drawing = before
                setDrawing(after, previous: before, on: canvas)
            }
            changingShape = false
            selectedShape = (selected.index, shape, selected.created)
            container?.shapeEditor.select(shape)
        }

        func endShapeEdit() {
            guard selectedShape != nil || liveShape != nil || drawingBeforeShapeEdit != nil || tapeEdit != nil else { return }
            if tapeEdit != nil {
                tapeEdit = nil
                container?.tapeLayer.hide([])
            }
            if let before = drawingBeforeShapeEdit, let canvas = container?.canvas {
                // Ended mid-drag: put the stroke back.
                drawingBeforeShapeEdit = nil
                changingShape = true
                canvas.drawing = before
                changingShape = false
            }
            selectedShape = nil
            liveShape = nil
            container?.shapeEditor.clear()
        }

        #if DEBUG
        /// `-debugUI shapeEdit` / `shapeResize`: places a rectangle as if drawn and held, then (resize) stretches it.
        func debugShapeEdit(resize: Bool, arc: Bool = false) {
            guard let canvas = container?.canvas, let tool = canvas.tool as? PKInkingTool else { return }
            let c = canvas.visibleCenter
            let rect = arc
                ? RecognizedShape.arc(center: Point(x: c.x, y: c.y + 100), radiusX: 150, radiusY: 200, rotation: 0, start: .pi, sweep: .pi)
                : RecognizedShape.polygon([Point(x: c.x - 150, y: c.y - 100), Point(x: c.x + 150, y: c.y - 100),
                                           Point(x: c.x + 150, y: c.y + 100), Point(x: c.x - 150, y: c.y + 100)])
            shapeStyle = ShapeStyle(ink: tool.ink, sample: sample(for: tool, in: canvas))
            liveShape = (rect, rect, Point(x: c.x + 150, y: c.y + 100), canvas.drawing.strokes.count)
            adjustLive(to: Point(x: c.x + 220, y: c.y + 140))
            placeLive(in: canvas)
            if !arc, let placed = selectedShape, case .polygon(let corners) = placed.shape,
               let stroke = canvas.drawing.strokes.last {
                // The placed stroke's control points, redrawn with a plain 4 pt black pen for the pixel
                // check (the debug canvas's tool may be see-through).
                let probe = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: stroke.path.map {
                    PKStrokePoint(location: $0.location, timeOffset: $0.timeOffset, size: CGSize(width: 4, height: 4),
                                  opacity: 1, force: 1, azimuth: 0, altitude: .pi / 3)
                }, creationDate: stroke.path.creationDate), transform: stroke.transform)
                let check = DebugSelfTest.shapeCorners(probe, corners: corners, pixels: true)
                print("[OpenInk] shape corners \(check.ok ? "PASS" : "FAIL"): \(check.detail)")
            }
            guard resize else { return }
            liftSelectedShape()
            dropSelectedShape(selectedShape!.shape.resized(anchor: Point(x: c.x + 220, y: c.y + 140),
                                                           to: Point(x: c.x - 300, y: c.y - 220)))
            let count = canvas.drawing.strokes.count
            let resized = canvas.drawing.strokes.last?.renderBounds.width.rounded() ?? 0
            canvas.undoManager?.undo()
            let undone = canvas.drawing.strokes.last?.renderBounds.width.rounded() ?? 0
            canvas.undoManager?.undo()
            let removed = canvas.drawing.strokes.count
            canvas.undoManager?.redo()
            canvas.undoManager?.redo()
            let ok = resized > undone && removed == count - 1 && canvas.drawing.strokes.count == count && selectedShape == nil
            print("[OpenInk] shape edit \(ok ? "PASS" : "FAIL"): width \(undone) → \(resized), undo twice leaves \(removed)/\(count) strokes, selection cleared \(selectedShape == nil)")
        }
        #endif

        // MARK: Lasso

        let lasso = LassoController()
        /// Set while a lasso edit replaces the drawing, so the selection stays.
        private var committingLasso = false

        private let lassoRecognizer = LassoRecognizer(target: nil, action: nil)
        /// The canvas's scrolling settings from before the lasso tool changed them.
        private var scrollTouchTypes: [NSNumber]?
        private var scrollMinimumTouches = 1

        /// With the lasso tool, the pencil (and a finger with finger drawing) draws
        /// OpenInk's lasso instead of PencilKit's, and doesn't scroll. The tape
        /// tool takes the same touches to draw cover tape, and the stroke eraser
        /// to erase (`eraserWatcher`).
        func configureLasso(active lassoActive: Bool, tape: Bool, strokeEraser: Bool, finger: Bool, canvas: PKCanvasView) {
            let pan = canvas.panGestureRecognizer
            let active = lassoActive || tape || strokeEraser
            // Switched away from the stroke eraser mid-stroke (the pencil's squeeze): keep what it took.
            if !strokeEraser { finishStrokeErasing(commit: true) }
            if active {
                if scrollTouchTypes == nil {
                    scrollTouchTypes = pan.allowedTouchTypes
                    scrollMinimumTouches = pan.minimumNumberOfTouches
                }
                let types = finger
                    ? [NSNumber(value: UITouch.TouchType.pencil.rawValue), NSNumber(value: UITouch.TouchType.direct.rawValue)]
                    : [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
                lassoRecognizer.allowedTouchTypes = types
                tapeRecognizer.allowedTouchTypes = types
                pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
                pan.minimumNumberOfTouches = finger ? 2 : scrollMinimumTouches
            } else if let types = scrollTouchTypes {
                pan.allowedTouchTypes = types
                pan.minimumNumberOfTouches = scrollMinimumTouches
                scrollTouchTypes = nil
            }
            lassoRecognizer.isEnabled = lassoActive
            tapeRecognizer.isEnabled = tape
            fingerTools = active && finger
            // PencilKit's repeated-tap menu (Select All, Insert Space) would open
            // over stamps and tapes being tapped.
            if pencilKitTapMenu != !tape {
                pencilKitTapMenu = !tape
                setPencilKitTapMenu(enabled: !tape, in: canvas)
            }
            gatePencilKitTapMenu(in: canvas)
            if canvas.drawingGestureRecognizer.isEnabled == active { canvas.drawingGestureRecognizer.isEnabled = !active }
        }

        private var pencilKitTapMenu = true
        /// A finger draws the lasso or tape (no touch-and-hold paste then).
        private var fingerTools = false

        private func setPencilKitTapMenu(enabled: Bool, in view: UIView) {
            for recognizer in view.gestureRecognizers ?? [] where recognizer.name == "com.apple.PencilKit.progressiveTaps" {
                if recognizer.isEnabled != enabled { recognizer.isEnabled = enabled }
            }
            for sub in view.subviews { setPencilKitTapMenu(enabled: enabled, in: sub) }
        }

        // MARK: Cover tape

        private let tapeRecognizer = TapeRecognizer(target: nil, action: nil)
        let eraserWatcher = EraserWatcher(target: nil, action: nil)
        let eraserHover = UIHoverGestureRecognizer()

        /// Tapes and stamps the eraser touches along `points` (canvas points):
        /// those the tip, the eraser's width across, reaches.
        func erasedMarks(along points: [CGPoint]) -> Set<BlockID> {
            guard !points.isEmpty else { return [] }
            let radius = tools.eraserWidth / 2
            let hit = tapes.filter { tape in
                let path = points.map { Point(x: $0.x - tape.origin.x, y: $0.y - tape.origin.y) }
                return EraserGeometry.touches(path: path, radius: radius, line: tape.content.points, halfWidths: [tape.content.width / 2])
            }
            let stamps = items.filter { item in
                item.content.isStamp && points.contains { item.frame.insetBy(dx: -radius, dy: -radius).contains($0) }
            }
            return Set(hit.map(\.id) + stamps.map(\.id))
        }

        // MARK: Stroke eraser

        /// The stroke eraser's pass under way, and how many of the touch's points it has taken.
        private var strokeEraser: StrokeEraser?
        private var strokeEraserPoints = 0
        /// Set while the stroke eraser shows strokes going mid-pass.
        private var erasingStrokes = false
        /// Counts reported drawing changes (so a commit that PencilKit doesn't report can be).
        private(set) var drawingChanges = 0

        /// With the stroke eraser, removes the strokes the tip has touched along
        /// `points` (the touch's points so far, canvas points) since the last call.
        func eraseStrokes(along points: [CGPoint]) {
            guard tools.current == .eraser, tools.settings.eraser.mode == .stroke,
                  let canvas = container?.canvas, !points.isEmpty else { return }
            let eraser = strokeEraser ?? StrokeEraser(canvas.drawing)
            if strokeEraser == nil {
                strokeEraser = eraser
                strokeEraserPoints = 0
            }
            // From the last point already taken, so the path has no gaps.
            let path = Array(points[max(min(strokeEraserPoints, points.count) - 1, 0)...])
            strokeEraserPoints = points.count
            guard eraser.erase(along: path, width: tools.eraserWidth) else { return }
            let live = eraser.drawing
            erasingStrokes = true
            canvas.drawing = live
            erasingStrokes = false
            container?.zoomWindow?.mainDrawingChanged(live)
        }

        /// Ends the stroke eraser's pass: keeps what it took as one undo step,
        /// or puts it all back (`commit` false: the touch was cancelled).
        func finishStrokeErasing(commit: Bool) {
            guard let eraser = strokeEraser else { return }
            strokeEraser = nil
            strokeEraserPoints = 0
            guard eraser.erasedCount > 0, let canvas = container?.canvas else { return }
            if commit {
                let changes = drawingChanges
                setDrawing(eraser.drawing, previous: eraser.original, on: canvas)
                // The canvas already showed this drawing: report it if PencilKit didn't.
                if drawingChanges == changes { canvasViewDrawingDidChange(canvas) }
            } else {
                erasingStrokes = true
                canvas.drawing = eraser.original
                erasingStrokes = false
                container?.zoomWindow?.mainDrawingChanged(eraser.original)
            }
        }

        private weak var zoomEraserWindow: ZoomWindow?

        /// The zoom window's panel erases through the same code as the page.
        func configureZoomEraser(_ window: ZoomWindow, eraser: Bool, strokeEraser: Bool, touches: [NSNumber]) {
            if zoomEraserWindow !== window {
                zoomEraserWindow = window
                window.eraserWatcher.onMove = eraserWatcher.onMove
                window.eraserWatcher.onEnd = eraserWatcher.onEnd
                window.eraserWatcher.onCancel = eraserWatcher.onCancel
                window.eraserHover.addTarget(self, action: #selector(eraserHoveredInZoomWindow(_:)))
            }
            window.configureEraser(enabled: eraser, strokeEraser: strokeEraser, touches: touches)
        }

        @objc private func eraserHovered(_ recognizer: UIHoverGestureRecognizer) {
            guard let container else { return }
            let hovering = recognizer.state == .began || recognizer.state == .changed
            eraserHovering(atCanvas: hovering ? canvasLocation(recognizer.location(in: container), in: container) : nil)
        }

        @objc private func eraserHoveredInZoomWindow(_ recognizer: UIHoverGestureRecognizer) {
            guard let window = container?.zoomWindow else { return }
            let hovering = recognizer.state == .began || recognizer.state == .changed
            eraserHovering(atCanvas: hovering ? window.canvasPoint(recognizer.location(in: window.panel)) : nil)
        }

        /// The pencil hovers with the eraser at `point` (canvas points), or has
        /// gone (nil): the tapes and stamps it would take fade, and the ring shows its size.
        func eraserHovering(atCanvas point: CGPoint?) {
            guard let container else { return }
            if let point {
                container.tapeLayer.markErasing(erasedMarks(along: [point]))
                showEraserCursor(atCanvas: point)
            } else {
                container.tapeLayer.markErasing([])
                hideEraserCursor()
            }
        }

        /// A ring as wide as the eraser erases, centred on `point` (canvas
        /// points): on the page, and in the zoom window when it shows the spot.
        /// PencilKit shows no size for its eraser.
        func showEraserCursor(atCanvas point: CGPoint) {
            guard let container, tools.current == .eraser else { return hideEraserCursor() }
            let canvas = container.canvas
            let width = tools.eraserWidth
            // In the drawing's points, so it grows with the zoom like ink.
            container.eraserCursor.show(at: CGPoint(x: point.x * canvas.zoomScale - canvas.contentOffset.x,
                                                    y: point.y * canvas.zoomScale - canvas.contentOffset.y),
                                        diameter: width * canvas.zoomScale)
            container.zoomWindow?.showEraserCursor(atCanvas: point, width: width)
        }

        func hideEraserCursor() {
            container?.eraserCursor.hide()
            container?.zoomWindow?.hideEraserCursor()
        }
        /// A tape snapped to a shape while the touch is still down.
        private var tapeShape: (original: RecognizedShape, current: RecognizedShape, hold: Point)?
        /// A placed tape shape with handles, as a pen's shape gets.
        private(set) var tapeEdit: (id: BlockID, shape: RecognizedShape, width: CGFloat, color: String)?

        /// A handle or the body of a tape shape is being dragged: the editor previews it.
        private func liftTape() {
            guard let edit = tapeEdit, let container else { return }
            container.tapeLayer.hide([edit.id])
            let color = UIColor(hexRGBA: edit.color) ?? .systemOrange
            container.shapeEditor.preview(edit.shape, color: color, width: edit.width)
            container.shapeEditor.select(edit.shape)
        }

        private func dropTape(_ shape: RecognizedShape) {
            guard var edit = tapeEdit else { return }
            if shape != edit.shape {
                onReshapeTape?(edit.id, ShapeRecognizer.outline(of: shape).map { CGPoint(x: $0.x, y: $0.y) })
                edit.shape = shape
                tapeEdit = edit
            }
            container?.tapeLayer.hide([])
            container?.shapeEditor.select(shape)
        }

        private func showTapeShape(_ shape: RecognizedShape, in container: CanvasContainerView) {
            let outline = ShapeRecognizer.outline(of: shape).map { CGPoint(x: $0.x, y: $0.y) }
            container.tapeLayer.drawLive(outline, width: tools.currentWidth, color: tools.currentInk?.color ?? TapeContent.colors[0])
        }

        func installTape(on container: CanvasContainerView) {
            let toCanvas: (CGPoint) -> CGPoint = { [weak container] point in
                guard let canvas = container?.canvas else { return point }
                return CGPoint(x: (point.x + canvas.contentOffset.x) / canvas.zoomScale, y: (point.y + canvas.contentOffset.y) / canvas.zoomScale)
            }
            tapeRecognizer.toCanvas = toCanvas
            tapeRecognizer.onMove = { [weak self, weak container] points in
                guard let self, tools.current == .tape else { return }
                container?.tapeLayer.drawLive(points.isEmpty ? nil : points, width: tools.currentWidth, color: tools.currentInk?.color ?? TapeContent.colors[0])
            }
            tapeRecognizer.onEnd = { [weak self] points in
                guard let self else { return }
                // A stamp tap that slid a little still places a stamp, where it lifted.
                if tools.current == .stamp {
                    if let last = points.last { onStamp?(last) }
                    return
                }
                _ = onAddTape?(points, tools.currentWidth, tools.currentInk?.color ?? TapeContent.colors[0])
            }
            tapeRecognizer.onStart = { [weak self] in self?.endShapeEdit() }
            // Finger taps are handled by `tapOutside`, which works with any tool.
            tapeRecognizer.onTap = { [weak self] point, pencil in
                guard let self else { return }
                if tools.current == .stamp {
                    onStamp?(point)
                    return
                }
                guard pencil, let tape = tapes.last(where: { $0.contains(point) }) else { return }
                onToggleTape?(tape.id)
            }
            // Hold still mid-stroke for a shape, as with the pens.
            tapeRecognizer.onHold = { [weak self, weak container] points, hold in
                guard let self, let container, tools.current == .tape, AppSettings.shared.shapeSnapping,
                      let shape = ShapeRecognizer.recognize(points.map { Point(x: $0.x, y: $0.y) }) else { return false }
                let at = Point(x: hold.x, y: hold.y)
                tapeShape = (shape, shape, at)
                showTapeShape(shape, in: container)
                let zoom = container.canvas.zoomScale
                feedback.alignmentOccurred(at: CGPoint(x: hold.x * zoom, y: hold.y * zoom))
                return true
            }
            tapeRecognizer.onAdjust = { [weak self, weak container] point in
                guard let self, let container, var live = tapeShape else { return }
                live.current = live.original.dragged(from: live.hold, to: Point(x: point.x, y: point.y))
                tapeShape = live
                showTapeShape(live.current, in: container)
            }
            tapeRecognizer.onAdjustEnded = { [weak self, weak container] in
                guard let self, let live = tapeShape else { return }
                tapeShape = nil
                container?.tapeLayer.drawLive(nil, width: 0, color: "")
                let outline = ShapeRecognizer.outline(of: live.current).map { CGPoint(x: $0.x, y: $0.y) }
                let color = tools.currentInk?.color ?? TapeContent.colors[0]
                // Like a pen's shape: placed with handles to resize or move it.
                if let id = onAddTape?(outline, tools.currentWidth, color) {
                    tapeEdit = (id, live.current, tools.currentWidth, color)
                    container?.shapeEditor.select(live.current)
                }
            }
            tapeRecognizer.onAdjustCancelled = { [weak self, weak container] in
                self?.tapeShape = nil
                container?.tapeLayer.drawLive(nil, width: 0, color: "")
            }
            tapeRecognizer.isEnabled = false
            tapeRecognizer.cancelsTouchesInView = true
            container.canvas.addGestureRecognizer(tapeRecognizer)

            eraserWatcher.toCanvas = toCanvas
            eraserWatcher.cancelsTouchesInView = false
            eraserWatcher.delaysTouchesBegan = false
            eraserWatcher.delaysTouchesEnded = false
            eraserWatcher.delegate = self
            eraserWatcher.isEnabled = false
            // While erasing, tapes and stamps it passed over fade, as PencilKit's
            // strokes do; they go when the touch lifts.
            eraserWatcher.onMove = { [weak self, weak container] points in
                guard let self else { return }
                eraseStrokes(along: points)
                container?.tapeLayer.markErasing(erasedMarks(along: points))
                if let last = points.last { showEraserCursor(atCanvas: last) } else { hideEraserCursor() }
            }
            eraserWatcher.onEnd = { [weak self, weak container] points in
                guard let self else { return }
                eraseStrokes(along: points)
                container?.tapeLayer.markErasing([])
                hideEraserCursor()
                // Strokes and tapes registered in the same event: one undo step.
                finishStrokeErasing(commit: true)
                let ids = erasedMarks(along: points)
                if !ids.isEmpty { onEraseTapes?(ids) }
                // After PencilKit has finished this stroke's erasing (pixel eraser).
                DispatchQueue.main.async { [weak self] in self?.tools.eraserStrokeEnded() }
            }
            eraserWatcher.onCancel = { [weak self, weak container] in
                container?.tapeLayer.markErasing([])
                self?.hideEraserCursor()
                self?.finishStrokeErasing(commit: false)
            }
            container.canvas.addGestureRecognizer(eraserWatcher)
            // A hovering pencil (Apple Pencil Pro, 2nd generation) shows what the eraser would take.
            eraserHover.addTarget(self, action: #selector(eraserHovered(_:)))
            eraserHover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            eraserHover.isEnabled = false
            container.canvas.addGestureRecognizer(eraserHover)
        }

        #if DEBUG
        /// `-debugUI tapeErase`: the eraser hovering over the first tape and a
        /// stamp, through the same hit test a hovering pencil uses.
        func debugEraserHover() {
            tools.select(.eraser)
            guard let container, let tape = tapes.first else { print("[OpenInk] eraser hover FAIL: no tape"); return }
            let point = CGPoint(x: tape.origin.x + tape.content.points[0].x + 20, y: tape.origin.y + tape.content.points[0].y)
            var ids = erasedMarks(along: [point])
            if let stamp = items.first(where: \.content.isStamp) { ids.formUnion(erasedMarks(along: [CGPoint(x: stamp.frame.midX, y: stamp.frame.midY)])) }
            container.tapeLayer.markErasing(ids)
            print("[OpenInk] eraser hover \(ids.contains(tape.id) && ids.count == 2 ? "PASS" : "FAIL"): marked \(ids.count) of \(tapes.count) tapes + stamp")
        }

        /// `-debugUI blockTapMenu`: lists the canvas's gesture recognizers and
        /// checks that PencilKit's repeated-tap menu waits for `blockTapGate`,
        /// which claims a finger tap on a sticky note but not on empty canvas.
        func debugBlockTapMenu() {
            guard let container else { return }
            tools.select(.pen)
            DispatchQueue.main.async { [self] in
                @MainActor func dump(_ view: UIView, depth: Int) {
                    for recognizer in view.gestureRecognizers ?? [] {
                        let types = recognizer.allowedTouchTypes.map(\.intValue)
                        print("[OpenInk] block tap menu recognizer: \(String(repeating: "  ", count: depth))\(type(of: view)) "
                              + "\(type(of: recognizer)) name=\(recognizer.name ?? "-") enabled=\(recognizer.isEnabled) touches=\(types)")
                    }
                    for sub in view.subviews { dump(sub, depth: depth + 1) }
                }
                dump(container, depth: 0)
                let canvas = container.canvas
                let menus = Self.pencilKitTapMenuRecognizers(in: canvas)
                let gated = menus.allSatisfy { gatedPencilKitRecognizers.contains(ObjectIdentifier($0)) }
                let toScreen: (CGPoint) -> CGPoint = { CGPoint(x: $0.x * canvas.zoomScale - canvas.contentOffset.x,
                                                               y: $0.y * canvas.zoomScale - canvas.contentOffset.y) }
                guard let sticky = items.first else { print("[OpenInk] block tap menu FAIL: no sticky note"); return }
                let onSticky = consumesFingerTap(at: toScreen(CGPoint(x: sticky.frame.midX, y: sticky.frame.midY)), in: container)
                let empty = toScreen(CGPoint(x: sticky.frame.midX, y: sticky.frame.maxY + 250))
                let onEmpty = consumesFingerTap(at: empty, in: container)
                let attached = blockTapGate.view === container && blockTapGate.isEnabled
                let enabled = menus.allSatisfy(\.isEnabled)
                let ok = !menus.isEmpty && gated && enabled && attached && onSticky && !onEmpty
                let hosts = menus.map { "\(type(of: $0)) on \($0.view.map { String(describing: type(of: $0)) } ?? "-")" }
                print("[OpenInk] block tap menu \(ok ? "PASS" : "FAIL"): \(menus.count) progressiveTaps recognizers "
                      + "(\(hosts.joined(separator: ", "))), wait for gate \(gated), enabled with pen \(enabled), "
                      + "gate attached \(attached), tap on sticky claimed \(onSticky), tap on empty canvas claimed \(onEmpty)")
            }
        }

        /// `-debugUI tapeShape`: a wobbly circle and a wobbly line drawn with
        /// tape and held, through the same callbacks a touch uses.
        func debugTapeShapes() {
            guard let canvas = container?.canvas else { return }
            let c = canvas.visibleCenter
            let circle = (0...60).map { i -> CGPoint in
                let a = Double(i) / 60 * 2 * .pi, r = 110 + 7 * sin(Double(i) * 1.7)
                return CGPoint(x: c.x - 300 + r * cos(a), y: c.y - 180 + r * sin(a))
            }
            let line = (0...40).map { i in CGPoint(x: c.x + 50 + Double(i) * 8, y: c.y - 250 + 6 * sin(Double(i))) }
            for points in [circle, line] {
                guard tapeRecognizer.onHold?(points, points.last!) == true else { print("[OpenInk] tape shape FAIL: no shape"); continue }
                tapeRecognizer.onAdjust?(CGPoint(x: points.last!.x + 20, y: points.last!.y))
                tapeRecognizer.onAdjustEnded?()
            }
            print("[OpenInk] tape shape: \(tapes.count) tapes")
        }
        #endif

        func installLasso(on container: CanvasContainerView) {
            lasso.canvas = container.canvas
            lasso.attach(to: container.lassoView)
            lassoRecognizer.lassoView = container.lassoView
            lasso.objectFrames = { [weak self] in
                guard let self else { return [] }
                return images.map { (LassoObjectKind.image, $0.id, $0.bounds) }
                    + texts.map { (LassoObjectKind.text, $0.id, $0.frame) }
                    + tables.map { (LassoObjectKind.table, $0.id, $0.frame) }
                    + maths.map { (LassoObjectKind.math, $0.id, $0.frame) }
                    + items.map { (LassoObjectKind.item, $0.id, $0.frame) }
                    + tapes.map { (LassoObjectKind.tape, $0.id, $0.frame) }
            }
            lasso.previewObjects = { [weak container] objects, transform in
                container?.imageView.preview(objects.images, transform: transform)
                container?.textLayer.preview(objects.texts, transform: transform)
                container?.tableLayer.preview(objects.tables, transform: transform)
                container?.mathLayer.preview(objects.maths, transform: transform)
                container?.itemLayer.preview(objects.items, transform: transform)
                container?.tapeLayer.preview(objects.tapes.union(objects.items), transform: transform)
            }
            lasso.transformObjects = { [weak self] objects, transform in self?.onTransformObjects?(objects, transform) }
            lasso.deleteObjects = { [weak self] objects in self?.onDeleteObjects?(objects) }
            lasso.penSwatches = { [weak self] in
                guard let pen = self?.tools.settings.pen else { return ToolPalette.penDefaults }
                var colors = pen.swatches
                for hex in pen.recent where !colors.contains(hex) && colors.count < 10 { colors.append(hex) }
                return colors
            }
            lasso.penWidths = { [weak self] type in
                let pen = self?.tools.settings.pen
                let range = PKInk.InkType(type).validWidthRange
                return (pen?.widths ?? ToolPalette.widths(for: .pen, inkType: type))
                    .map { min(max($0, range.lowerBound), range.upperBound) }
            }
            lasso.displayColor = { [weak container] hex in
                let color = UIColor(hexRGBA: hex) ?? .black
                let dark = container?.canvas.overrideUserInterfaceStyle == .dark
                return dark ? PKInkingTool.convertColor(color, from: .light, to: .dark) : color
            }
            tools.pasteInk = { [weak self] in self?.lasso.paste() }
            lassoRecognizer.isEnabled = false
            lassoRecognizer.cancelsTouchesInView = true
            container.canvas.addGestureRecognizer(lassoRecognizer)
            lasso.commit = { [weak self, weak container] drawing, previous in
                guard let self, let canvas = container?.canvas else { return }
                self.committingLasso = true
                self.setDrawing(drawing, previous: previous, on: canvas)
                self.committingLasso = false
            }
        }

        /// Shows `drawing` and registers going back to `previous` as one undo step.
        func setDrawing(_ drawing: PKDrawing, previous: PKDrawing, on canvas: PKCanvasView) {
            canvas.drawing = drawing
            canvas.undoManager?.registerUndo(withTarget: canvas) { [weak self] canvas in
                MainActor.assumeIsolated {
                    self?.endShapeEdit()
                    self?.setDrawing(previous, previous: drawing, on: canvas)
                }
            }
            tools.refreshUndoState()
        }

        var strokeCount = 0

        // MARK: Finger taps: two fingers = undo, three fingers = redo

        func installFingerTaps(on view: UIView) {
            let undoTap = UITapGestureRecognizer(target: self, action: #selector(twoFingerTap))
            undoTap.numberOfTouchesRequired = 2
            let redoTap = UITapGestureRecognizer(target: self, action: #selector(threeFingerTap))
            redoTap.numberOfTouchesRequired = 3

            for tap in [undoTap, redoTap] {
                // Fingers only; Apple Pencil keeps drawing.
                tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
                tap.cancelsTouchesInView = false
                tap.delegate = self
                view.addGestureRecognizer(tap)
            }
            // Fingers rarely land together: don't undo when a third finger
            // arrives a moment after the first two.
            undoTap.require(toFail: redoTap)
        }

        @objc private func twoFingerTap(_ recognizer: UITapGestureRecognizer) {
            guard AppSettings.shared.fingerTapUndo, !viewportJustMoved else { return }
            tools.undoFromGesture()
        }

        @objc private func threeFingerTap(_ recognizer: UITapGestureRecognizer) {
            guard AppSettings.shared.fingerTapUndo, !viewportJustMoved else { return }
            tools.redoFromGesture()
        }

        /// When the note last scrolled or zoomed.
        private var lastViewportChange: CFTimeInterval = 0

        /// A short pinch or two-finger drag can still pass as a tap (the
        /// fingers barely move), which would undo the last change, such as
        /// resizing a picture. A real tap never moves the note, so a tap
        /// while the note is moving, or right after, is ignored.
        private var viewportJustMoved: Bool {
            CACurrentMediaTime() - lastViewportChange < 0.5
        }

        /// Let taps be recognized alongside the canvas's pan and pinch; a
        /// finger that moves makes the tap fail, so zooming never undoes.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if scrollView.isTracking || scrollView.isDecelerating || scrollView.isZooming {
                lastViewportChange = CACurrentMediaTime()
            }
            container?.syncPaper()
            reportViewport()
            reportVisiblePage(scrollView)
        }

        private func reportVisiblePage(_ scrollView: UIScrollView) {
            guard let pages = container?.pages, let onVisiblePage, scrollView.zoomScale > 0 else { return }
            let middle = (scrollView.contentOffset.y + scrollView.bounds.height / 2) / scrollView.zoomScale
            let page = pages.layout.pageIndex(atY: middle, pageCount: pages.count)
            if page != visiblePage {
                visiblePage = page
                onVisiblePage(page)
            }
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            lastViewportChange = CACurrentMediaTime()
            container?.centerPages()
            container?.syncPaper()
            if scrollView.isZooming { onZoom?(scrollView.zoomScale) }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            onZoom?(nil)
        }

        // Apple Pencil double-tap and squeeze follow the user's system setting.
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            tools.perform(UIPencilInteraction.preferredTapAction, at: paletteLocation(tap.hoverPose))
        }

        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            guard squeeze.phase == .ended else { return }
            tools.perform(UIPencilInteraction.preferredSqueezeAction, at: paletteLocation(squeeze.hoverPose))
        }

        /// The pencil's hover point, or the middle of the canvas when it isn't hovering.
        private func paletteLocation(_ pose: UIPencilHoverPose?) -> CGPoint? {
            if let pose { return pose.location }
            guard let container else { return nil }
            return CGPoint(x: container.bounds.midX, y: container.bounds.midY)
        }
    }
}

final class CanvasContainerView: UIView {
    /// GPU renderer when Metal is available, CPU fallback otherwise.
    let paperView: any PaperBackground = PaperMetalView.make() ?? PaperView()
    let pdfView = PDFPagesView()
    let imageView = ImageLayerView()
    let textLayer = TextLayerView()
    let tableLayer = TableLayerView()
    let mathLayer = MathLayerView()
    let itemLayer = ItemLayerView()
    let canvas = PKCanvasView()
    /// Cover tapes, above the ink.
    let tapeLayer = TapeLayerView()
    /// Fades and tints ink during audio playback (0031).
    let audioLayer = AudioInkLayerView()
    let frameLayer = FrameLayerView()
    let shapeEditor = ShapeEditView()
    let lassoView = LassoView()
    let selectionView = ImageSelectionView()
    let textEditor = TextEditingView()
    /// Paste's edit menu and ⌘V (takes no touches).
    let pasteView = CanvasPasteView()
    /// The eraser's size around the pencil tip while erasing or hovering (takes no touches).
    let eraserCursor = EraserCursorView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        for view in [paperView, pdfView, imageView, tableLayer, itemLayer, mathLayer, textLayer, canvas, audioLayer, tapeLayer, frameLayer, shapeEditor, lassoView, selectionView, textEditor, pasteView, eraserCursor] as [UIView] {
            view.frame = bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
        }
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .default
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.contentSize = InfiniteCanvasView.canvasSize
        canvas.minimumZoomScale = 0.1
        canvas.maximumZoomScale = 8
        canvas.showsHorizontalScrollIndicator = false
        canvas.showsVerticalScrollIndicator = false
        textEditor.onLayout = { [weak self] in self?.revealTextEditor() }
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Keyboard

    /// Top of the on-screen keyboard in this view, or nil when it's hidden.
    private var keyboardTop: CGFloat?

    @objc private func keyboardChanged(_ notification: Notification) {
        guard notification.name != UIResponder.keyboardWillHideNotification,
              let end = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window else {
            keyboardTop = nil
            return
        }
        let frame = convert(end, from: window.screen.coordinateSpace)
        keyboardTop = frame.minY < bounds.maxY && frame.height > 0 ? frame.minY : nil
        revealTextEditor()
    }

    /// Scrolls the note so the text box being typed in stays above the keyboard.
    private func revealTextEditor() {
        guard let keyboardTop, let editing = textEditor.editingFrame else { return }
        let margin: CGFloat = 24
        let overlap = editing.maxY + margin - keyboardTop
        guard overlap > 0 else { return }
        // Don't push the top of the box under the navigation bar.
        let shift = min(overlap, max(editing.minY - safeAreaInsets.top - margin, 0))
        guard shift > 0 else { return }
        let maxY = canvas.contentSize.height + canvas.contentInset.bottom - canvas.bounds.height
        let y = min(canvas.contentOffset.y + shift, max(maxY, canvas.contentOffset.y))
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: y), animated: false)
        syncPaper()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        centerPages()
        syncPaper()
        zoomWindow?.layoutPanel()
    }

    private(set) var zoomWindow: ZoomWindow?

    func setZoomWindow(_ on: Bool) {
        if on, zoomWindow == nil {
            let window = ZoomWindow(container: self)
            zoomWindow = window
            // Start in the middle of what's visible above the panel.
            let visible = CGPoint(x: bounds.midX, y: (bounds.height - ZoomWindow.panelHeight) / 2)
            window.attach(startingAt: CGPoint(x: (visible.x + canvas.contentOffset.x) / canvas.zoomScale,
                                              y: (visible.y + canvas.contentOffset.y) / canvas.zoomScale))
        } else if !on, let window = zoomWindow {
            window.detach()
            zoomWindow = nil
        }
    }

    private(set) var pages: PaperPages?

    /// Switches between an endless canvas and a column of pages, and grows
    /// the scrollable area as pages are added.
    func apply(_ pages: PaperPages?) {
        guard pages != self.pages else { return }
        self.pages = pages
        paperView.pages = pages
        if let pages {
            let size = pages.layout.contentSize(pageCount: pages.count)
            canvas.minimumZoomScale = 0.3
            canvas.maximumZoomScale = 6
            canvas.contentSize = CGSize(width: size.width * canvas.zoomScale, height: size.height * canvas.zoomScale)
            centerPages()
        } else {
            canvas.minimumZoomScale = 0.1
            canvas.maximumZoomScale = 8
            canvas.contentSize = InfiniteCanvasView.canvasSize
        }
        syncPaper()
    }

    /// Keeps a page column narrower than the screen in the middle, and the
    /// first page clear of the navigation bar the editor extends under.
    func centerPages() {
        guard pages != nil else { return }
        let side = max((bounds.width - canvas.contentSize.width) / 2, 0)
        let inset = UIEdgeInsets(top: safeAreaInsets.top, left: side, bottom: safeAreaInsets.bottom, right: side)
        if canvas.contentInset != inset {
            canvas.contentInset = inset
        }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        centerPages()
    }

    /// Zooms so a page fills the width (up to 125%), showing the first page.
    func fitPageWidth() {
        guard let pages, bounds.width > 0 else { return }
        let width = pages.layout.contentSize(pageCount: pages.count).width
        canvas.zoomScale = min(bounds.width / width, 1.25)
        centerPages()
        canvas.contentOffset = CGPoint(x: -canvas.contentInset.left, y: -canvas.contentInset.top + DebugLaunch.scrollY)
        syncPaper()
    }

    func apply(_ command: CanvasViewCommand.Kind) {
        switch command {
        case .fitInk:
            let ink = canvas.drawing.bounds
            guard !ink.isEmpty else { return }
            apply(.fit(ink.insetBy(dx: -60, dy: -60)))
        case .fit(let target):
            guard !target.isEmpty, bounds.width > 0 else { return }
            // Page notes keep the safe area in the content inset; infinite notes extend under the bars.
            let visible = bounds.inset(by: pages == nil ? safeAreaInsets : canvas.contentInset)
            let zoom = min(max(min(visible.width / target.width, visible.height / target.height), canvas.minimumZoomScale), 2)
            // Not animated: the paper follows scroll callbacks, which an
            // animated offset change doesn't send frame by frame.
            canvas.zoomScale = zoom
            centerPages()
            canvas.contentOffset = CGPoint(x: target.midX * zoom - visible.midX, y: target.midY * zoom - visible.midY)
            syncPaper()
        case .center(let point):
            canvas.contentOffset = CGPoint(x: point.x * canvas.zoomScale - bounds.width / 2,
                                           y: point.y * canvas.zoomScale - bounds.height / 2)
            syncPaper()
        case .actualSize:
            let center = CGPoint(x: (canvas.contentOffset.x + bounds.width / 2) / canvas.zoomScale,
                                 y: (canvas.contentOffset.y + bounds.height / 2) / canvas.zoomScale)
            canvas.zoomScale = 1
            centerPages()
            canvas.contentOffset = CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2)
            syncPaper()
        }
    }

    /// Shows the top of `page` just below the navigation bar, keeping the zoom.
    func scroll(toPage page: Int) {
        guard let pages else { return }
        let top = CGFloat(pages.layout.frame(ofPage: page).minY - pages.layout.gap / 2) * canvas.zoomScale
        let maxY = max(canvas.contentSize.height + canvas.contentInset.bottom - canvas.bounds.height, -canvas.contentInset.top)
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: min(max(top - canvas.contentInset.top, -canvas.contentInset.top), maxY)),
                                animated: false)
        syncPaper()
    }

    func syncPaper() {
        paperView.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        pdfView.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        imageView.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        selectionView.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        textLayer.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        tableLayer.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        mathLayer.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        itemLayer.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        tapeLayer.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        audioLayer.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        frameLayer.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        shapeEditor.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        lassoView.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        textEditor.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
        zoomWindow?.follow()
    }

    /// Applies the sheet. Ink appearance follows the sheet, not the system:
    /// on a dark sheet PencilKit shows black ink as white, and vice versa.
    func apply(_ paper: PaperStyle) {
        paperView.paper = paper
        canvas.overrideUserInterfaceStyle = paper.inkStyle
        audioLayer.paperColor = paper.uiColor
        audioLayer.inkStyle = paper.inkStyle
    }
}

/// Recognizes a one-finger tap where `consumes` says OpenInk acts on it (see
/// `Coordinator.blockTapGate`); fails at once anywhere else, or when the finger
/// moves or a second one lands. It never blocks or is blocked by other
/// recognizers and passes every touch on.
final class BlockTapGate: UIGestureRecognizer {
    /// Whether a tap at a point in the recognizer's view is OpenInk's.
    var consumes: ((CGPoint) -> Bool)?
    private var start: CGPoint = .zero

    init() {
        super.init(target: nil, action: nil)
        name = "io.github.jangmyun.openink.blockTapGate"
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else { return }
        guard numberOfTouches == 1, touches.count == 1, let touch = touches.first, let view,
              consumes?(touch.location(in: view)) == true else {
            state = .failed
            return
        }
        start = touch.location(in: view)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, let touch = touches.first, let view else { return }
        let location = touch.location(in: view)
        if hypot(location.x - start.x, location.y - start.y) > 12 { state = .failed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible { state = .ended }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible { state = .failed }
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

struct DrawingReplacement: Equatable {
    let id = UUID()
    let drawing: PKDrawing
}

struct PageJump: Equatable {
    let id = UUID()
    let page: Int
}

struct CanvasViewCommand: Equatable {
    enum Kind: Equatable { case fitInk, actualSize, center(CGPoint), fit(CGRect) }
    let id = UUID()
    let kind: Kind
}

extension PKCanvasView {
    /// Middle of the visible area, in canvas points.
    var visibleCenter: CGPoint {
        CGPoint(x: (contentOffset.x + bounds.width / 2) / zoomScale, y: (contentOffset.y + bounds.height / 2) / zoomScale)
    }
}
