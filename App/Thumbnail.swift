import OpenInkCore
import PencilKit
import UIKit

enum Thumbnail {
    /// Draws formulas, graphs and other drawn blocks that fall in `region` into the current context, whose origin is `region`'s corner.
    nonisolated static func drawPictures(_ pictures: [(frame: CGRect, rendered: VectorPicture)], in region: CGRect, scale: CGFloat) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        for picture in pictures where picture.frame.intersects(region) {
            let rect = CGRect(x: (picture.frame.minX - region.minX) * scale, y: (picture.frame.minY - region.minY) * scale,
                              width: picture.frame.width * scale, height: picture.frame.height * scale)
            MathRenderer.draw(picture.rendered, in: rect, context: context)
        }
    }

    static let size = CGSize(width: 400, height: 300)

    /// A 4:3 PNG of the note's ink on its own paper. An empty note shows a
    /// patch of paper from the middle of the canvas. Safe off the main thread.
    nonisolated static func png(for drawing: PKDrawing, paper: PaperStyle, pages: PaperPages? = nil, pdf: URL? = nil,
                                images: [(frame: CGRect, url: URL)] = [], texts: [CanvasText] = [],
                                tables: [CanvasTable] = [], pictures: [(frame: CGRect, rendered: VectorPicture)] = [],
                                tapes: [CanvasTape] = [], stamps: [CanvasItem] = []) -> Data {
        var area: CGRect
        if let pages {
            // The first page, centered on the desk.
            area = CGRect(pages.layout.frame(ofPage: 0)).insetBy(dx: -24, dy: -24)
        } else if drawing.strokes.isEmpty && images.isEmpty && texts.isEmpty && tables.isEmpty && pictures.isEmpty && stamps.isEmpty {
            let center = CGPoint(x: InfiniteCanvasView.canvasSize.width / 2, y: InfiniteCanvasView.canvasSize.height / 2)
            area = CGRect(x: center.x - 400, y: center.y - 300, width: 800, height: 600)
        } else {
            let ink = drawing.strokes.isEmpty ? CGRect.null : drawing.bounds
            area = (images.map(\.frame) + texts.map(\.frame) + tables.map(\.frame) + pictures.map(\.frame)).reduce(ink) { $0.union($1) }.insetBy(dx: -40, dy: -40)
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
            if let pages, let pdf, let pdfIndex = pages.pdfPage(0), let page = CGPDFDocument(pdf as CFURL)?.page(at: pdfIndex + 1) {
                let frame = CGRect(pages.layout.frame(ofPage: 0))
                let onCard = CGRect(x: (frame.minX - area.minX) * scale, y: (frame.minY - area.minY) * scale,
                                    width: frame.width * scale, height: frame.height * scale)
                PDFPageRenderer.draw(page, in: onCard, context: context.cgContext)
            }
            // The screen's order: pictures, tables, drawn blocks and formulas, text boxes.
            drawImages(images, in: area, scale: scale)
            let color = paper.isDark ? UIColor.white : UIColor.black
            for table in tables where table.frame.intersects(area) { table.draw(in: area, scale: scale, color: color) }
            drawPictures(pictures, in: area, scale: scale)
            drawTexts(texts, in: area, scale: scale, paper: paper)
            ink.draw(in: CGRect(origin: .zero, size: size))
            for stamp in stamps { stamp.drawStamp(in: area, scale: scale, context: context.cgContext) }
            for tape in tapes where tape.frame.intersects(area) {
                tape.draw(in: area, scale: scale, context: context.cgContext, outlineRevealed: false)
            }
        }
    }

    nonisolated static func drawTexts(_ texts: [CanvasText], in region: CGRect, scale: CGFloat, paper: PaperStyle) {
        let color = paper.isDark ? UIColor.white : UIColor.black
        for text in texts where text.frame.intersects(region) {
            text.draw(in: region, scale: scale, color: color)
        }
    }

    /// Draws pictures that overlap `region` into the current UIKit context.
    nonisolated static func drawImages(_ images: [(frame: CGRect, url: URL)], in region: CGRect, scale: CGFloat) {
        for image in images where image.frame.intersects(region) {
            guard let picture = UIImage(contentsOfFile: image.url.path(percentEncoded: false)) else { continue }
            picture.draw(in: CGRect(x: (image.frame.minX - region.minX) * scale, y: (image.frame.minY - region.minY) * scale,
                                    width: image.frame.width * scale, height: image.frame.height * scale))
        }
    }
}
