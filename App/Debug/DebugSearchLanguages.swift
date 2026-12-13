#if DEBUG
import Foundation
import OpenInkCore
import PencilKit
import QuartzCore

/// `-debugUI searchLanguages` (with `-sampleLibrary`): adds a note with
/// Japanese and German ink, indexes the library in Korean + English, switches
/// the index to Japanese + German + English, checks every indexed note is
/// marked stale once (and not again for the same set), lets the indexer read
/// them again and checks search finds the words. Logs `search languages PASS/FAIL`
/// and how much the low-confidence retries cost.
@MainActor
enum DebugSearchLanguages {
    static func run(_ library: Library) async {
        guard DebugLaunch.sampleLibrary else {
            return print("[OpenInk] search languages FAIL: needs -sampleLibrary (it adds a note)")
        }
        let directory = library.store.directory
        library.reindexPause = .milliseconds(100)
        try? await Task.sleep(for: .seconds(2))
        await waitForIndex(library)

        var note = Note(title: "다국어 검색", kind: .infinite)
        let drawing = PKDrawing(strokes: LassoController.glyphStrokes("こんにちは世界", at: CGPoint(x: 200, y: 300))
            + LassoController.glyphStrokes("Grüße aus München", at: CGPoint(x: 200, y: 500)))
        _ = try? note.setCanvasInk(InkContent(drawing).strokes)
        do {
            try library.store.save(note)
        } catch {
            return print("[OpenInk] search languages FAIL: \(error)")
        }
        library.reload()
        func finds(_ word: String) -> Bool {
            library.notes(for: .all, search: word).contains { $0.id == note.id }
        }

        let old = ["ko-KR", "en-US"], new = ["ja-JP", "de-DE", "en-US"]
        HandwritingIndexState(languages: old, stale: []).save(for: directory)
        library.indexHandwriting(languages: old)
        await waitForIndex(library)
        let before = (ja: finds("こんにちは"), de: finds("München"))
        let indexed = library.notes.filter { $0.recognizedText != nil }.map(\.id)

        library.refreshIndexLanguages(new)
        let stale = HandwritingIndexState.load(for: directory).stale
        let marked = stale == Set(indexed) && stale.contains(note.id)
        library.refreshIndexLanguages(new)
        let noStorm = HandwritingIndexState.load(for: directory).stale == stale
        print("[OpenInk] search languages: ko+en finds ja \(before.ja), de \(before.de); \(indexed.count) indexed notes, \(stale.count) marked stale, same set again keeps \(noStorm)")

        let started = CACurrentMediaTime()
        library.indexHandwriting(languages: new)
        await waitForIndex(library)
        let seconds = CACurrentMediaTime() - started
        let state = HandwritingIndexState.load(for: directory)
        let after = (ja: finds("こんにちは"), de: finds("München"))
        let ok = marked && noStorm && state.stale.isEmpty && state.languages == new && after.ja && after.de
        print("[OpenInk] search languages \(ok ? "PASS" : "FAIL"): marked \(marked), no storm \(noStorm), re-indexed \(stale.count) notes in \(String(format: "%.1f", seconds)) s, left stale \(state.stale.count), finds ja \(after.ja) de \(after.de); text \(library.notes.first { $0.id == note.id }?.recognizedText?.debugDescription ?? "nil")")

        // What the retries cost: every note read with and without them.
        let notes = library.notes.compactMap { try? library.store.load($0.id) }
        for retries in [false, true] {
            let start = CACurrentMediaTime()
            let found = await Task.detached(priority: .userInitiated) {
                notes.map { HandwritingIndexState.searchText(for: $0, languages: new, retries: retries).text }
            }.value
            let jaFound = found.contains { $0.contains("こんにちは") }
            print("[OpenInk] search languages cost: retries \(retries), \(notes.count) notes in \(String(format: "%.2f", CACurrentMediaTime() - start)) s, finds ja \(jaFound)")
        }
        // Korean first, Japanese second: only retries find the Japanese.
        let mixed = ["ko-KR", "ja-JP", "en-US"]
        for retries in [false, true] {
            let start = CACurrentMediaTime()
            let found = await Task.detached(priority: .userInitiated) {
                notes.map { HandwritingIndexState.searchText(for: $0, languages: mixed, retries: retries).text }
            }.value
            let jaFound = found.contains { $0.contains("こんにちは") }
            print("[OpenInk] search languages cost ko+ja+en: retries \(retries), \(notes.count) notes in \(String(format: "%.2f", CACurrentMediaTime() - start)) s, finds ja \(jaFound)")
        }
    }

    private static func waitForIndex(_ library: Library) async {
        for _ in 0..<300 where library.isIndexing { try? await Task.sleep(for: .milliseconds(100)) }
    }
}
#endif
