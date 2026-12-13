import CoreTransferable
import OpenInkCore
import UIKit
import UniformTypeIdentifiers

/// Text documents drawn outside the editor (0033 spike): paginated PDF pages and the
/// library thumbnail. TextKit 1 lays the text out page by page; list markers, which
/// the editor draws itself, become real text here.
@MainActor
enum DocumentRender {
    /// A4 in points, with 56 pt margins.
    static let pageSize = CGSize(width: 595.28, height: 841.89)
    static let margin: CGFloat = 56
    /// The strip width sketches are exported at (ink outside it is cut off).
    static let sketchReferenceWidth: CGFloat = 768

    /// The document as attributed text for printing: an optional title, then the
    /// paragraphs with their list markers typed out ("•\t…").
    static func printableText(_ note: Note, title: Bool, column: CGFloat) -> NSAttributedString {
        let text = NSMutableAttributedString(attributedString: DocumentText.attributedText(note.documentItems))
        let paragraphs = DocumentText.paragraphs(of: text, typing: nil)
        let markers = DocumentText.markers(paragraphs.map(\.info))
        for (paragraph, marker) in zip(paragraphs, markers).reversed() {
            guard let marker else { continue }
            let info = paragraph.info
            let style = NSMutableParagraphStyle()
            style.setParagraphStyle(DocumentText.paragraphStyle(info))
            style.firstLineHeadIndent = CGFloat(info.indent) * 24
            style.headIndent = style.firstLineHeadIndent + 28
            style.tabStops = [NSTextTab(textAlignment: .natural, location: style.headIndent)]
            var attributes = DocumentText.attributes(info, marks: [], link: nil)
            attributes[.strikethroughStyle] = nil
            text.insert(NSAttributedString(string: marker + "\t", attributes: attributes), at: paragraph.range.location)
            let full = NSRange(location: paragraph.range.location,
                               length: min(paragraph.range.length + marker.utf16.count + 2, text.length - paragraph.range.location))
            text.addAttribute(.paragraphStyle, value: style, range: full)
        }
        if title, !note.title.isEmpty {
            let heading = ParagraphInfo(style: .heading1)
            text.insert(NSAttributedString(string: note.title + "\n", attributes: DocumentText.attributes(heading, marks: [], link: nil)), at: 0)
        }
        text.removeAttribute(.openInkParagraph, range: NSRange(location: 0, length: text.length))
        // Sketch strips as pictures, drawn at the editor's reference width and scaled to the column.
        var strips: [(NSRange, SketchAttachment)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let strip = value as? SketchAttachment { strips.append((range, strip)) }
        }
        for (range, strip) in strips {
            let width = strip.exportWidth
            let picture = NSTextAttachment(image: strip.image(width: width))
            picture.bounds = CGRect(x: 0, y: 0, width: column, height: strip.sketch.height * column / width)
            text.addAttribute(.attachment, value: picture, range: range)
        }
        // Tables as pictures with black lines, scaled down to the column when wider.
        var tables: [(NSRange, TableAttachment)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let table = value as? TableAttachment { tables.append((range, table)) }
        }
        for (range, table) in tables {
            let size = TableAttachment.naturalSize(table.table)
            let picture = NSTextAttachment(image: TableAttachment.picture(table.table, color: .black))
            let width = min(size.width, column)
            picture.bounds = CGRect(x: 0, y: 0, width: width, height: size.height * width / max(size.width, 1))
            text.addAttribute(.attachment, value: picture, range: range)
        }
        return text
    }

    /// Lays `text` out in pages of `size`; returns the layout and one container per page.
    private static func paginate(_ text: NSAttributedString, size: CGSize, maxPages: Int) -> (NSLayoutManager, [NSTextContainer], NSTextStorage) {
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        var containers: [NSTextContainer] = []
        repeat {
            let container = NSTextContainer(size: size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            containers.append(container)
            layout.ensureLayout(for: container)
        } while NSMaxRange(layout.glyphRange(for: containers[containers.count - 1])) < layout.numberOfGlyphs
            && containers.count < maxPages
        return (layout, containers, storage)
    }

    /// The document as an A4 PDF with its title, and its page count.
    static func pdf(_ note: Note) -> (data: Data, pages: Int) {
        var result = (Data(), 0)
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let text = printableText(note, title: true, column: pageSize.width - margin * 2)
            let area = CGSize(width: pageSize.width - margin * 2, height: pageSize.height - margin * 2)
            let (layout, containers, storage) = paginate(text, size: area, maxPages: 2000)
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
            let data = renderer.pdfData { context in
                for container in containers {
                    context.beginPage()
                    let glyphs = layout.glyphRange(for: container)
                    let origin = CGPoint(x: margin, y: margin)
                    layout.drawBackground(forGlyphRange: glyphs, at: origin)
                    layout.drawGlyphs(forGlyphRange: glyphs, at: origin)
                }
            }
            withExtendedLifetime(storage) { result = (data, containers.count) }
        }
        return result
    }

    /// A 4:3 PNG for the library: the top of the first page, on white.
    static func thumbnail(_ note: Note) -> Data {
        var trimmed = note
        trimmed.setDocument(Array(note.documentItems.prefix(30)))
        var data = Data()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let text = printableText(trimmed, title: false, column: 600 - 64)
            // A page column 600 pt wide, shown at the card's 400 pt width.
            let scale = Thumbnail.size.width / 600
            let area = CGSize(width: 600 - 64, height: Thumbnail.size.height / scale - 48)
            let (layout, containers, storage) = paginate(text, size: area, maxPages: 1)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            data = UIGraphicsImageRenderer(size: Thumbnail.size, format: format).pngData { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: Thumbnail.size))
                context.cgContext.scaleBy(x: scale, y: scale)
                let glyphs = layout.glyphRange(for: containers[0])
                layout.drawBackground(forGlyphRange: glyphs, at: CGPoint(x: 32, y: 24))
                layout.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: 32, y: 24))
            }
            withExtendedLifetime(storage) {}
        }
        return data
    }

    /// The document as Markdown with each sketch strip embedded as a PNG data URI, so
    /// the one shared file carries it (Obsidian, Typora, Bear and most previewers show these).
    static func markdown(_ note: Note) -> String {
        note.documentMarkdown { sketch in
            let strip = SketchAttachment(blockID: BlockID(), sketch: sketch)
            var data = Data()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                data = strip.image(width: strip.exportWidth).pngData() ?? Data()
            }
            return "![\(String(localized: "스케치"))](data:image/png;base64,\(data.base64EncodedString()))"
        }
    }

    /// The document as plain text; sketch strips become a placeholder line.
    static func plainText(_ note: Note) -> String {
        note.documentPlainText(sketch: String(localized: "[스케치]"))
    }

    /// A file name for `title` without path separators.
    static func fileName(_ title: String, _ ext: String) -> String {
        let clean = title.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        return (clean.isEmpty ? "OpenInk" : clean) + "." + ext
    }
}

/// A text document shared as a PDF, Markdown or plain text, made when the share sheet asks.
struct DocumentPDFExport: Transferable {
    let title: String
    let note: @MainActor @Sendable () -> Note

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { export in
            let pdf = await MainActor.run { DocumentRender.pdf(export.note()).data }
            let folder = URL.temporaryDirectory.appending(path: "Export-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: await DocumentRender.fileName(export.title, "pdf"))
            try pdf.write(to: url)
            return SentTransferredFile(url)
        }
        .suggestedFileName { "\($0.title).pdf" }
    }
}

struct DocumentMarkdownExport: Transferable {
    let title: String
    let note: @MainActor @Sendable () -> Note

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: UTType("net.daringfireball.markdown") ?? .plainText) { export in
            Data(await MainActor.run { DocumentRender.markdown(export.note()) }.utf8)
        }
        .suggestedFileName { "\($0.title).md" }
    }
}

struct DocumentTextExport: Transferable {
    let title: String
    let note: @MainActor @Sendable () -> Note

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .utf8PlainText) { export in
            Data(await MainActor.run { DocumentRender.plainText(export.note()) }.utf8)
        }
        .suggestedFileName { "\($0.title).txt" }
    }
}
