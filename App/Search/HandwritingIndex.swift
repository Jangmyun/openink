import Foundation
import OpenInkCore

/// Which languages each note of a library's handwriting search index was read
/// in (`IndexLanguages`). Kept in user defaults per library folder (not in the
/// notes), so the stored `recognizedText` / `recognizedPages` formats stay as
/// they are and old text stays searchable until its replacement is written.
enum HandwritingIndexState {
    private static func key(for directory: URL) -> String {
        "handwritingIndex2." + directory.standardizedFileURL.path(percentEncoded: false)
    }

    static func load(for directory: URL) -> IndexLanguages {
        UserDefaults.standard.data(forKey: key(for: directory))
            .flatMap { try? JSONDecoder().decode(IndexLanguages.self, from: $0) } ?? IndexLanguages()
    }

    static func save(_ index: IndexLanguages, for directory: URL) {
        if let data = try? JSONEncoder().encode(index) {
            UserDefaults.standard.set(data, forKey: key(for: directory))
        }
    }

    /// The note's searchable text as an editor stores it — handwriting (in
    /// `languages`), then typed text — and the handwriting on each page.
    /// Nil when cancelled.
    nonisolated static func searchText(for note: Note, languages: [String], retries: Bool) -> (text: String, pages: [String]?)? {
        let drawing = note.canvasDrawing
        let pages = note.paperPages
        let perPage = pages.map { HandwritingRecognizer.recognizePages(drawing, pages: $0, languages: languages, retries: retries) }
        let handwriting = perPage.map { $0.filter { !$0.isEmpty }.joined(separator: "\n") }
            ?? HandwritingRecognizer.recognize(drawing, pages: nil, languages: languages, retries: retries)
        if Task.isCancelled { return nil }
        let typed = note.blocks.values.map { block -> String in
            switch block.content {
            case .textBox(let text, _, _, _): return text
            case .math(let math): return math.latex
            default: return ItemContent(block.content)?.searchText ?? ""
            }
        }
        return (([handwriting] + typed).filter { !$0.isEmpty }.joined(separator: "\n"), perPage)
    }
}
