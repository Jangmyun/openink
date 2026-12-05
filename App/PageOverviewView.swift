import OpenInkCore
import PDFKit
import SwiftUI

/// The pages panel of a page note: every page as a thumbnail, with
/// bookmarks, the PDF's table of contents and search in one place.
/// Tap a page to go there; tap its ribbon to bookmark it; drag a page onto
/// another to move it; insert or delete from a page's menu.
struct PageOverviewView: View {
    @Bindable var document: NoteDocument
    /// Opens with the search field active.
    var startsSearching = false
    @Environment(\.dismiss) private var dismiss
    @State private var images: [Int: UIImage] = [:]
    @State private var deleting: Int?
    @State private var dropTarget: Int?
    @State private var section: Section = .all
    @State private var query = ""
    @State private var searching = false
    @State private var pageTexts: [String] = []

    enum Section: Hashable { case all, bookmarks, outline }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20)]

    var body: some View {
        NavigationStack {
            content
                .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: "손글씨·PDF·텍스트 상자·표에서 찾기")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .confirmationDialog("\((deleting ?? 0) + 1)페이지를 삭제할까요?", isPresented: isPresent($deleting), titleVisibility: .visible) {
                    Button("페이지 삭제", role: .destructive) {
                        if let deleting { document.deletePage(deleting) }
                    }
                } message: {
                    Text("페이지의 필기도 함께 삭제됩니다.")
                }
                // Re-render when pages change.
                .task(id: document.pageCount) { await renderAll() }
                .task {
                    if startsSearching { searching = true }
                    if let text = DebugLaunch.search { query = text }
                    if DebugLaunch.ui == "pagesBookmarks" { section = .bookmarks }
                    if DebugLaunch.ui == "pagesOutline" { section = .outline }
                    await loadPageTexts()
                    // Handwriting written since the last recognition becomes searchable now.
                    await document.recognizeIfNeeded()
                }
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if !trimmedQuery.isEmpty {
            searchResults
        } else {
            switch section {
            case .all:
                grid(Array(0..<document.pageCount))
            case .bookmarks:
                if document.bookmarks.isEmpty {
                    ContentUnavailableView("북마크가 없습니다", systemImage: "bookmark",
                                           description: Text("페이지 오른쪽 위의 리본을 누르면 북마크됩니다."))
                } else {
                    grid(document.bookmarks.filter { $0 < document.pageCount })
                }
            case .outline:
                outline
            }
        }
    }

    private func grid(_ pages: [Int], snippets: [Int: [String]] = [:]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 24) {
                ForEach(pages, id: \.self) { index in
                    Button {
                        document.jump(toPage: index)
                        dismiss()
                    } label: {
                        cell(index, snippets: snippets[index])
                    }
                    .buttonStyle(.plain)
                    .contextMenu { menu(for: index) }
                    .modifier(PageDragging(enabled: snippets.isEmpty && section == .all, index: index, target: $dropTarget) { from in
                        move(from, to: index)
                    })
                }
            }
            .padding(24)
        }
    }

    private var searchResults: some View {
        let hits = self.hits
        return Group {
            if hits.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
            } else {
                grid(hits.keys.sorted(), snippets: hits)
            }
        }
    }

    private var outline: some View {
        List {
            ForEach(document.pdfOutline) { entry in
                // Entries follow their PDF page wherever it was moved; deleted pages drop out.
                if let page = document.page(showingPDFPage: entry.page) {
                    Button {
                        document.jump(toPage: page)
                        dismiss()
                    } label: {
                        HStack(spacing: 14) {
                            thumbnail(page, height: 56)
                            Text(entry.title)
                                .font(entry.level == 0 ? .body.weight(.semibold) : .body)
                                .padding(.leading, CGFloat(entry.level) * 18)
                            Spacer()
                            Text("\(page + 1)")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("보기", selection: $section) {
                Text("페이지 \(document.pageCount)").tag(Section.all)
                Text("북마크 \(document.bookmarks.count)").tag(Section.bookmarks)
                if !document.pdfOutline.isEmpty {
                    Text("목차").tag(Section.outline)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("완료") { dismiss() }
        }
        ToolbarItemGroup(placement: .bottomBar) {
            let page = document.visiblePage
            let bookmarked = document.bookmarks.contains(page)
            // Text buttons: bar items would otherwise shrink to bare icons.
            Button { document.toggleBookmark(page) } label: {
                HStack(spacing: 6) {
                    Image(systemName: bookmarked ? "bookmark.slash" : "bookmark")
                    Text(bookmarked ? String(localized: "\(page + 1)페이지 북마크 해제") : String(localized: "\(page + 1)페이지 북마크"))
                }
            }
            Spacer()
            Button { document.insertPage(after: page) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.badge.plus")
                    Text("\(page + 1)페이지 뒤에 빈 페이지")
                }
            }
        }
    }

    // MARK: Cells

    private func thumbnail(_ index: Int, height: CGFloat? = nil) -> some View {
        Group {
            if let image = images[index] {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Rectangle().fill(.quaternary)
                    .aspectRatio(CGFloat(document.pageLayout?.pageSize.width ?? 1) / CGFloat(document.pageLayout?.pageSize.height ?? 1.4),
                                 contentMode: .fit)
            }
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(uiColor: .separator), lineWidth: 0.5))
    }

    private func cell(_ index: Int, snippets: [String]?) -> some View {
        let isCurrent = index == document.visiblePage
        let bookmarked = document.bookmarks.contains(index)
        return VStack(spacing: 8) {
            thumbnail(index)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: isCurrent ? 3 : 0))
                .overlay(alignment: .topTrailing) {
                    // The ribbon is its own button: tap to bookmark without leaving the panel.
                    Button { document.toggleBookmark(index) } label: {
                        Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                            .font(.title3)
                            .foregroundStyle(bookmarked ? Color.red : Color.secondary.opacity(0.55))
                            .padding(.horizontal, 8)
                            .padding(.bottom, 8)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .offset(y: -3)
                    .accessibilityLabel(bookmarked ? String(localized: "북마크 해제") : String(localized: "북마크"))
                }
                .overlay(alignment: .leading) {
                    // Where a dragged page will land.
                    if dropTarget == index {
                        Capsule().fill(Color.accentColor).frame(width: 4).padding(.vertical, -4).offset(x: -12)
                    }
                }
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            Text("\(index + 1)")
                .font(.footnote.monospacedDigit().weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
            if let snippets, let first = snippets.first {
                Text(highlighted(first))
                    .font(.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if snippets.count > 1 {
                    Text("외 \(snippets.count - 1)곳")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func menu(for index: Int) -> some View {
        Button { document.toggleBookmark(index) } label: {
            document.bookmarks.contains(index)
                ? Label("북마크 해제", systemImage: "bookmark.slash")
                : Label("북마크", systemImage: "bookmark")
        }
        Button { move(index, to: index - 1) } label: {
            Label("앞으로 이동", systemImage: "arrow.left")
        }
        .disabled(index == 0)
        Button { move(index, to: index + 1) } label: {
            Label("뒤로 이동", systemImage: "arrow.right")
        }
        .disabled(index == document.pageCount - 1)
        Button { document.insertPage(after: index) } label: {
            Label("뒤에 빈 페이지 추가", systemImage: "doc.badge.plus")
        }
        Divider()
        Button(role: .destructive) { deleting = index } label: {
            Label("페이지 삭제", systemImage: "trash")
        }
        .disabled(document.pageCount <= 1)
    }

    // MARK: Search

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    /// Matching lines per page: the PDF's own text, text boxes and table cells.
    private var hits: [Int: [String]] {
        let query = trimmedQuery
        guard !query.isEmpty, let layout = document.pageLayout else { return [:] }
        var result: [Int: [String]] = [:]
        func add(_ text: String, page: Int) {
            for line in text.split(whereSeparator: \.isNewline) where line.localizedStandardContains(query) {
                result[page, default: []].append(line.trimmingCharacters(in: .whitespaces))
            }
        }
        for (page, text) in pageTexts.enumerated() { add(text, page: page) }
        for (page, text) in (document.recognizedPages ?? []).enumerated() where page < document.pageCount { add(text, page: page) }
        for text in document.texts {
            add(text.text, page: layout.pageIndex(atY: text.origin.y, pageCount: document.pageCount))
        }
        for table in document.tables {
            let page = layout.pageIndex(atY: table.frame.midY, pageCount: document.pageCount)
            for row in table.content.rows { add(row.joined(separator: "  ·  "), page: page) }
        }
        return result
    }

    private func highlighted(_ line: String) -> AttributedString {
        var text = AttributedString(line)
        if let range = text.range(of: trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].backgroundColor = .yellow.opacity(0.45)
            text[range].font = .caption.bold()
        }
        return text
    }

    private func loadPageTexts() async {
        guard let url = document.pdfURL, let pages = document.pages else { return }
        pageTexts = await Task.detached(priority: .userInitiated) {
            guard let pdf = PDFDocument(url: url) else { return [] }
            // One entry per note page; blank pages have no text.
            return (0..<pages.count).map { index in
                pages.pdfPage(index).flatMap { pdf.page(at: $0)?.string } ?? ""
            }
        }.value
    }

    // MARK: Pages

    private func move(_ index: Int, to target: Int) {
        guard index != target else { return }
        document.movePage(index, to: target)
        Task { await renderAll() }
    }

    private func renderAll() async {
        let snapshot = document.snapshot
        for index in 0..<document.pageCount {
            let image = await Task.detached(priority: .userInitiated) { snapshot.pageImage(index, width: 300) }.value
            images[index] = image
        }
    }
}

/// Drag a page thumbnail onto another page to move it to that position.
private struct PageDragging: ViewModifier {
    let enabled: Bool
    let index: Int
    @Binding var target: Int?
    let onDrop: (Int) -> Void

    private static let prefix = "openink-page:"

    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable(Self.prefix + String(index))
                .dropDestination(for: String.self) { items, _ in
                    target = nil
                    guard let item = items.first, item.hasPrefix(Self.prefix),
                          let from = Int(item.dropFirst(Self.prefix.count)) else { return false }
                    onDrop(from)
                    return true
                } isTargeted: { targeted in
                    if targeted { target = index } else if target == index { target = nil }
                }
        } else {
            content
        }
    }
}
