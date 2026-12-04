import OpenInkCore
import PDFKit
import UIKit

/// PDF pages drawn behind the ink of a page note. Each page is a tiled layer
/// placed at its page frame in canvas coordinates; the whole column is
/// scaled and moved to follow the canvas, and tiles redraw sharper as the
/// zoom grows.
final class PDFPagesView: UIView {
    private let content = UIView()
    private var pageViews: [PDFPageTileView?] = []
    private var document: CGPDFDocument?
    private var pages: PaperPages?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        backgroundColor = .clear
        content.layer.anchorPoint = .zero
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ document: CGPDFDocument?, pages: PaperPages?) {
        guard document !== self.document || pages != self.pages else { return }
        let documentChanged = document !== self.document || pages?.pdfPages != self.pages?.pdfPages
        self.document = document
        self.pages = pages
        if documentChanged {
            pageViews.forEach { $0?.removeFromSuperview() }
            pageViews = []
        }
        guard let document, let pages else {
            pageViews.forEach { $0?.removeFromSuperview() }
            pageViews = []
            return
        }
        let count = pages.count
        while pageViews.count > count { pageViews.removeLast()?.removeFromSuperview() }
        for index in 0..<count {
            let frame = CGRect(pages.layout.frame(ofPage: index))
            if index < pageViews.count {
                pageViews[index]?.frame = frame
            } else if let pdfIndex = pages.pdfPage(index), let page = document.page(at: pdfIndex + 1) {   // CGPDF pages are 1-based
                let view = PDFPageTileView(page: page, frame: frame)
                content.addSubview(view)
                pageViews.append(view)
            } else {
                pageViews.append(nil)   // a blank page
            }
        }
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.transform = CGAffineTransform(scaleX: zoomScale, y: zoomScale)
        content.layer.position = CGPoint(x: -contentOffset.x, y: -contentOffset.y)
        CATransaction.commit()
    }
}

/// One PDF page, rendered in tiles on background threads.
private final class PDFPageTileView: UIView {
    override class var layerClass: AnyClass { PDFTiledLayer.self }

    init(page: CGPDFPage, frame: CGRect) {
        super.init(frame: frame)
        let tiled = layer as! PDFTiledLayer
        tiled.page = page
        tiled.backgroundColor = UIColor.white.cgColor
        tiled.levelsOfDetail = 4
        tiled.levelsOfDetailBias = 4   // sharp up to 16× the base size
        tiled.tileSize = CGSize(width: 512, height: 512)
        tiled.setNeedsDisplay()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Draws in the layer itself: CATiledLayer calls this off the main thread,
/// where a UIView's main-actor `draw(_:)` must not run.
private final class PDFTiledLayer: CATiledLayer {
    nonisolated(unsafe) var page: CGPDFPage?

    override class func fadeDuration() -> CFTimeInterval { 0.1 }

    nonisolated override func draw(in ctx: CGContext) {
        guard let page else { return }
        PDFPageRenderer.draw(page, in: bounds, context: ctx)
    }
}

enum PDFPageRenderer {
    /// Draws `page` fitted into `rect` (UIKit coordinates), white behind it.
    nonisolated static func draw(_ page: CGPDFPage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.setFillColor(UIColor.white.cgColor)
        context.fill(rect)
        let box = page.getBoxRect(.cropBox)
        let rotated = page.rotationAngle % 180 != 0
        let pageSize = rotated ? CGSize(width: box.height, height: box.width) : box.size
        let scale = min(rect.width / pageSize.width, rect.height / pageSize.height)
        let drawn = CGSize(width: pageSize.width * scale, height: pageSize.height * scale)
        // PDF space is y-up: flip, then let CoreGraphics map the page box.
        context.translateBy(x: rect.minX + (rect.width - drawn.width) / 2, y: rect.minY + (rect.height + drawn.height) / 2)
        context.scaleBy(x: scale, y: -scale)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: pageSize), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        context.restoreGState()
    }

    /// All text in the PDF, one line per line, for search.
    nonisolated static func text(of url: URL) -> String? {
        guard let document = PDFDocument(url: url), let text = document.string else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Page size for a page note built from this PDF: 820pt wide, the first
    /// page's proportions.
    static func pageSize(for document: CGPDFDocument) -> Size {
        guard let page = document.page(at: 1) else { return PageLayout.a4 }
        let box = page.getBoxRect(.cropBox)
        let rotated = page.rotationAngle % 180 != 0
        let ratio = rotated ? box.width / box.height : box.height / box.width
        let width = PageLayout.a4.width
        return Size(width: width, height: (width * ratio).rounded())
    }
}
