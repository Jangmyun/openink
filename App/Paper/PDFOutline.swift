import PDFKit

/// One entry in a PDF's table of contents.
struct PDFOutlineEntry: Identifiable, Hashable {
    let id: Int
    let title: String
    let page: Int
    /// 0 for top-level chapters.
    let level: Int

    /// Reads the outline of the PDF at `url`, flattened in reading order.
    /// Entries without a page are skipped; deep levels are capped.
    static func read(from url: URL, maxLevel: Int = 2) -> [PDFOutlineEntry] {
        guard let document = PDFDocument(url: url), let root = document.outlineRoot else { return [] }
        var entries: [PDFOutlineEntry] = []
        func visit(_ item: PDFOutline, level: Int) {
            for index in 0..<item.numberOfChildren {
                guard let child = item.child(at: index) else { continue }
                let title = child.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if let page = child.destination?.page, !title.isEmpty {
                    let pageIndex = document.index(for: page)
                    if pageIndex != NSNotFound {
                        entries.append(PDFOutlineEntry(id: entries.count, title: title, page: pageIndex, level: level))
                    }
                }
                if level < maxLevel { visit(child, level: level + 1) }
            }
        }
        visit(root, level: 0)
        return entries
    }
}
