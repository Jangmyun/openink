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
    /// Read in the parent's body so SwiftUI re-runs `updateUIView` on tool changes.
    var tool: PKTool
    var tools: ToolController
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

        let pencil = UIPencilInteraction(delegate: context.coordinator)
        container.addInteraction(pencil)
        context.coordinator.installFingerTaps(on: container)

        tools.canvas = canvas
        tools.refreshUndoState()

        let focus = initialDrawing.strokes.isEmpty
            ? CGPoint(x: Self.canvasSize.width / 2, y: Self.canvasSize.height / 2)
            : CGPoint(x: initialDrawing.bounds.midX, y: initialDrawing.bounds.midY)

        DispatchQueue.main.async {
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
        container.apply(paper)
        container.canvas.tool = tool
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
        let tools: ToolController
        weak var container: CanvasContainerView?
        var onChange: (PKDrawing) -> Void

        init(tools: ToolController, onChange: @escaping (PKDrawing) -> Void) {
            self.tools = tools
            self.onChange = onChange
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            onChange(canvasView.drawing)
            tools.refreshUndoState()
            // A new stroke (not undo/erase) makes its color a recent color.
            let count = canvasView.drawing.strokes.count
            if count > strokeCount { tools.noteColorUsed() }
            strokeCount = count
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
            tools.undoFromGesture()
        }

        @objc private func threeFingerTap(_ recognizer: UITapGestureRecognizer) {
            tools.redoFromGesture()
        }

        /// Let taps be recognized alongside the canvas's pan and pinch; a
        /// finger that moves makes the tap fail, so zooming never undoes.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            container?.syncPaper()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            container?.syncPaper()
        }

        // Apple Pencil double-tap and squeeze follow the user's system setting.
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            tools.perform(UIPencilInteraction.preferredTapAction)
        }

        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            guard squeeze.phase == .ended else { return }
            tools.perform(UIPencilInteraction.preferredSqueezeAction)
        }
    }
}

final class CanvasContainerView: UIView {
    /// GPU renderer when Metal is available, CPU fallback otherwise.
    let paperView: any PaperBackground = PaperMetalView.make() ?? PaperView()
    let canvas = PKCanvasView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        for view in [paperView, canvas] as [UIView] {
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
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        syncPaper()
    }

    func syncPaper() {
        paperView.follow(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale)
    }

    /// Applies the sheet. Ink appearance follows the sheet, not the system:
    /// on a dark sheet PencilKit shows black ink as white, and vice versa.
    func apply(_ paper: PaperStyle) {
        paperView.paper = paper
        canvas.overrideUserInterfaceStyle = paper.color.inkStyle
    }
}
