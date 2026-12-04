import OpenInkCore
import UIKit

/// The sheet behind a transparent `PKCanvasView`. Redraws only the visible
/// region, following the canvas's scroll offset and zoom.
final class PaperView: UIView {
    var paper: PaperStyle = .default {
        didSet { if paper != oldValue { setNeedsDisplay() } }
    }
    var pages: PaperPages? {
        didSet { if pages != oldValue { setNeedsDisplay() } }
    }

    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        guard contentOffset != self.contentOffset || zoomScale != self.zoomScale else { return }
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), zoomScale > 0 else { return }
        let visible = CGRect(
            x: contentOffset.x / zoomScale,
            y: contentOffset.y / zoomScale,
            width: bounds.width / zoomScale,
            height: bounds.height / zoomScale
        )
        PaperRenderer.draw(paper, pages: pages, visible: visible, scale: zoomScale, size: bounds.size, in: context)
    }
}
