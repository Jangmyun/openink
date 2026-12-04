import Foundation
import Observation
import OpenInkCore
import PencilKit
import UIKit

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

    /// PDF behind the pages, for a note made from a PDF.
    @ObservationIgnored let pdf: CGPDFDocument?
    @ObservationIgnored let pdfURL: URL?
    /// The PDF's table of contents, read on first use.
    @ObservationIgnored lazy var pdfOutline: [PDFOutlineEntry] = pdfURL.map { PDFOutlineEntry.read(from: $0) } ?? []

    /// Pictures on the canvas, and the one being edited.
    private(set) var images: [CanvasImage] = []
    var selectedImage: BlockID?

    func imageURL(_ file: String) -> URL { store.attachmentURL(file, of: note.id) }

    /// Adds a picture centered at `center` (canvas points), about 420pt wide.
    func addImage(_ image: UIImage, at center: CGPoint) {
        guard let data = image.noteJPEG() else { return }
        let file = "img-\(UUID().uuidString).jpg"
        do {
            try store.attach(data, as: file, to: note.id)
        } catch {
            return
        }
        let width = min(420, image.size.width)
        let height = width * image.size.height / max(image.size.width, 1)
        let item = CanvasImage(id: BlockID(), file: file,
                               frame: CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height))
        insertImage(item, at: images.endIndex, name: String(localized: "사진 넣기"))
        selectedImage = item.id
    }

    /// Live frame while dragging; `imageMoved` records the finished move.
    func moveImage(_ id: BlockID, to frame: CGRect) {
        guard let index = images.firstIndex(where: { $0.id == id }) else { return }
        images[index].frame = frame
        imagesChanged()
    }

    func imageMoved(_ id: BlockID, from start: CGRect) {
        guard let frame = images.first(where: { $0.id == id })?.frame else { return }
        registerUndo(String(localized: "사진 이동")) { $0.setImageFrame(id, start, redo: frame) }
    }

    private func setImageFrame(_ id: BlockID, _ frame: CGRect, redo: CGRect) {
        moveImage(id, to: frame)
        registerUndo(String(localized: "사진 이동")) { $0.setImageFrame(id, redo, redo: frame) }
    }

    /// Removes a picture. Its file stays until the note closes, so undo can bring it back.
    func deleteImage(_ id: BlockID) {
        guard let index = images.firstIndex(where: { $0.id == id }) else { return }
        let removed = images.remove(at: index)
        if selectedImage == id { selectedImage = nil }
        removedImageFiles.insert(removed.file)
        imagesChanged()
        registerUndo(String(localized: "사진 삭제")) { $0.insertImage(removed, at: index, name: String(localized: "사진 삭제")) }
    }

    private func insertImage(_ image: CanvasImage, at index: Int, name: String) {
        images.insert(image, at: min(index, images.endIndex))
        removedImageFiles.remove(image.file)
        imagesChanged()
        registerUndo(name) { $0.deleteImage(image.id) }
    }

    @ObservationIgnored private var removedImageFiles: Set<String> = []

    // MARK: Undo

    /// Supplies the canvas's undo manager, shared with ink, and tells the tool bar when undo changes.
    @ObservationIgnored var undoManager: () -> UndoManager? = { nil }
    @ObservationIgnored var onUndoChange: () -> Void = {}

    private func registerUndo(_ name: String, _ action: @escaping @MainActor (NoteDocument) -> Void) {
        guard let manager = undoManager() else { return }
        manager.registerUndo(withTarget: self) { document in
            MainActor.assumeIsolated { action(document) }
        }
        manager.setActionName(name)
        onUndoChange()
    }

    private func imagesChanged() {
        thumbnailIsStale = true
        scheduleSave()
    }

    /// Typed text boxes, and the one being edited.
    private(set) var texts: [CanvasText] = []
    private(set) var editingText: BlockID?

    /// Adds an empty text box at `center` and starts editing it.
    func addText(at center: CGPoint) {
        if let editingText { endText(editingText) }
        let text = CanvasText(id: BlockID(), text: "", origin: CGPoint(x: center.x - CanvasText.defaultWidth / 2, y: center.y - 20),
                              width: CanvasText.defaultWidth, fontSize: CanvasText.defaultFontSize)
        texts.append(text)
        editingText = text.id
        textBeforeEditing = nil
        selectedImage = nil
    }

    func editText(_ id: BlockID?) {
        if let editingText, editingText != id { endText(editingText) }
        if id != editingText { textBeforeEditing = texts.first { $0.id == id } }
        editingText = id
        if id != nil { selectedImage = nil }
    }

    /// The box as it was when editing started; nil for a new box.
    @ObservationIgnored private var textBeforeEditing: CanvasText?

    func changeText(_ id: BlockID, to value: String) {
        guard let index = texts.firstIndex(where: { $0.id == id }), texts[index].text != value else { return }
        texts[index].text = value
        textsChanged()
    }

    func moveText(_ id: BlockID, to origin: CGPoint) {
        guard let index = texts.firstIndex(where: { $0.id == id }) else { return }
        texts[index].origin = origin
        textsChanged()
    }

    func setTextFontSize(_ id: BlockID, _ size: CGFloat) {
        guard let index = texts.firstIndex(where: { $0.id == id }) else { return }
        texts[index].fontSize = size
        textsChanged()
    }

    /// Stops editing; a box left empty is removed.
    func endText(_ id: BlockID) {
        guard editingText == id else { return }
        editingText = nil
        if let index = texts.firstIndex(where: { $0.id == id }),
           texts[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            texts.remove(at: index)
            textsChanged()
        }
        // One undo step for the whole edit: typing, moving, or clearing the box.
        let before = textBeforeEditing, after = texts.first { $0.id == id }
        textBeforeEditing = nil
        if before != after {
            registerUndo(before == nil ? String(localized: "텍스트 상자 추가") : String(localized: "텍스트 편집")) { $0.setText(id, to: before, redo: after) }
        }
    }

    private func setText(_ id: BlockID, to value: CanvasText?, redo: CanvasText?) {
        if editingText == id { editingText = nil }
        let index = texts.firstIndex { $0.id == id }
        switch (index, value) {
        case let (index?, value?): texts[index] = value
        case let (index?, nil): texts.remove(at: index)
        case let (nil, value?): texts.append(value)
        case (nil, nil): break
        }
        textsChanged()
        registerUndo(String(localized: "텍스트 편집")) { $0.setText(id, to: redo, redo: value) }
    }

    private func textsChanged() {
        thumbnailIsStale = true
        scheduleRecognition()
        scheduleSave()
    }

    /// The page in the middle of the screen (page notes).
    private(set) var visiblePage = 0
    /// Set when the document rewrites the drawing (page insert/delete).
    private(set) var replacement: DrawingReplacement?

    func visiblePageChanged(_ page: Int) { visiblePage = page }

    /// Set to scroll the canvas to a page.
    private(set) var pageJump: PageJump?

    func jump(toPage page: Int) {
        pageJump = PageJump(page: min(max(page, 0), pageCount - 1))
    }

    /// Moves a page to a new position, carrying its ink.
    func movePage(_ page: Int, to target: Int) {
        guard page != target, (0..<pageCount).contains(page), (0..<pageCount).contains(target) else { return }
        editPDFPages { $0.insert($0.remove(at: page), at: target) }
        var order = Array(0..<pageCount)
        order.insert(order.remove(at: page), at: target)
        // order[new] = old  →  new position of each old page
        var newIndex = [Int](repeating: 0, count: pageCount)
        for (new, old) in order.enumerated() { newIndex[old] = new }
        rearrangePages { newIndex[$0] }
    }

    /// The current state for rendering page thumbnails and exports.
    var snapshot: NoteSnapshot {
        NoteSnapshot(title: title, drawing: drawing, paper: paper, pages: pages, pdf: pdfURL,
                     images: images.map { (frame: $0.frame, url: imageURL($0.file)) }, texts: texts)
    }

    /// Inserts a blank page after `page`, moving later ink down.
    func insertPage(after page: Int) {
        guard pageLayout != nil else { return }
        editPDFPages { $0.insert(nil, at: min(page + 1, $0.endIndex)) }
        rearrangePages { index in index > page ? index + 1 : index }
        pageCount += 1
    }

    /// Deletes `page` and its ink, moving later ink up. One page always remains.
    /// A PDF page is only hidden; the PDF file is left as imported.
    func deletePage(_ page: Int) {
        guard pageCount > 1 else { return }
        editPDFPages { $0.remove(at: page) }
        rearrangePages { index in index == page ? nil : (index > page ? index - 1 : index) }
        pageCount -= 1
        visiblePage = min(visiblePage, pageCount - 1)
    }

    /// PDF notes: which PDF page is behind each page.
    private(set) var pdfPages: [Int?]?

    /// Bookmarked pages, ascending.
    private(set) var bookmarks: [Int] = []

    func toggleBookmark(_ page: Int) {
        if let index = bookmarks.firstIndex(of: page) {
            bookmarks.remove(at: index)
        } else {
            bookmarks = (bookmarks + [page]).sorted()
        }
        note.bookmarks = bookmarks
        scheduleSave()
    }

    /// The page showing PDF page `pdfPage`, or nil if it was deleted.
    func page(showingPDFPage pdfPage: Int) -> Int? {
        guard let pages else { return nil }
        return (0..<pages.count).first { pages.pdfPage($0) == pdfPage }
    }

    private func editPDFPages(_ change: (inout [Int?]) -> Void) {
        guard pdf != nil else { return }
        var map = pdfPages ?? (0..<pageCount).map { Optional($0) }
        change(&map)
        pdfPages = map
        note.pdfPages = map
    }

    /// Moves each stroke from its page to `newIndex(page)`, dropping it for `nil`.
    private func rearrangePages(_ newIndex: (Int) -> Int?) {
        guard let pageLayout else { return }
        var strokes: [PKStroke] = []
        for stroke in drawing.strokes {
            let page = pageLayout.pageIndex(atY: stroke.renderBounds.midY, pageCount: pageCount)
            guard let target = newIndex(page) else { continue }
            var moved = stroke
            let dy = CGFloat(Double(target - page) * pageLayout.stride)
            moved.transform = stroke.transform.concatenating(CGAffineTransform(translationX: 0, y: dy))
            strokes.append(moved)
        }
        // Pictures travel with their page too.
        var kept: [CanvasImage] = []
        for var image in images {
            let page = pageLayout.pageIndex(atY: image.frame.midY, pageCount: pageCount)
            guard let target = newIndex(page) else {
                store.removeAttachment(image.file, of: note.id)
                continue
            }
            image.frame.origin.y += CGFloat(Double(target - page) * pageLayout.stride)
            kept.append(image)
        }
        images = kept
        texts = texts.compactMap { text in
            var text = text
            let page = pageLayout.pageIndex(atY: text.origin.y, pageCount: pageCount)
            guard let target = newIndex(page) else { return nil }
            text.origin.y += CGFloat(Double(target - page) * pageLayout.stride)
            return text
        }
        if let selectedImage, !kept.contains(where: { $0.id == selectedImage }) { self.selectedImage = nil }
        // Bookmarks stay on their page.
        bookmarks = bookmarks.compactMap(newIndex).sorted()
        note.bookmarks = bookmarks

        let rearranged = PKDrawing(strokes: strokes)
        drawing = rearranged
        replacement = DrawingReplacement(drawing: rearranged)
        thumbnailIsStale = true
        scheduleRecognition()
        scheduleSave()
    }

    /// The visible page (or the whole infinite note) as a PNG.
    var imageExport: NoteImageExport {
        NoteImageExport(title: title, page: pages == nil ? nil : visiblePage) { [weak self] in
            guard let self else { return nil }
            return snapshot
        }
    }

    /// The note as it looks now, for sharing as a PDF.
    var export: NoteExport {
        NoteExport(title: title) { [weak self] in
            guard let self else { return nil }
            return snapshot
        }
    }

    /// What the canvas and paper need to lay out pages.
    var pages: PaperPages? {
        pageLayout.map { PaperPages(layout: $0, count: pageCount, pdfPages: pdf == nil ? nil : pdfPages) }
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

        pdfURL = note.pdfFile.map { store.attachmentURL($0, of: note.id) }
        pdf = pdfURL.flatMap { CGPDFDocument($0 as CFURL) }
        pdfPages = note.pdfPages
        bookmarks = note.bookmarks

        if note.kind == .page {
            let layout = note.pageLayout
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
        images = Self.loadImages(from: note)
        texts = Self.loadTexts(from: note)
    }

    func drawingChanged(_ newDrawing: PKDrawing) {
        drawing = newDrawing
        if let pageLayout, pdf == nil, let last = newDrawing.strokes.last?.renderBounds,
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
        let typed = texts.map(\.text)
        let text = await Task.detached(priority: .utility) {
            ([HandwritingRecognizer.recognize(drawing, pages: pages)] + typed).filter { !$0.isEmpty }.joined(separator: "\n")
        }.value
        // Newer ink arrived while recognizing: that run will store its own text.
        guard !recognitionIsStale, note.recognizedText != text else { return }
        note.recognizedText = text
        scheduleSave()
    }

    /// Saves now and, if the ink changed since the last recognition, finishes
    /// recognizing it in the background even after the editor has closed.
    func close() {
        if let editingText { endText(editingText) }
        for file in removedImageFiles where !images.contains(where: { $0.file == file }) {
            store.removeAttachment(file, of: note.id)
        }
        removedImageFiles = []
        pendingRecognition?.cancel()
        pendingRecognition = nil
        saveNow()
        guard recognitionIsStale else { return }
        recognitionIsStale = false
        let drawing = drawing
        let pages = pages
        let typed = texts.map(\.text)
        let store = store
        let id = note.id
        let onSaved = onSaved
        let previous = lastWrite
        Task {
            await previous?.value
            let result = await Task.detached(priority: .utility) {
                let text = ([HandwritingRecognizer.recognize(drawing, pages: pages)] + typed)
                    .filter { !$0.isEmpty }.joined(separator: "\n")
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
        let pdfURL = pdfURL
        let images = images
        let texts = texts
        let imageFiles = images.map { (frame: $0.frame, url: imageURL($0.file)) }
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
                try Self.storeImages(images, in: &snapshot, pages: pages)
                try Self.storeTexts(texts, in: &snapshot, pages: pages)
                let thumbnail: NoteStore.ThumbnailUpdate =
                    renderThumbnail ? .replace(Thumbnail.png(for: drawing, paper: paper, pages: pages, pdf: pdfURL,
                                                              images: imageFiles, texts: texts)) : .keep
                try store.save(snapshot, thumbnail: thumbnail)
            }.result
            if case .success = result {
                onSaved(snapshot.metadata)
            }
        }
    }

    /// Image blocks as canvas pictures: page placements are relative to their page.
    private static func loadImages(from note: Note) -> [CanvasImage] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasImage? in
            guard case .image(let file, let size) = block.content else { return nil }
            let origin: CGPoint
            switch block.placement {
            case .canvas(let point):
                origin = CGPoint(x: point.x, y: point.y)
            case .page(let index, let point):
                let page = layout?.frame(ofPage: index).origin ?? .zero
                origin = CGPoint(x: page.x + point.x, y: page.y + point.y)
            case .flow:
                return nil
            }
            return CanvasImage(id: block.id, file: file, frame: CGRect(origin: origin, size: CGSize(width: size.width, height: size.height)))
        }
        .sorted { $0.id.description < $1.id.description }
    }

    private static func loadTexts(from note: Note) -> [CanvasText] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasText? in
            guard case .textBox(let text, let width, let fontSize) = block.content else { return nil }
            let origin: CGPoint
            switch block.placement {
            case .canvas(let point):
                origin = CGPoint(x: point.x, y: point.y)
            case .page(let index, let point):
                let page = layout?.frame(ofPage: index).origin ?? .zero
                origin = CGPoint(x: page.x + point.x, y: page.y + point.y)
            case .flow:
                return nil
            }
            return CanvasText(id: block.id, text: text, origin: origin, width: width, fontSize: fontSize)
        }
        .sorted { $0.id.description < $1.id.description }
    }

    nonisolated private static func storeTexts(_ texts: [CanvasText], in note: inout Note, pages: PaperPages?) throws {
        for block in note.blocks.values {
            if case .textBox = block.content { try note.remove(block.id) }
        }
        for text in texts where !text.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let placement: Placement
            if let pages {
                let index = pages.layout.pageIndex(atY: text.origin.y, pageCount: pages.count)
                let page = pages.layout.frame(ofPage: index).origin
                placement = .page(index: index, origin: Point(x: text.origin.x - page.x, y: text.origin.y - page.y))
            } else {
                placement = .canvas(origin: Point(x: text.origin.x, y: text.origin.y))
            }
            try note.insert(Block(id: text.id, placement: placement,
                                  content: .textBox(text: text.text, width: text.width, fontSize: text.fontSize)))
        }
    }

    /// Replaces the note's image blocks with `images`, keeping their ids.
    nonisolated private static func storeImages(_ images: [CanvasImage], in note: inout Note, pages: PaperPages?) throws {
        for block in note.blocks.values {
            if case .image = block.content { try note.remove(block.id) }
        }
        for image in images {
            let placement: Placement
            if let pages {
                let index = pages.layout.pageIndex(atY: image.frame.midY, pageCount: pages.count)
                let page = pages.layout.frame(ofPage: index).origin
                placement = .page(index: index, origin: Point(x: image.frame.minX - page.x, y: image.frame.minY - page.y))
            } else {
                placement = .canvas(origin: Point(x: image.frame.minX, y: image.frame.minY))
            }
            try note.insert(Block(id: image.id, placement: placement,
                                  content: .image(file: image.file, size: Size(width: image.frame.width, height: image.frame.height))))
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
