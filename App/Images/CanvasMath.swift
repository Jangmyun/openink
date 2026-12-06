import OpenInkCore
import PencilKit
import SwiftMath
import UIKit

/// A formula on the canvas (decision 0021): its LaTeX, where it sits, and
/// how big it typesets.
struct CanvasMath: Identifiable, Equatable, Sendable {
    let id: BlockID
    var origin: CGPoint
    var content: MathContent
    /// The typeset size at 100% (set when the formula is typeset).
    var size: CGSize

    var frame: CGRect { CGRect(origin: origin, size: size) }

    /// What a formula shows before anything is typed.
    static let placeholder = #"x = \frac{-b \pm \sqrt{b^2-4ac}}{2a}"#
}

/// A typeset formula as a one-page vector PDF, so the canvas, exports and
/// thumbnails all draw the same thing (sharp at any zoom, vector in PDFs),
/// and so it can cross to background export tasks.
struct VectorPicture: Sendable {
    let pdf: Data
    let size: CGSize
    /// Why the LaTeX didn't typeset; the source is drawn in its place.
    let error: String?
}

/// Typesets formulas with SwiftMath and caches the results.
enum MathRenderer {
    private struct Key: Hashable {
        let content: MathContent
        let dark: Bool
    }

    @MainActor private static var cache: [Key: VectorPicture] = [:]

    static let padding: CGFloat = 4

    /// The formula's color on this paper: its own, or the paper's text color.
    @MainActor static func color(of content: MathContent, dark: Bool) -> UIColor {
        if let hex = content.color, let color = UIColor(hexRGBA: hex) {
            // Shown the way PencilKit shows ink on dark paper.
            return dark ? PKInkingTool.convertColor(color, from: .light, to: .dark) : color
        }
        return dark ? .white : .black
    }

    /// The formula's size at 100%.
    @MainActor static func size(of content: MathContent) -> CGSize {
        render(content, dark: false).size
    }

    @MainActor static func render(_ content: MathContent, dark: Bool) -> VectorPicture {
        let key = Key(content: content, dark: dark)
        if let cached = cache[key] { return cached }
        let rendered = typeset(content.latex, fontSize: CGFloat(content.fontSize), color: color(of: content, dark: dark))
        cache[key] = rendered
        return rendered
    }

    @MainActor private static func typeset(_ latex: String, fontSize: CGFloat, color: UIColor) -> VectorPicture {
        let label = MTMathUILabel()
        label.labelMode = .display
        label.textAlignment = .left
        label.displayErrorInline = false
        label.fontSize = fontSize   // the default font is Latin Modern Math
        label.textColor = color
        label.contentInsets = MTEdgeInsets(top: padding, left: padding, bottom: padding, right: padding)
        label.latex = latex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? " " : latex
        if let error = label.error {
            return source(latex, fontSize: fontSize, color: color, error: error.localizedDescription)
        }
        var size = label.sizeThatFits(.zero)
        size = CGSize(width: max(ceil(size.width), fontSize), height: max(ceil(size.height), fontSize))
        label.frame = CGRect(origin: .zero, size: size)
        label.layoutSubviews()
        guard let display = label.displayList else {
            return source(latex, fontSize: fontSize, color: color, error: String(localized: "수식을 조판할 수 없습니다"))
        }
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            context.beginPage()
            let cg = context.cgContext
            // SwiftMath lays out with y up (its label's layer is flipped).
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            display.draw(cg)
        }
        return VectorPicture(pdf: pdf, size: size, error: nil)
    }

    /// LaTeX that doesn't typeset shows as its source, in red, so nothing is lost.
    @MainActor private static func source(_ latex: String, fontSize: CGFloat, color: UIColor, error: String) -> VectorPicture {
        let text = NSAttributedString(string: latex, attributes: [
            .font: UIFont.monospacedSystemFont(ofSize: fontSize * 0.6, weight: .regular),
            .foregroundColor: UIColor.systemRed,
        ])
        let bounds = text.boundingRect(with: CGSize(width: 900, height: CGFloat.greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil)
        let size = CGSize(width: ceil(bounds.width) + 2 * padding, height: ceil(bounds.height) + 2 * padding)
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            context.beginPage()
            text.draw(with: CGRect(x: padding, y: padding, width: size.width - 2 * padding, height: size.height),
                      options: .usesLineFragmentOrigin, context: nil)
        }
        return VectorPicture(pdf: pdf, size: size, error: error)
    }

    /// Draws a rendered formula into `rect` of a UIKit-style (y down) context.
    nonisolated static func draw(_ math: VectorPicture, in rect: CGRect, context: CGContext) {
        guard let provider = CGDataProvider(data: math.pdf as CFData),
              let page = CGPDFDocument(provider)?.page(at: 1) else { return }
        context.saveGState()
        // PDF pages are y up: flip into the rect.
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: rect.width / math.size.width, y: -rect.height / math.size.height)
        context.drawPDFPage(page)
        context.restoreGState()
    }
}

/// Formulas above the ink, drawn as vectors at the current zoom.
final class MathLayerView: UIView {
    private var maths: [CanvasMath] = []
    private var dark = false
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    /// Formulas the lasso is dragging and how.
    private var moving: (ids: Set<BlockID>, transform: CGAffineTransform)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ maths: [CanvasMath], dark: Bool) {
        guard maths != self.maths || dark != self.dark else { return }
        self.maths = maths
        self.dark = dark
        moving = nil
        setNeedsDisplay()
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        if !maths.isEmpty { setNeedsDisplay() }
    }

    func preview(_ ids: Set<BlockID>, transform: CGAffineTransform?) {
        guard !ids.isEmpty else { return }
        moving = transform.map { (ids, $0) }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let region = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                            width: bounds.width / zoomScale, height: bounds.height / zoomScale)
        for math in maths {
            var frame = math.frame
            if let moving, moving.ids.contains(math.id) { frame = frame.applying(moving.transform) }
            guard frame.intersects(region) else { continue }
            let screen = CGRect(x: frame.minX * zoomScale - contentOffset.x, y: frame.minY * zoomScale - contentOffset.y,
                                width: frame.width * zoomScale, height: frame.height * zoomScale)
            MathRenderer.draw(MathRenderer.render(math.content, dark: dark), in: screen, context: context)
        }
    }
}
