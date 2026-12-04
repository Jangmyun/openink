import Foundation
import Observation
import OpenInkCore
import PencilKit

/// An open note being edited. Autosaves one second after the last change.
/// While editing, the canvas's `PKDrawing` is the source of truth for ink;
/// it is converted into the note's ink block off the main thread on save,
/// so drawing never waits on converting thousands of strokes.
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

    /// Page layout for a page note; `nil` for an infinite note.
    let pageLayout: PageLayout?
    /// Pages in a page note. There is always one blank page after the last
    /// page with ink, so writing can simply continue onto it.
    private(set) var pageCount: Int

    /// What the canvas and paper need to lay out pages.
    var pages: PaperPages? {
        pageLayout.map { PaperPages(layout: $0, count: pageCount) }
    }

    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let onSaved: @MainActor (NoteMetadata) -> Void
    @ObservationIgnored private var drawing: PKDrawing
    @ObservationIgnored private let inkBlockID: BlockID
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var thumbnailIsStale = false
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    /// Handwriting recognition, run a few seconds after writing stops.
    @ObservationIgnored private var pendingRecognition: Task<Void, Never>?
    @ObservationIgnored private var recognitionIsStale = false
    private static let recognitionDelay: Duration = .seconds(4)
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
        inkBlockID = inkBlock?.id ?? BlockID()

        if note.kind == .page {
            let layout = PageLayout()
            pageLayout = layout
            pageCount = max(note.pages.count, 1)
            drawing = PKDrawing(InkContent(strokes: layout.join(note.pageInk)))
        } else {
            pageLayout = nil
            pageCount = 0
            if case .ink(let content)? = inkBlock?.content {
                drawing = PKDrawing(content)
            } else {
                drawing = PKDrawing()
            }
        }
        initialDrawing = drawing
    }

    func drawingChanged(_ newDrawing: PKDrawing) {
        drawing = newDrawing
        if let pageLayout, let last = newDrawing.strokes.last?.renderBounds,
           last.maxY >= pageLayout.frame(ofPage: pageCount - 1).minY {
            pageCount += 1
        }
        thumbnailIsStale = true
        scheduleRecognition()
        scheduleSave()
    }

    // MARK: Handwriting recognition

    private func scheduleRecognition() {
        recognitionIsStale = true
        pendingRecognition?.cancel()
        pendingRecognition = Task { [weak self] in
            try? await Task.sleep(for: Self.recognitionDelay)
            guard !Task.isCancelled else { return }
            await self?.recognizeNow()
        }
    }

    /// Reads the current ink and stores the text with the next save.
    private func recognizeNow() async {
        guard recognitionIsStale else { return }
        recognitionIsStale = false
        let drawing = drawing
        let pages = pages
        let text = await Task.detached(priority: .utility) {
            HandwritingRecognizer.recognize(drawing, pages: pages)
        }.value
        // Newer ink arrived while recognizing: that run will store its own text.
        guard !recognitionIsStale, note.recognizedText != text else { return }
        note.recognizedText = text
        scheduleSave()
    }

    /// Saves now and, if the ink changed since the last recognition, finishes
    /// recognizing it in the background even after the editor has closed.
    func close() {
        pendingRecognition?.cancel()
        pendingRecognition = nil
        saveNow()
        guard recognitionIsStale else { return }
        recognitionIsStale = false
        let drawing = drawing
        let pages = pages
        let store = store
        let id = note.id
        let onSaved = onSaved
        let previous = lastWrite
        Task {
            await previous?.value
            let result = await Task.detached(priority: .utility) {
                let text = HandwritingRecognizer.recognize(drawing, pages: pages)
                return try store.update(id) { $0.recognizedText = text }
            }.result
            if case .success(let meta) = result { onSaved(meta) }
        }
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
        let renderThumbnail = thumbnailIsStale
        thumbnailIsStale = false
        let paper = paper

        let store = store
        let onSaved = onSaved
        let previous = lastWrite
        let drawing = drawing
        let inkBlockID = inkBlockID
        let pages = pages
        lastWrite = Task {
            await previous?.value
            let result = await Task.detached(priority: .utility) {
                var snapshot = snapshot
                if let pages {
                    let strokes = InkContent(drawing).strokes
                    try snapshot.setPages(pages.layout.split(strokes, pageCount: pages.count), size: pages.layout.pageSize)
                } else {
                    try Self.storeInk(drawing, in: &snapshot, blockID: inkBlockID)
                }
                let thumbnail: NoteStore.ThumbnailUpdate =
                    renderThumbnail ? .replace(Thumbnail.png(for: drawing, paper: paper, pages: pages)) : .keep
                try store.save(snapshot, thumbnail: thumbnail)
            }.result
            if case .success = result {
                onSaved(snapshot.metadata)
            }
        }
    }

    /// Puts the drawing into the note's single ink block, creating the block
    /// on the first stroke. An infinite note keeps all its ink there for now.
    nonisolated private static func storeInk(_ drawing: PKDrawing, in note: inout Note, blockID: BlockID) throws {
        let content = InkContent(drawing)
        if note[blockID] != nil {
            try note.update(blockID) { $0.content = .ink(content) }
        } else if !content.strokes.isEmpty {
            try note.insert(Block(id: blockID, placement: .canvas(origin: .zero), content: .ink(content)))
        }
    }
}
