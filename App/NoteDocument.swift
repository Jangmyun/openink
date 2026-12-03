import Foundation
import Observation
import OpenInkCore
import PencilKit

/// An open note being edited. Mirrors the canvas into the note's ink block
/// and autosaves one second after the last change.
@Observable @MainActor
final class NoteDocument {
    private(set) var note: Note
    var title: String {
        didSet {
            guard title != oldValue else { return }
            note.title = title
            scheduleSave()
        }
    }
    var paper: PaperStyle {
        didSet {
            guard paper != oldValue else { return }
            note.paper = paper
            thumbnailIsStale = true
            scheduleSave()
        }
    }

    /// Drawing to show when the canvas first appears.
    let initialDrawing: PKDrawing

    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let onSaved: @MainActor (NoteMetadata) -> Void
    @ObservationIgnored private var drawing: PKDrawing
    @ObservationIgnored private var inkBlockID: BlockID?
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var thumbnailIsStale = false
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    init(note: Note, store: NoteStore, onSaved: @escaping @MainActor (NoteMetadata) -> Void) {
        self.note = note
        self.title = note.title
        self.paper = note.paper
        self.store = store
        self.onSaved = onSaved

        // For now an infinite note keeps all its ink in one block under the root.
        let inkBlock = note.children(of: note.rootID).first { block in
            if case .ink = block.content { return true } else { return false }
        }
        inkBlockID = inkBlock?.id
        if case .ink(let content)? = inkBlock?.content {
            drawing = PKDrawing(content)
        } else {
            drawing = PKDrawing()
        }
        initialDrawing = drawing
    }

    func drawingChanged(_ newDrawing: PKDrawing) {
        drawing = newDrawing
        let content = InkContent(newDrawing)
        if let id = inkBlockID {
            try? note.update(id) { $0.content = .ink(content) }
        } else {
            let block = Block(placement: .canvas(origin: .zero), content: .ink(content))
            try? note.insert(block)
            inkBlockID = block.id
        }
        thumbnailIsStale = true
        scheduleSave()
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

    /// Writes pending changes. Writes run off the main thread but in order.
    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty else { return }
        isDirty = false

        note.updatedAt = .now
        let snapshot = note
        let thumbnail: NoteStore.ThumbnailUpdate
        if thumbnailIsStale {
            thumbnail = .replace(Thumbnail.png(for: drawing, paper: paper))
            thumbnailIsStale = false
        } else {
            thumbnail = .keep
        }

        let store = store
        let onSaved = onSaved
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            let result = await Task.detached(priority: .utility) {
                try store.save(snapshot, thumbnail: thumbnail)
            }.result
            if case .success = result {
                onSaved(snapshot.metadata)
            }
        }
    }
}
