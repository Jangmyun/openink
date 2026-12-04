import UIKit
import UniformTypeIdentifiers

/// Turns files people bring from other apps into a PDF that becomes a page
/// note ([0020](../../docs/decisions/0020-import-scope.md)).
enum FileImport {
    /// Office and text documents, converted to PDF pages.
    nonisolated static let documentTypes: [UTType] = [
        "org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc",
        "org.openxmlformats.presentationml.presentation", "com.microsoft.powerpoint.ppt",
        "org.openxmlformats.spreadsheetml.sheet", "com.microsoft.excel.xls",
    ].compactMap { UTType($0) } + [.rtf, .plainText, .html]

    /// Everything the library's import accepts.
    nonisolated static let allTypes: [UTType] = [.pdf, .image] + documentTypes

    enum Kind { case pdf, image, document }

    nonisolated static func kind(of url: URL) -> Kind? {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if documentTypes.contains(where: { type.conforms(to: $0) }) { return .document }
        return nil
    }

    /// One page per image, each fitted on a white page. Pages are A4 in the
    /// orientation of the first image, so they line up in the note.
    nonisolated static func pdf(fromImages images: [UIImage]) -> Data? {
        guard let first = images.first else { return nil }
        let a4 = CGSize(width: 595, height: 842)
        let page = first.size.width > first.size.height ? CGSize(width: a4.height, height: a4.width) : a4
        let bounds = CGRect(origin: .zero, size: page)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for image in images {
                context.beginPage()
                UIColor.white.setFill()
                context.fill(bounds)
                let scale = min(page.width / max(image.size.width, 1), page.height / max(image.size.height, 1))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: (page.width - size.width) / 2, y: (page.height - size.height) / 2,
                                      width: size.width, height: size.height))
            }
        }
    }

    /// Reads images from files the user picked (security-scoped URLs).
    nonisolated static func images(at urls: [URL]) -> [UIImage] {
        urls.compactMap { url in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            return (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
        }
    }
}
