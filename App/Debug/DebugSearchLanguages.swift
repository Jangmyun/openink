#if DEBUG
import Foundation
import OpenInkCore
import PencilKit
import QuartzCore

/// `-debugUI searchLanguages` (with `-sampleLibrary`, optionally
/// `-debugStress 3000` for a big note): adds a note with Japanese and German
/// ink, indexes the library in Korean + English, re-indexes it in Japanese +
/// German + English and checks search finds the words and how long the main
/// thread was held per note; then switches to German mid-pass and back and
/// checks only the notes re-read in between are read again. Logs
/// `search languages PASS/FAIL`, `search languages switch PASS/FAIL` and the
/// cost of the extra readings.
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

        let old = ["ko-KR", "en-US"], new = ["ja-JP", "de-DE", "en-US"], german = ["de-DE", "en-US"]
        HandwritingIndexState.save(IndexLanguages(base: old), for: directory)
        library.indexHandwriting(languages: old)
        await waitForIndex(library)
        let before = (ja: finds("こんにちは"), de: finds("München"))
        let count = library.notes.count

        // 1. Every note re-read in the new languages, off the main thread.
        library.debugIndexWrites = 0
        library.debugIndexMainMax = 0
        var started = CACurrentMediaTime()
        library.indexHandwriting(languages: new)
        await waitForIndex(library)
        let seconds = CACurrentMediaTime() - started
        var index = HandwritingIndexState.load(for: directory)
        let writes = library.debugIndexWrites
        let mainMs = library.debugIndexMainMax * 1000
        library.indexHandwriting(languages: new)
        let noStorm = !library.isIndexing
        let after = (ja: finds("こんにちは"), de: finds("München"))
        let ok = writes == count && index.base == new && index.exceptions.isEmpty && noStorm && after.ja && after.de && mainMs < 16
        print("[OpenInk] search languages \(ok ? "PASS" : "FAIL"): ko+en found ja \(before.ja) de \(before.de); re-read \(writes)/\(count) notes in \(String(format: "%.1f", seconds)) s, main thread at most \(String(format: "%.1f", mainMs)) ms per note, same set again starts nothing \(noStorm), finds ja \(after.ja) de \(after.de)")

        // 2. Switch to German mid-pass, then back: only the notes re-read in German are read again.
        library.reindexPause = .milliseconds(400)
        library.debugIndexWrites = 0
        library.indexHandwriting(languages: german)
        for _ in 0..<200 where library.debugIndexWrites < 2 { try? await Task.sleep(for: .milliseconds(20)) }
        let inGerman = library.debugIndexWrites
        library.debugIndexWrites = 0
        library.indexHandwriting(languages: new)
        let readAgain = HandwritingIndexState.load(for: directory).exceptions.count
        await waitForIndex(library)
        index = HandwritingIndexState.load(for: directory)
        let switchOK = inGerman >= 2 && inGerman < count && library.debugIndexWrites == readAgain
            && readAgain <= inGerman + 1 && index.base == new && index.exceptions.isEmpty
        print("[OpenInk] search languages switch \(switchOK ? "PASS" : "FAIL"): \(inGerman) notes re-read in German before switching back, \(library.debugIndexWrites) read again (of \(count)), left \(index.exceptions.count) in other languages")

        // What the extra readings cost: every note read once and with retries.
        library.reindexPause = .seconds(2)
        let notes = library.notes.compactMap { try? library.store.load($0.id) }
        for languages in [new, ["ko-KR", "ja-JP", "en-US"]] {
            for retries in [false, true] {
                started = CACurrentMediaTime()
                let found = await Task.detached(priority: .userInitiated) {
                    notes.map { HandwritingIndexState.searchText(for: $0, languages: languages, retries: retries)?.text ?? "" }
                }.value
                print("[OpenInk] search languages cost \(languages): retries \(retries), \(notes.count) notes in \(String(format: "%.2f", CACurrentMediaTime() - started)) s, finds ja \(found.contains { $0.contains("こんにちは") }) de \(found.contains { $0.contains("München") })")
            }
        }
    }

    private static func waitForIndex(_ library: Library) async {
        for _ in 0..<600 where library.isIndexing { try? await Task.sleep(for: .milliseconds(100)) }
    }
}
#endif
