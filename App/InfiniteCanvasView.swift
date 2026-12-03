import OpenInkCore
import PencilKit
import SwiftUI

/// A PencilKit canvas with a very large content area and 10%–800% zoom,
/// standing in for the tiled infinite canvas until the Metal renderer exists.
/// The sheet is drawn by a `PaperView` behind the transparent canvas.
struct InfiniteCanvasView: UIViewRepresentable {
    static let canvasSize = CGSize(width: 20_000, height: 20_000)

    var initialDrawing: PKDrawing
    var paper: PaperStyle
    var onChange: (PKDrawing) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeUIView(context: Context) -> CanvasContainerView {
        let container = CanvasContainerView()
        let canvas = container.canvas
        canvas.drawing = initialDrawing
        canvas.delegate = context.coordinator
        context.coordinator.container = container
        container.apply(paper, toolPicker: context.coordinator.toolPicker)

        let picker = context.coordinator.toolPicker
        picker.addObserver(canvas)
        picker.setVisible(true, forFirstResponder: canvas)

        let focus = initialDrawing.strokes.isEmpty
            ? CGPoint(x: Self.canvasSize.width / 2, y: Self.canvasSize.height / 2)
            : CGPoint(x: initialDrawing.bounds.midX, y: initialDrawing.bounds.midY)

        DispatchQueue.main.async {
            canvas.becomeFirstResponder()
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
        container.apply(paper, toolPicker: context.coordinator.toolPicker)
    }

    static func dismantleUIView(_ container: CanvasContainerView, coordinator: Coordinator) {
        coordinator.toolPicker.setVisible(false, forFirstResponder: container.canvas)
        coordinator.toolPicker.removeObserver(container.canvas)
        container.canvas.resignFirstResponder()
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let toolPicker = PKToolPicker()
        weak var container: CanvasContainerView?
        var onChange: (PKDrawing) -> Void

        init(onChange: @escaping (PKDrawing) -> Void) {
            self.onChange = onChange
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            onChange(canvasView.drawing)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            container?.syncPaper()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            container?.syncPaper()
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
    func apply(_ paper: PaperStyle, toolPicker: PKToolPicker) {
        paperView.paper = paper
        canvas.overrideUserInterfaceStyle = paper.color.inkStyle
        toolPicker.colorUserInterfaceStyle = paper.color.inkStyle
    }
}
