import OpenInkCore
import UIKit

/// Draws a sheet (background + pattern) for any region of the canvas.
/// Shared by the live canvas, thumbnails and the paper picker swatches.
/// The pages of a page note, for drawing the desk and sheets.
struct PaperPages: Equatable, Sendable {
    var layout: PageLayout
    var count: Int
    /// PDF notes: the PDF page behind each page, `nil` for a blank one.
    /// `nil` means page n shows PDF page n.
    var pdfPages: [Int?]? = nil

    /// The PDF page (0-based) behind `index`, if any.
    func pdfPage(_ index: Int) -> Int? {
        guard let pdfPages else { return index }
        return pdfPages.indices.contains(index) ? pdfPages[index] : nil
    }
}

enum PaperRenderer {
    /// Patterns never get denser than this on screen; the spacing doubles instead.
    static let minimumScreenSpacing: CGFloat = 14

    /// - Parameters:
    ///   - visible: the region to draw, in canvas coordinates.
    ///   - scale: screen points per canvas point (the zoom scale).
    ///   - size: size of the target context, in points.
    /// Draws a page note: the desk, then each visible page with its pattern
    /// starting at the page's corner.
    /// - Parameter lineScale: how thick lines and dots are, in `context` units per screen point
    ///   (exports drawn in pixels at 2× pass 2, so lines look as they do on screen).
    static func draw(_ paper: PaperStyle, pages: PaperPages?, visible: CGRect, scale: CGFloat, size: CGSize, in context: CGContext,
                     lineScale: CGFloat = 1) {
        guard let pages else {
            draw(paper, visible: visible, scale: scale, size: size, in: context, lineScale: lineScale)
            return
        }
        context.setFillColor(deskColor(for: paper).cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        for index in 0..<pages.count {
            let page = CGRect(pages.layout.frame(ofPage: index))
            guard page.intersects(visible) else { continue }
            let screen = CGRect(x: (page.minX - visible.minX) * scale, y: (page.minY - visible.minY) * scale,
                                width: page.width * scale, height: page.height * scale)
            context.saveGState()
            context.clip(to: screen)
            context.translateBy(x: screen.minX, y: screen.minY)
            let pageVisible = visible.offsetBy(dx: -page.minX, dy: -page.minY).intersection(CGRect(origin: .zero, size: page.size))
            // Draw in page coordinates; the clip keeps it on the sheet.
            context.translateBy(x: (pageVisible.minX) * scale, y: (pageVisible.minY) * scale)
            draw(paper, visible: pageVisible, scale: scale,
                 size: CGSize(width: pageVisible.width * scale, height: pageVisible.height * scale), in: context,
                 pageSize: pages.layout.pageSize, lineScale: lineScale)
            context.restoreGState()
        }
    }

    static func deskColor(for paper: PaperStyle) -> UIColor {
        paper.isDark ? UIColor(white: 0.05, alpha: 1) : UIColor(red: 0.84, green: 0.85, blue: 0.88, alpha: 1)
    }

    /// - Parameter pageSize: the page `visible` is on, for layouts like Cornell; `nil` on an endless sheet.
    static func draw(_ paper: PaperStyle, visible: CGRect, scale: CGFloat, size: CGSize, in context: CGContext,
                     pageSize: Size? = nil, lineScale: CGFloat = 1) {
        context.setFillColor(paper.uiColor.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        guard paper.pattern != .blank, scale > 0 else { return }

        var step = CGFloat(paper.spacing.points)
        while step * scale < minimumScreenSpacing { step *= 2 }

        let xs = stride(from: (visible.minX / step).rounded(.down) * step, through: visible.maxX, by: step)
        let ys = stride(from: (visible.minY / step).rounded(.down) * step, through: visible.maxY, by: step)
        // Small sheets (thumbnails) snap hairlines to pixels; larger ones keep
        // lines where they are on the canvas, as the screen's shader does.
        let snap = scale < 1
        let screenX = { (x: CGFloat) in snap ? ((x - visible.minX) * scale).rounded() + 0.5 : (x - visible.minX) * scale }
        let screenY = { (y: CGFloat) in snap ? ((y - visible.minY) * scale).rounded() + 0.5 : (y - visible.minY) * scale }

        let color = patternColor(for: paper)
        switch paper.pattern {
        case .blank:
            break
        case .dots:
            context.setFillColor(color.withAlphaComponent(color.cgColor.alpha * 1.6).cgColor)
            let r: CGFloat = 1.3 * lineScale
            for x in xs {
                for y in ys {
                    context.addEllipse(in: CGRect(x: screenX(x) - r, y: screenY(y) - r, width: 2 * r, height: 2 * r))
                }
            }
            context.fillPath()
        case .grid:
            for x in xs {
                context.move(to: CGPoint(x: screenX(x), y: 0))
                context.addLine(to: CGPoint(x: screenX(x), y: size.height))
            }
            fallthrough
        case .lines:
            for y in ys {
                context.move(to: CGPoint(x: 0, y: screenY(y)))
                context.addLine(to: CGPoint(x: size.width, y: screenY(y)))
            }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(lineScale)
            context.strokePath()
            // Ruled pages with a margin line (0026): a red line down the left.
            if paper.hasMarginLine, let pageSize {
                let x = screenX(PaperStyle.marginX(pageWidth: pageSize.width))
                context.move(to: CGPoint(x: x, y: 0))
                context.addLine(to: CGPoint(x: x, y: size.height))
                context.setStrokeColor(marginColor(for: paper).cgColor)
                context.setLineWidth(1.2 * lineScale)
                context.strokePath()
            }
        case .cornell:
            guard let pageSize else {
                // No page: plain ruled lines.
                var lined = paper
                lined.pattern = .lines
                draw(lined, visible: visible, scale: scale, size: size, in: context, lineScale: lineScale)
                return
            }
            let layout = CornellLayout(pageSize: pageSize, spacing: paper.spacing)
            for y in ys where y > layout.titleBottom + 1 && y < layout.summaryTop - 1 {
                context.move(to: CGPoint(x: 0, y: screenY(y)))
                context.addLine(to: CGPoint(x: size.width, y: screenY(y)))
            }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(lineScale)
            context.strokePath()

            for y in [layout.titleBottom, layout.summaryTop] {
                context.move(to: CGPoint(x: 0, y: screenY(y)))
                context.addLine(to: CGPoint(x: size.width, y: screenY(y)))
            }
            context.move(to: CGPoint(x: screenX(layout.cueRight), y: screenY(layout.titleBottom)))
            context.addLine(to: CGPoint(x: screenX(layout.cueRight), y: screenY(layout.summaryTop)))
            context.setStrokeColor(color.withAlphaComponent(min(color.cgColor.alpha * 1.8, 1)).cgColor)
            context.setLineWidth(1.8 * lineScale)
            context.strokePath()
        }
    }

    /// The margin line of ruled pages with one.
    static func marginColor(for paper: PaperStyle) -> UIColor {
        paper.isDark
            ? UIColor(red: 1, green: 0.45, blue: 0.5, alpha: 0.45)
            : UIColor(red: 0.9, green: 0.3, blue: 0.38, alpha: 0.6)
    }

    static func patternColor(for paper: PaperStyle) -> UIColor {
        paper.isDark
            ? UIColor(white: 1, alpha: 0.14)
            : UIColor(red: 0.45, green: 0.55, blue: 0.68, alpha: 0.28)
    }

    /// A small square preview of a paper, for pickers.
    /// The swatch is treated as one page, so page layouts like Cornell show.
    static func swatch(_ paper: PaperStyle, size: CGSize, scale: CGFloat = 0.9) -> UIImage {
        // Cornell's bands are sized for a full page: show it smaller.
        let scale = paper.pattern == .cornell ? scale * 0.4 : scale
        let visible = CGRect(x: 0, y: 0, width: size.width / scale, height: size.height / scale)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            draw(paper, visible: visible, scale: scale, size: size, in: ctx.cgContext,
                 pageSize: Size(width: visible.width, height: visible.height))
        }
    }
}

extension PaperColor {
    var uiColor: UIColor { UIColor(hexRGBA: hex) ?? .white }
}

extension PaperStyle {
    var uiColor: UIColor { UIColor(hexRGBA: backgroundHex) ?? .white }

    /// Appearance PencilKit should render ink in on this sheet.
    var inkStyle: UIUserInterfaceStyle { isDark ? .dark : .light }
}

extension CGRect {
    init(_ rect: Rect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}

extension Rect {
    init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}
