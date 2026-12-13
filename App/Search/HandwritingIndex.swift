import Foundation
import OpenInkCore

/// Which languages a library's handwriting search index was read in, and
/// which notes still need reading again since they changed. Kept in user
/// defaults per library folder (not in the notes), so the stored
/// `recognizedText` / `recognizedPages` formats stay as they are and old
/// text stays searchable until its replacement is written.
struct HandwritingIndexState {
    /// Languages the index is (being) built with; nil before the setting existed.
    var languages: [String]?
    /// Notes indexed in other languages, waiting to be read again.
    var stale: Set<UUID>

    private static func key(for directory: URL) -> String {
        "handwritingIndex." + directory.standardizedFileURL.path(percentEncoded: false)
    }

    static func load(for directory: URL) -> HandwritingIndexState {
        let stored = UserDefaults.standard.dictionary(forKey: key(for: directory))
        return HandwritingIndexState(
            languages: stored?["languages"] as? [String],
            stale: Set((stored?["stale"] as? [String] ?? []).compactMap(UUID.init(uuidString:))))
    }

    func save(for directory: URL) {
        var stored: [String: Any] = ["stale": stale.map(\.uuidString)]
        if let languages { stored["languages"] = languages }
        UserDefaults.standard.set(stored, forKey: Self.key(for: directory))
    }

    /// The note's searchable text as an editor stores it — handwriting (in
    /// `languages`), then typed text — and the handwriting on each page.
    nonisolated static func searchText(for note: Note, languages: [String], retries: Bool) -> (text: String, pages: [String]?) {
        let drawing = note.canvasDrawing
        let pages = note.paperPages
        let perPage = pages.map { HandwritingRecognizer.recognizePages(drawing, pages: $0, languages: languages, retries: retries) }
        let handwriting = perPage.map { $0.filter { !$0.isEmpty }.joined(separator: "\n") }
            ?? HandwritingRecognizer.recognize(drawing, pages: nil, languages: languages, retries: retries)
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
