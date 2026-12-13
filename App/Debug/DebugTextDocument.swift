#if DEBUG
import OpenInkCore
import UIKit

/// `-sampleLibrary -debugUI textDocument` (0033 spike): makes a text document,
/// types styled content through its text view as the keyboard would (typed
/// shortcuts included), bolds a word and undoes/redoes it, saves, reloads the
/// note from disk and compares the blocks, checks format 9, and that an app
/// reading only up to format 7 refuses the note. Logs
/// `[OpenInk] text document PASS/FAIL …`. Only with the throwaway sample library.
@MainActor
enum DebugTextDocument {
    static func run(model: TextDocumentModel, coordinator: DocumentTextView.Coordinator, library: Library) async {
        guard DebugLaunch.sampleLibrary, let textView = coordinator.textView else {
            print("[OpenInk] text document FAIL: needs -sampleLibrary and a text view")
            return
        }
        textView.becomeFirstResponder()
        func pause() async { try? await Task.sleep(for: .milliseconds(250)) }
        for piece in ["# 회의록", "\n", "오늘 안건", "\n", "- 첫째", "\n", "둘째", "\n", "\n", "1. 하나", "\n", "\n",
                      "[] 할 일", "\n", "\n", "> 인용", "\n", "\n", "```", "let x = 1"] {
            coordinator.type(piece)
            await pause()
        }
        // Tick the checklist item.
        let string = textView.text as NSString
        textView.selectedRange = NSRange(location: string.range(of: "할 일").location, length: 0)
        coordinator.toggleChecked()
        await pause()
        // Bold a word, then undo and redo it.
        textView.selectedRange = string.range(of: "안건")
        coordinator.toggle(.bold)
        await pause()
        func boldRuns() -> Int {
            model.note.documentItems.reduce(0) { count, item in
                guard case .textBlock(let block) = item.content else { return count }
                return count + block.runs.filter { $0.marks.contains(.bold) }.count
            }
        }
        let bolded = boldRuns()
        textView.undoManager?.undo()
        await pause()
        let undone = boldRuns()
        textView.undoManager?.redo()
        await pause()
        let redone = boldRuns()

        let expected: [(TextStyle, String)] = [(.heading1, "회의록"), (.paragraph, "오늘 안건"), (.bullet, "첫째"), (.bullet, "둘째"),
                                               (.numbered, "하나"), (.checklist, "할 일"), (.quote, "인용"), (.code, "let x = 1")]
        let blocks = model.note.documentItems.compactMap { item -> TextBlockContent? in
            if case .textBlock(let block) = item.content { block } else { nil }
        }
        let got = blocks.map { ($0.style, $0.text) }
        let stylesOK = got.count == expected.count && zip(got, expected).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        let checked = blocks.first { $0.style == .checklist }?.checked == true

        model.saveNow()
        await model.waitForWrites()
        let store = library.store
        let id = model.note.id
        let loaded = try? store.load(id)
        let reloaded = loaded?.documentItems == model.note.documentItems
        let format = loaded?.formatVersion ?? -1
        let meta = library.notes.first { $0.id == id }
        let searchable = meta?.recognizedText?.contains("안건") == true
        var older = store
        older.newestReadableFormat = 7
        var refused = false
        do { _ = try older.load(id) } catch NoteError.newerFormat(let version) { refused = version == 9 } catch {}

        let ok = stylesOK && checked && bolded == 1 && undone == 0 && redone == 1 && reloaded && format == 9
            && meta?.formatVersion == 9 && searchable && refused
        print("[OpenInk] text document \(ok ? "PASS" : "FAIL"): styles \(got.map { "\($0.0.rawValue):\($0.1)" }), checked \(checked), "
              + "bold \(bolded)/undo \(undone)/redo \(redone), reloaded \(reloaded), format \(format) meta \(meta?.formatVersion ?? -1), "
              + "searchable \(searchable), refused by format-7 reader \(refused)")
        print("[OpenInk] text document markdown: \(model.note.documentMarkdown.replacingOccurrences(of: "\n", with: "⏎"))")
    }
}
#endif
