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
    let title: String
    let drawing: PKDrawing
    let paper: PaperStyle
    let pages: PaperPages?
    let pdf: URL?
    var images: [(frame: CGRect, url: URL)] = []
    var texts: [CanvasText] = []

    /// Writes the PDF to a temporary file named after the note.
    nonisolated func writePDF() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "Export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = title.replacingOccurrences(of: "/", with: "-")
        let url = folder.appending(path: "\(name.isEmpty ? "노트" : name).pdf")

        let regions: [CGRect]
        if let pages {
            regions = (0..<pages.count).map { CGRect(pages.layout.frame(ofPage: $0)) }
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
                PaperRenderer.draw(paper, visible: region, scale: 1, size: region.size, in: cg)
                if let pdfIndex = pages?.pdfPage(index), let page = document?.page(at: pdfIndex + 1) {
                    PDFPageRenderer.draw(page, in: pageBounds, context: cg)
                }
                drawImages(in: region, scale: 1)
                var ink = UIImage()
                UITraitCollection(userInterfaceStyle: paper.inkStyle).performAsCurrent {
                    ink = drawing.image(from: region, scale: 3)
                }
                ink.draw(in: pageBounds)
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
            PaperRenderer.draw(paper, visible: frame, scale: scale, size: size, in: context.cgContext,
                               pageSize: pages.layout.pageSize)
            if let page { PDFPageRenderer.draw(page, in: CGRect(origin: .zero, size: size), context: context.cgContext) }
            drawImages(in: frame, scale: scale)
            ink.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

extension NoteSnapshot {
    /// Draws the pictures that fall in `region` into the current context,
    /// whose origin is `region`'s corner.
    nonisolated func drawImages(in region: CGRect, scale: CGFloat) {
        Thumbnail.drawImages(images, in: region, scale: scale)
        Thumbnail.drawTexts(texts, in: region, scale: scale, paper: paper)
    }
}
