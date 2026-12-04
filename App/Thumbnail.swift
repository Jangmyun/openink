import OpenInkCore
import PencilKit
import UIKit

enum Thumbnail {
    static let size = CGSize(width: 400, height: 300)

    /// A 4:3 PNG of the note's ink on its own paper. An empty note shows a
    /// patch of paper from the middle of the canvas. Safe off the main thread.
    nonisolated static func png(for drawing: PKDrawing, paper: PaperStyle, pages: PaperPages? = nil, pdf: URL? = nil,
                                images: [(frame: CGRect, url: URL)] = []) -> Data {
        var area: CGRect
        if let pages {
            // The first page, centered on the desk.
            area = CGRect(pages.layout.frame(ofPage: 0)).insetBy(dx: -24, dy: -24)
        } else if drawing.strokes.isEmpty && images.isEmpty {
            let center = CGPoint(x: InfiniteCanvasView.canvasSize.width / 2, y: InfiniteCanvasView.canvasSize.height / 2)
            area = CGRect(x: center.x - 400, y: center.y - 300, width: 800, height: 600)
        } else {
            let ink = drawing.strokes.isEmpty ? CGRect.null : drawing.bounds
            area = images.reduce(ink) { $0.union($1.frame) }.insetBy(dx: -40, dy: -40)
        }

        let targetAspect = size.width / size.height
        if pages != nil {
            // Show the top of the page at full card width.
            area.size.height = area.width / targetAspect
        } else if area.width / area.height > targetAspect {
            let height = area.width / targetAspect
            area = area.insetBy(dx: 0, dy: (area.height - height) / 2)
        } else {
            let width = area.height * targetAspect
            area = area.insetBy(dx: (area.width - width) / 2, dy: 0)
        }
        let scale = size.width / area.width

        // Ink is rendered in the sheet's appearance, matching the canvas.
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: paper.inkStyle).performAsCurrent {
            ink = drawing.image(from: area, scale: scale * 2)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            PaperRenderer.draw(paper, pages: pages, visible: area, scale: scale, size: size, in: context.cgContext)
            if let pages, let pdf, let page = CGPDFDocument(pdf as CFURL)?.page(at: 1) {
                let frame = CGRect(pages.layout.frame(ofPage: 0))
                let onCard = CGRect(x: (frame.minX - area.minX) * scale, y: (frame.minY - area.minY) * scale,
                                    width: frame.width * scale, height: frame.height * scale)
                PDFPageRenderer.draw(page, in: onCard, context: context.cgContext)
            }
            drawImages(images, in: area, scale: scale)
            ink.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Draws pictures that overlap `region` into the current UIKit context.
    nonisolated static func drawImages(_ images: [(frame: CGRect, url: URL)], in region: CGRect, scale: CGFloat) {
        for image in images where image.frame.intersects(region) {
            guard let picture = UIImage(contentsOfFile: image.url.path()) else { continue }
            picture.draw(in: CGRect(x: (image.frame.minX - region.minX) * scale, y: (image.frame.minY - region.minY) * scale,
                                    width: image.frame.width * scale, height: image.frame.height * scale))
        }
    }
}
