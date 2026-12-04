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
                if pages != nil, let page = document?.page(at: index + 1) {
                    PDFPageRenderer.draw(page, in: pageBounds, context: cg)
                }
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
