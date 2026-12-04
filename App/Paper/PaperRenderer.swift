import OpenInkCore
import UIKit

/// Draws a sheet (background + pattern) for any region of the canvas.
/// Shared by the live canvas, thumbnails and the paper picker swatches.
enum PaperRenderer {
    /// Patterns never get denser than this on screen; the spacing doubles instead.
    static let minimumScreenSpacing: CGFloat = 14

    /// - Parameters:
    ///   - visible: the region to draw, in canvas coordinates.
    ///   - scale: screen points per canvas point (the zoom scale).
    ///   - size: size of the target context, in points.
    static func draw(_ paper: PaperStyle, visible: CGRect, scale: CGFloat, size: CGSize, in context: CGContext) {
        context.setFillColor(paper.uiColor.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        guard paper.pattern != .blank, scale > 0 else { return }

        var step = CGFloat(paper.spacing.points)
        while step * scale < minimumScreenSpacing { step *= 2 }

        let xs = stride(from: (visible.minX / step).rounded(.down) * step, through: visible.maxX, by: step)
        let ys = stride(from: (visible.minY / step).rounded(.down) * step, through: visible.maxY, by: step)
        let screenX = { (x: CGFloat) in ((x - visible.minX) * scale).rounded() + 0.5 }
        let screenY = { (y: CGFloat) in ((y - visible.minY) * scale).rounded() + 0.5 }

        let color = patternColor(for: paper)
        switch paper.pattern {
        case .blank:
            break
        case .dots:
            context.setFillColor(color.withAlphaComponent(color.cgColor.alpha * 1.6).cgColor)
            let r: CGFloat = 1.3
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
            context.setLineWidth(1)
            context.strokePath()
        }
    }

    static func patternColor(for paper: PaperStyle) -> UIColor {
        paper.isDark
            ? UIColor(white: 1, alpha: 0.14)
            : UIColor(red: 0.45, green: 0.55, blue: 0.68, alpha: 0.28)
    }

    /// A small square preview of a paper, for pickers.
    static func swatch(_ paper: PaperStyle, size: CGSize, scale: CGFloat = 0.9) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { ctx in
            draw(paper, visible: CGRect(x: 0, y: 0, width: size.width / scale, height: size.height / scale),
                 scale: scale, size: size, in: ctx.cgContext)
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
