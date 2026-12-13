import CoreTransferable
import OpenInkCore
import PencilKit
import UIKit
import UniformTypeIdentifiers

/// A note as a shareable PDF, rendered only when the share sheet asks for it.
/// Page notes export one PDF page per page; an infinite note exports its ink
/// on a single page sized to fit.
struct NoteExport: Transferable {
    let title: String
    /// Reads the note when sharing starts, so the PDF has the latest ink.
    let snapshot: @MainActor @Sendable () -> NoteSnapshot?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { export in
            guard let snapshot = await export.snapshot() else { throw CocoaError(.fileNoSuchFile) }
            return SentTransferredFile(try snapshot.writePDF())
        }
        .suggestedFileName { "\($0.title).pdf" }
    }
}

struct NoteSnapshot: Sendable {
    var title: String
    let drawing: PKDrawing
    let paper: PaperStyle
    let pages: PaperPages?
    let pdf: URL?
    var images: [PlacedImage] = []
    var texts: [CanvasText] = []
    var tables: [CanvasTable] = []
    var pictures: [(frame: CGRect, rendered: VectorPicture)] = []
    /// Cover tapes, drawn above the ink as they are on screen (revealed ones left out).
    var tapes: [CanvasTape] = []
    /// Stamps (0024), drawn above the ink and under the tapes.
    var stamps: [CanvasItem] = []
    /// Export only this area of an infinite note (a frame), in canvas points.
    var region: CGRect? = nil

    /// Writes the PDF to a temporary file named after the note.
    nonisolated func writePDF() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "Export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = title.replacingOccurrences(of: "/", with: "-")
        let url = folder.appending(path: "\(name.isEmpty ? "노트" : name).pdf")

        let regions: [CGRect]
        if let pages {
            regions = (0..<pages.count).map { CGRect(pages.layout.frame(ofPage: $0)) }
        } else if let region {
            regions = [region]
        } else {
            let bounds = drawing.strokes.isEmpty ? CGRect(x: 0, y: 0, width: 800, height: 600) : drawing.bounds
            regions = [bounds.insetBy(dx: -40, dy: -40)]
        }
        let document = pdf.flatMap { CGPDFDocument($0 as CFURL) }

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: regions[0].size))
        try renderer.writePDF(to: url) { context in
            for (index, region) in regions.enumerated() {
                let pageBounds = CGRect(origin: .zero, size: region.size)
                context.beginPage(withBounds: pageBounds, pageInfo: [:])
                let cg = context.cgContext
                // A page's pattern starts at its corner, as on screen.
                PaperRenderer.draw(paper, visible: pages == nil ? region : CGRect(origin: .zero, size: region.size),
                                   scale: 1, size: region.size, in: cg,
                                   pageSize: pages?.layout.pageSize)
                if let pdfIndex = pages?.pdfPage(index), let page = document?.page(at: pdfIndex + 1) {
                    PDFPageRenderer.draw(page, in: pageBounds, context: cg)
                }
                drawImages(in: region, scale: 1)
                // Ink as vector paths (textured inks as images), so it stays sharp when zoomed.
                VectorInk.draw(drawing, in: region, scale: 1, context: cg, dark: paper.isDark)
                drawMarks(in: region, scale: 1, context: cg)
            }
        }
        return url
    }
}

extension NoteSnapshot {
    /// A small image of one page: paper, PDF and ink.
    nonisolated func pageImage(_ index: Int, width: CGFloat) -> UIImage? {
        guard let pages else { return nil }
        let frame = CGRect(pages.layout.frame(ofPage: index))
        let scale = width / frame.width
        let size = CGSize(width: width, height: frame.height * scale)
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: paper.inkStyle).performAsCurrent {
            ink = drawing.image(from: frame, scale: scale * 2)
        }
        let page = pages.pdfPage(index).flatMap { pdfIndex in pdf.flatMap { CGPDFDocument($0 as CFURL)?.page(at: pdfIndex + 1) } }
        return UIGraphicsImageRenderer(size: size).image { context in
            PaperRenderer.draw(paper, visible: CGRect(origin: .zero, size: frame.size), scale: scale, size: size, in: context.cgContext,
                               pageSize: pages.layout.pageSize, lineScale: max(scale, 1))
            if let page { PDFPageRenderer.draw(page, in: CGRect(origin: .zero, size: size), context: context.cgContext) }
            drawImages(in: frame, scale: scale)
            ink.draw(in: CGRect(origin: .zero, size: size))
            drawMarks(in: frame, scale: scale, context: context.cgContext)
        }
    }
}

extension NoteSnapshot {
    /// Draws what sits under the ink in `region` into the current context,
    /// whose origin is `region`'s corner, in the screen's order: pictures,
    /// tables, drawn blocks and formulas, then text boxes.
    nonisolated func drawImages(in region: CGRect, scale: CGFloat) {
        Thumbnail.drawImages(images, in: region, scale: scale)
        let color = paper.isDark ? UIColor.white : UIColor.black
        for table in tables where table.frame.intersects(region) { table.draw(in: region, scale: scale, color: color) }
        Thumbnail.drawPictures(pictures, in: region, scale: scale)
        Thumbnail.drawTexts(texts, in: region, scale: scale, paper: paper)
    }

    /// Draws stamps, then covered tapes, in `region` above the ink; revealed tapes aren't printed.
    nonisolated func drawMarks(in region: CGRect, scale: CGFloat, context: CGContext) {
        for stamp in stamps { stamp.drawStamp(in: region, scale: scale, context: context) }
        for tape in tapes where tape.frame.intersects(region) {
            tape.draw(in: region, scale: scale, context: context, outlineRevealed: false)
        }
    }
}

extension NoteSnapshot {
    /// A PNG of one page, or of everything on an infinite note, at 2× size.
    nonisolated func png(page: Int?) -> Data? {
        if let pages, let page {
            return pageImage(page, width: CGFloat(pages.layout.pageSize.width) * 2)?.pngData()
        }
        var content: CGRect? = drawing.strokes.isEmpty ? nil : drawing.bounds
        for frame in images.map(PictureRenderer.bounds) + texts.map(\.frame) {
            content = content?.union(frame) ?? frame
        }
        let region = self.region ?? (content ?? CGRect(x: 0, y: 0, width: 800, height: 600)).insetBy(dx: -40, dy: -40)
        // Cap the size so a sprawling note stays shareable.
        let scale = min(2, 6000 / max(region.width, region.height))
        let size = CGSize(width: region.width * scale, height: region.height * scale)
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: paper.inkStyle).performAsCurrent {
            ink = drawing.image(from: region, scale: scale)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            PaperRenderer.draw(paper, visible: region, scale: scale, size: size, in: context.cgContext, lineScale: max(scale, 1))
            drawImages(in: region, scale: scale)
            ink.draw(in: CGRect(origin: .zero, size: size))
            drawMarks(in: region, scale: scale, context: context.cgContext)
        }
    }
}

/// The current page (or a whole infinite note) as a shareable PNG.
struct NoteImageExport: Transferable {
    let title: String
    let page: Int?
    let snapshot: @MainActor @Sendable () -> NoteSnapshot?

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { export in
            guard let snapshot = await export.snapshot() else { throw CocoaError(.fileNoSuchFile) }
            let page = export.page
            let data = await Task.detached(priority: .userInitiated) { snapshot.png(page: page) }.value
            guard let data else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
        .suggestedFileName { export in
            export.page.map { String(localized: "\(export.title) \($0 + 1)페이지.png") } ?? "\(export.title).png"
        }
    }
}

extension NoteSnapshot {
    /// Everything in `region` (canvas points) as an image: paper, PDF pages,
    /// pictures, text and ink. Used for excerpts.
    nonisolated func image(of region: CGRect, scale: CGFloat = 2) -> UIImage {
        let size = CGSize(width: region.width * scale, height: region.height * scale)
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: paper.inkStyle).performAsCurrent {
            ink = drawing.image(from: region, scale: scale)
        }
        let document = pdf.flatMap { CGPDFDocument($0 as CFURL) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            PaperRenderer.draw(paper, pages: pages, visible: region, scale: scale, size: size, in: cg, lineScale: max(scale, 1))
            if let pages, let document {
                for index in 0..<pages.count {
                    let frame = CGRect(pages.layout.frame(ofPage: index))
                    guard frame.intersects(region), let pdfIndex = pages.pdfPage(index),
                          let page = document.page(at: pdfIndex + 1) else { continue }
                    let onImage = CGRect(x: (frame.minX - region.minX) * scale, y: (frame.minY - region.minY) * scale,
                                         width: frame.width * scale, height: frame.height * scale)
                    cg.saveGState()
                    cg.clip(to: CGRect(origin: .zero, size: size))
                    PDFPageRenderer.draw(page, in: onImage, context: cg)
                    cg.restoreGState()
                }
            }
            drawImages(in: region, scale: scale)
            ink.draw(in: CGRect(origin: .zero, size: size))
            drawMarks(in: region, scale: scale, context: context.cgContext)
        }
    }
}
