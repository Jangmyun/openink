import OpenInkCore
import PencilKit
import UIKit

/// The zoom window: a writing panel along the bottom that shows a small box
/// of the note magnified. Ink written in the panel lands in the box at
/// normal size (PencilKit widths are in canvas units, so it comes out
/// thin). The box moves on as writing reaches the panel's right side and
/// wraps to the next line at the end of a line.
@MainActor
final class ZoomWindow: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
    private weak var container: CanvasContainerView?
    let panel = UIView()
    private let paper = PaperView()
    private let canvas = PKCanvasView()
    private let boxLayer = CAShapeLayer()
    /// Moves the box with a finger. On the container rather than a view over
    /// the box, so Apple Pencil can still write on the page inside the box.
    private let boxPan = UIPanGestureRecognizer()
    private var boxOnScreen: CGRect = .zero
    private var controls = UIStackView()

    /// The magnified area, in canvas points.
    private(set) var box: CGRect = .zero
    private var lineStart: CGFloat = 0
    private var lineEnd: CGFloat = 0
    private var syncing = false
    private var strokeCount = 0
    /// The eraser's touches in the panel, in canvas points; the page's
    /// coordinator sets what they do (see `configureEraser`).
    let eraserWatcher = EraserWatcher(target: nil, action: nil)
    /// A hovering pencil over the panel (Apple Pencil Pro, 2nd generation).
    let eraserHover = UIHoverGestureRecognizer()
    /// The eraser's size in the panel, over the writing area and clipped to it.
    let eraserCursor = EraserCursorView()

    static let panelHeight: CGFloat = 250
    private static let boxWidth: CGFloat = 320

    init(container: CanvasContainerView) {
        self.container = container
        super.init()

        panel.backgroundColor = .secondarySystemBackground
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.2
        panel.layer.shadowRadius = 10
        panel.clipsToBounds = false

        paper.isUserInteractionEnabled = false
        paper.layer.cornerRadius = 10
        paper.clipsToBounds = true
        panel.addSubview(paper)

        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.drawingPolicy = .default
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.showsHorizontalScrollIndicator = false
        canvas.showsVerticalScrollIndicator = false
        canvas.delegate = self
        panel.addSubview(canvas)

        eraserWatcher.toCanvas = { [weak self] point in self?.canvasPoint(point) ?? point }
        eraserWatcher.cancelsTouchesInView = false
        eraserWatcher.delaysTouchesBegan = false
        eraserWatcher.delaysTouchesEnded = false
        eraserWatcher.isEnabled = false
        canvas.addGestureRecognizer(eraserWatcher)
        eraserHover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        eraserHover.isEnabled = false
        canvas.addGestureRecognizer(eraserHover)
        eraserCursor.clipsToBounds = true
        panel.addSubview(eraserCursor)

        controls = UIStackView(arrangedSubviews: [
            button("chevron.left", label: String(localized: "왼쪽으로")) { [weak self] in self?.step(-1) },
            button("chevron.right", label: String(localized: "오른쪽으로")) { [weak self] in self?.step(1) },
            button("return", label: String(localized: "다음 줄")) { [weak self] in self?.newLine() },
        ])
        controls.axis = .vertical
        controls.spacing = 8
        controls.distribution = .fillEqually
        panel.addSubview(controls)

        boxLayer.fillColor = UIColor.tintColor.withAlphaComponent(0.08).cgColor
        boxLayer.strokeColor = UIColor.tintColor.cgColor
        boxLayer.lineWidth = 2
        boxLayer.lineDashPattern = [6, 4]
        boxPan.addTarget(self, action: #selector(dragBox(_:)))
        boxPan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        boxPan.maximumNumberOfTouches = 1
        boxPan.delegate = self
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .semibold))
        configuration.cornerStyle = .medium
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = label
        return button
    }

    // MARK: Showing

    func attach(startingAt center: CGPoint) {
        guard let container else { return }
        container.addSubview(panel)
        container.layer.insertSublayer(boxLayer, below: panel.layer)
        container.addGestureRecognizer(boxPan)
        canvas.drawing = container.canvas.drawing
        strokeCount = canvas.drawing.strokes.count
        canvas.tool = container.canvas.tool
        canvas.overrideUserInterfaceStyle = container.canvas.overrideUserInterfaceStyle
        canvas.drawingPolicy = container.canvas.drawingPolicy
        paper.paper = container.paperView.paper
        paper.pages = container.pages

        layoutPanel()
        let height = boxHeight
        let origin = CGPoint(x: center.x - Self.boxWidth / 2, y: center.y - height / 2)
        setLine(around: origin)
        moveBox(to: origin)
    }

    func detach() {
        panel.removeFromSuperview()
        boxLayer.removeFromSuperlayer()
        boxPan.view?.removeGestureRecognizer(boxPan)
    }

    func layoutPanel() {
        guard let container else { return }
        let bounds = container.bounds
        panel.frame = CGRect(x: 0, y: bounds.height - Self.panelHeight, width: bounds.width, height: Self.panelHeight)
        let controlsWidth: CGFloat = 52
        let inset: CGFloat = 12
        controls.frame = CGRect(x: inset, y: inset, width: controlsWidth, height: Self.panelHeight - 2 * inset)
        let writing = CGRect(x: inset * 2 + controlsWidth, y: inset,
                             width: bounds.width - controlsWidth - inset * 3, height: Self.panelHeight - 2 * inset)
        paper.frame = writing
        canvas.frame = writing
        eraserCursor.frame = writing
        applyZoom()
        follow()
    }

    private var zoom: CGFloat { canvas.bounds.width / Self.boxWidth }
    private var boxHeight: CGFloat { Self.boxWidth * max(canvas.bounds.height, 1) / max(canvas.bounds.width, 1) }

    private func applyZoom() {
        guard let container, canvas.bounds.width > 0 else { return }
        let zoom = zoom
        canvas.minimumZoomScale = zoom
        canvas.maximumZoomScale = zoom
        canvas.zoomScale = zoom
        let unzoomed = CGSize(width: container.canvas.contentSize.width / container.canvas.zoomScale,
                              height: container.canvas.contentSize.height / container.canvas.zoomScale)
        canvas.contentSize = CGSize(width: max(unzoomed.width, InfiniteCanvasView.canvasSize.width) * zoom,
                                    height: max(unzoomed.height, InfiniteCanvasView.canvasSize.height) * zoom)
    }

    /// Keeps the panel showing the box, and the box outline on the page.
    func follow() {
        guard let container else { return }
        let zoom = zoom
        canvas.contentOffset = CGPoint(x: box.minX * zoom, y: box.minY * zoom)
        paper.follow(contentOffset: canvas.contentOffset, zoomScale: zoom)

        let main = container.canvas
        let onScreen = CGRect(x: box.minX * main.zoomScale - main.contentOffset.x, y: box.minY * main.zoomScale - main.contentOffset.y,
                              width: box.width * main.zoomScale, height: box.height * main.zoomScale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        boxLayer.path = UIBezierPath(roundedRect: onScreen, cornerRadius: 3).cgPath
        CATransaction.commit()
        boxOnScreen = onScreen
    }

    // MARK: Moving the box

    /// Lines run across the page under the box, or 1,200pt on an endless canvas.
    private func setLine(around origin: CGPoint) {
        if let pages = container?.pages {
            let page = CGRect(pages.layout.frame(ofPage: pages.layout.pageIndex(atY: origin.y, pageCount: pages.count)))
            lineStart = page.minX + 24
            lineEnd = page.maxX - 24
        } else {
            lineStart = origin.x
            lineEnd = origin.x + 1200
        }
    }

    private func moveBox(to origin: CGPoint) {
        box = CGRect(origin: origin, size: CGSize(width: Self.boxWidth, height: boxHeight))
        follow()
        keepBoxVisible()
    }

    private func step(_ direction: CGFloat) {
        var x = box.minX + direction * Self.boxWidth * 0.6
        x = min(max(x, lineStart), max(lineEnd - Self.boxWidth, lineStart))
        moveBox(to: CGPoint(x: x, y: box.minY))
    }

    private func newLine() {
        moveBox(to: CGPoint(x: lineStart, y: box.minY + box.height * 0.85))
    }

    /// Scrolls the note so the box stays above the panel.
    private func keepBoxVisible() {
        guard let container else { return }
        let main = container.canvas
        let visibleHeight = container.bounds.height - Self.panelHeight
        let top = box.minY * main.zoomScale - main.contentOffset.y
        let bottom = box.maxY * main.zoomScale - main.contentOffset.y
        let left = box.minX * main.zoomScale - main.contentOffset.x
        let right = box.maxX * main.zoomScale - main.contentOffset.x
        var offset = main.contentOffset
        if bottom > visibleHeight - 20 || top < 20 { offset.y = box.midY * main.zoomScale - visibleHeight / 2 }
        if right > container.bounds.width - 20 || left < 20 { offset.x = box.midX * main.zoomScale - container.bounds.width / 2 }
        if offset != main.contentOffset {
            main.setContentOffset(offset, animated: false)
            container.syncPaper()
        }
    }

    @objc private func dragBox(_ recognizer: UIPanGestureRecognizer) {
        guard let container else { return }
        let delta = recognizer.translation(in: container)
        recognizer.setTranslation(.zero, in: container)
        let scale = container.canvas.zoomScale
        let origin = CGPoint(x: box.minX + delta.x / scale, y: box.minY + delta.y / scale)
        box.origin = origin
        follow()
        if recognizer.state == .ended { setLine(around: origin) }
    }

    /// Only a drag that starts on the box moves it; anything else scrolls.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let view = gestureRecognizer.view else { return false }
        return boxOnScreen.insetBy(dx: -12, dy: -12).contains(gestureRecognizer.location(in: view))
    }

    /// While the window is open, scrolling waits to see whether a drag is on
    /// the box. Asked of the delegate rather than set with `require(toFail:)`
    /// so nothing is left on the canvas once the window closes.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other === container?.canvas.panGestureRecognizer
    }

    // MARK: Ink

    /// The note's drawing changed elsewhere (undo, erasing on the page).
    func mainDrawingChanged(_ drawing: PKDrawing) {
        guard !syncing, drawing != canvas.drawing else { return }
        syncing = true
        canvas.drawing = drawing
        strokeCount = drawing.strokes.count
        syncing = false
    }

    func setTool(_ tool: PKTool) {
        canvas.tool = tool
    }

    /// A point in the panel, in the note's canvas points.
    func canvasPoint(_ point: CGPoint) -> CGPoint {
        let zoom = zoom
        guard zoom > 0 else { return point }
        return CGPoint(x: box.minX + (point.x - canvas.frame.minX) / zoom, y: box.minY + (point.y - canvas.frame.minY) / zoom)
    }

    /// The eraser's touches are watched in the panel too; with the stroke
    /// eraser they erase through OpenInk instead of PencilKit, as on the page.
    func configureEraser(enabled: Bool, strokeEraser: Bool, touches: [NSNumber]) {
        eraserWatcher.allowedTouchTypes = touches
        if eraserWatcher.isEnabled != enabled { eraserWatcher.isEnabled = enabled }
        if eraserHover.isEnabled != enabled { eraserHover.isEnabled = enabled }
        if !enabled { hideEraserCursor() }
        if canvas.drawingGestureRecognizer.isEnabled == strokeEraser { canvas.drawingGestureRecognizer.isEnabled = !strokeEraser }
    }

    /// The eraser's ring at `point` (canvas points), `width` across before the
    /// panel's magnification, when the box shows it.
    func showEraserCursor(atCanvas point: CGPoint, width: CGFloat) {
        let zoom = zoom
        guard box.insetBy(dx: -width / 2, dy: -width / 2).contains(point), zoom > 0 else { return hideEraserCursor() }
        eraserCursor.show(at: CGPoint(x: (point.x - box.minX) * zoom, y: (point.y - box.minY) * zoom), diameter: width * zoom)
    }

    func hideEraserCursor() { eraserCursor.hide() }

    #if DEBUG
    var debugZoom: CGFloat { zoom }

    /// Places the magnified box (canvas points), for `-debugUI eraserWidth`.
    func debugMoveBox(to origin: CGPoint) {
        setLine(around: origin)
        moveBox(to: origin)
    }

    /// A canvas point in the panel.
    func debugPanelPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: canvas.frame.minX + (point.x - box.minX) * zoom, y: canvas.frame.minY + (point.y - box.minY) * zoom)
    }
    #endif

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !syncing, let container else { return }
        syncing = true
        container.canvas.drawing = canvasView.drawing   // the page's delegate saves it
        syncing = false

        let count = canvasView.drawing.strokes.count
        defer { strokeCount = count }
        // Writing reached the right part of the box: move along.
        if count > strokeCount, let last = canvasView.drawing.strokes.last?.renderBounds,
           last.maxX > box.minX + box.width * 0.75 {
            if box.maxX + Self.boxWidth * 0.6 > lineEnd + Self.boxWidth * 0.4 {
                newLine()
            } else {
                step(1)
            }
        }
    }
}
