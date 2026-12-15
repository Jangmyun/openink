import Foundation
import OpenInkCore
import Observation

/// Editing state of one open text document (decision 0033, proposed spike):
/// the note, and saving it a second after the last change through `NoteStore`,
/// merging with the disk when another device changed it (0016).
@MainActor
@Observable
final class TextDocumentModel {
    private(set) var note: Note
    var title: String {
        didSet {
            guard title != oldValue else { return }
            note.title = title
            scheduleSave()
        }
    }

    @ObservationIgnored let store: NoteStore
    @ObservationIgnored private let onSaved: @MainActor (NoteMetadata) -> Void
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var lastWrite: Task<Void, Never>?
    @ObservationIgnored private var diskBase: Note
    @ObservationIgnored private var diskDate: Date?
    /// Bumped when the note was replaced from outside (a merge), so the text view reloads.
    private(set) var revision = 0

    init(note: Note, store: NoteStore, onSaved: @escaping @MainActor (NoteMetadata) -> Void) {
        self.note = note
        self.title = note.title
        self.store = store
        self.onSaved = onSaved
        diskBase = note
        diskDate = store.modificationDate(of: note.id)
    }

    /// The editor's paragraphs, in order.
    func update(_ items: [DocumentItem]) {
        if note.setDocument(items) { scheduleSave() }
    }

    private func scheduleSave() {
        isDirty = true
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes pending changes, off the main thread but in order.
    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty else { return }
        isDirty = false
        note.updatedAt = .now
        // Typed text is searchable as it is; no handwriting recognition needed.
        note.recognizedText = note.documentPlainText
        let snapshot = note
        let thumbnail = DocumentRender.thumbnail(note)
        let store = store
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            // Read after the previous write finished, so a merge starts from what it wrote.
            let diskBase = self.diskBase, diskDate = self.diskDate
            let result = await Task.detached(priority: .utility) { () throws -> (note: Note, date: Date?, merged: Bool) in
                var saved = snapshot
                var merged = false
                if store.coordinated, store.modificationDate(of: saved.id) != diskDate,
                   let disk = try? store.load(saved.id), disk != diskBase {
                    saved = NoteMerge.merge(base: diskBase, local: saved, remote: disk).note
                    merged = true
                }
                try store.save(saved, thumbnail: .replace(thumbnail))
                return (saved, store.modificationDate(of: saved.id), merged)
            }.result
            if case .success(let saved) = result {
                self.diskBase = saved.note
                self.diskDate = saved.date
                if saved.merged {
                    // Edits made while the write ran stay: merge them onto what was written.
                    let shown = self.note
                    var merged = saved.note
                    if shown != snapshot {
                        merged = NoteMerge.merge(base: snapshot, local: shown, remote: saved.note).note
                        self.isDirty = true
                        self.scheduleSave()
                    }
                    self.note = merged
                    if self.title != merged.title { self.title = merged.title }
                    // Reload the text view only when the blocks it shows changed.
                    if merged.documentItems != shown.documentItems { self.revision += 1 }
                }
                self.onSaved(saved.note.metadata)
            }
        }
    }

    /// Called before an explicit save (closing, going to the background, exporting):
    /// commits text still being composed (Korean input) into the model.
    @ObservationIgnored var flushEditor: (@MainActor () -> Void)?

    /// Saves now, with everything the editor shows.
    func saveEverything() {
        flushEditor?()
        saveNow()
    }

    func waitForWrites() async {
        await lastWrite?.value
    }
}
