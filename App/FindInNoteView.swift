import PDFKit
import SwiftUI

/// Finds text in a PDF note's pages and in its text boxes; tap a result to go there.
struct FindInNoteView: View {
    @Bindable var document: NoteDocument
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var pageTexts: [String] = []

    struct Hit: Identifiable {
        let id = UUID()
        let page: Int
        let line: String
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(hits) { hit in
                    Button {
                        document.jump(toPage: hit.page)
                        dismiss()
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(hit.page + 1)")
                                .font(.footnote.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                            Text(highlighted(hit.line))
                                .lineLimit(2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .overlay {
                if !query.isEmpty && hits.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "PDF·텍스트 상자에서 찾기")
            .navigationTitle("노트에서 찾기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
            .task {
                if let text = DebugLaunch.search { query = text }
                await loadPages()
            }
        }
    }

    private var hits: [Hit] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        var result: [Hit] = []
        for (page, text) in pageTexts.enumerated() {
            for line in text.split(whereSeparator: \.isNewline) where line.localizedStandardContains(query) {
                result.append(Hit(page: page, line: line.trimmingCharacters(in: .whitespaces)))
            }
        }
        if let layout = document.pageLayout {
            for text in document.texts {
                let page = layout.pageIndex(atY: text.origin.y, pageCount: document.pageCount)
                for line in text.text.split(whereSeparator: \.isNewline) where line.localizedStandardContains(query) {
                    result.append(Hit(page: page, line: String(line)))
                }
            }
        }
        return result.sorted { $0.page < $1.page }
    }

    private func highlighted(_ line: String) -> AttributedString {
        var text = AttributedString(line)
        if let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].backgroundColor = .yellow.opacity(0.45)
            text[range].font = .body.bold()
        }
        return text
    }

    private func loadPages() async {
        guard let url = document.pdfURL, let pages = document.pages else { return }
        pageTexts = await Task.detached(priority: .userInitiated) {
            guard let pdf = PDFDocument(url: url) else { return [] }
            // One entry per note page; blank pages have no text.
            return (0..<pages.count).map { index in
                pages.pdfPage(index).flatMap { pdf.page(at: $0)?.string } ?? ""
            }
        }.value
    }
}
