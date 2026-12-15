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

    /// Live turn while the rotation handle is dragged; `imageRotated` records the finished turn.
    func rotateImage(_ id: BlockID, to degrees: Double) {
        guard let index = images.firstIndex(where: { $0.id == id }) else { return }
        images[index].edits.rotation = ImageGeometry.normalized(degrees)
        imagesChanged()
    }

    func imageRotated(_ id: BlockID, from start: Double) {
        guard let degrees = images.first(where: { $0.id == id })?.edits.rotation else { return }
        registerUndo(String(localized: "사진 회전")) { $0.setImageRotation(id, start, redo: degrees) }
    }

    private func setImageRotation(_ id: BlockID, _ degrees: Double, redo: Double) {
        rotateImage(id, to: degrees)
        registerUndo(String(localized: "사진 회전")) { $0.setImageRotation(id, redo, redo: degrees) }
    }

    /// The picture editor's result: crop, opacity, border and corners (one
    /// undo step). A new crop keeps the picture's scale, and the part that
    /// stays keeps its place on the canvas (decision 0028).
    func setImageEdits(_ id: BlockID, _ edits: ImageEdits) {
        guard let index = images.firstIndex(where: { $0.id == id }), images[index].edits != edits else { return }
        var state = canvasState
        let old = state.images[index]
        var edits = edits
        if edits.crop == ImageEdits.fullCrop { edits.crop = nil }
        if edits.cropRect != old.edits.cropRect {
            state.images[index].frame = CGRect(ImageGeometry.recropped(Rect(old.frame), from: old.edits.cropRect, to: edits.cropRect,
                                                                       rotation: old.edits.rotation))
        }
        state.images[index].edits = edits
        apply(state, undoName: String(localized: "사진 편집"))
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

    /// Adds a text box holding pasted `string`, centered at `center` (canvas points),
    /// as one undo step. As wide as the text, up to a new box's width.
    @discardableResult
    func pasteText(_ string: String, at center: CGPoint) -> BlockID? {
        let value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if let editingText { endText(editingText) }
        var text = CanvasText(id: BlockID(), text: value, origin: .zero,
                              width: CanvasText.defaultWidth, fontSize: CanvasText.defaultFontSize)
        let natural = (value as NSString).boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: [.font: text.font()], context: nil).width
        text.width = min(max(ceil(natural) + 8, 60), CanvasText.defaultWidth)
        let size = text.frame.size
        text.origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
        texts.append(text)
        selectedImage = nil
        textsChanged()
        registerUndo(String(localized: "붙여넣기")) { $0.setText(text.id, to: nil, redo: text) }
        return text.id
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

    func setTextStyle(_ id: BlockID, _ style: TextBoxStyle?) {
        guard let index = texts.firstIndex(where: { $0.id == id }) else { return }
        texts[index].style = style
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

    // MARK: Formulas (decision 0021)

    /// Typed LaTeX formulas on the canvas.
    private(set) var maths: [CanvasMath] = []

    /// Adds a formula centered at `center` and returns its id.
    @discardableResult
    func addMath(at center: CGPoint, latex: String = CanvasMath.placeholder) -> BlockID {
        let content = MathContent(latex: latex)
        let size = MathRenderer.size(of: content)
        var state = canvasState
        let id = BlockID()
        state.maths.append(CanvasMath(id: id, origin: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2),
                                      content: content, size: size))
        apply(state, undoName: String(localized: "수식 넣기"))
        return id
    }

    func setMath(_ id: BlockID, _ content: MathContent) {
        guard let index = maths.firstIndex(where: { $0.id == id }), maths[index].content != content else { return }
        var state = canvasState
        state.maths[index].content = content
        state.maths[index].size = MathRenderer.size(of: content)
        apply(state, undoName: String(localized: "수식 편집"))
    }

    /// Live position while dragging; `mathMoved` records the finished move.
    func moveMath(_ id: BlockID, to origin: CGPoint) {
        guard let index = maths.firstIndex(where: { $0.id == id }) else { return }
        maths[index].origin = origin
    }

    func mathMoved(_ id: BlockID, from start: CGPoint) {
        guard let index = maths.firstIndex(where: { $0.id == id }), maths[index].origin != start else { return }
        finishEditingText()
        var before = canvasState
        before.maths[index].origin = start
        thumbnailIsStale = true
        scheduleSave()
        // Undo puts the formula back; that step registers the redo.
        registerUndo(String(localized: "수식 이동")) { $0.apply(before, undoName: String(localized: "수식 이동")) }
    }

    func deleteMath(_ id: BlockID) {
        var state = canvasState
        state.maths.removeAll { $0.id == id }
        apply(state, undoName: String(localized: "수식 삭제"))
    }

    // MARK: Graphs, charts, diagrams, sticky notes (decision 0022)

    /// Drawn blocks on the canvas.
    private(set) var items: [CanvasItem] = []

    /// Adds an item centered at `center` and returns its id.
    @discardableResult
    func addItem(_ content: ItemContent, at center: CGPoint, undoName: String) -> BlockID {
        let size = content.size
        var state = canvasState
        let id = BlockID()
        state.items.append(CanvasItem(id: id, origin: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), content: content))
        apply(state, undoName: undoName)
        return id
    }

    /// Changes an item. `shift` is how far its drawing moved inside it (a
    /// diagram re-normalized); the item moves back by as much so nothing jumps.
    func setItem(_ id: BlockID, _ content: ItemContent, shift: CGPoint = .zero) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].content != content || shift != .zero else { return }
        var state = canvasState
        state.items[index].content = content
        state.items[index].origin.x -= shift.x
        state.items[index].origin.y -= shift.y
        apply(state, undoName: String(localized: "편집"))
    }

    func deleteItem(_ id: BlockID) {
        var state = canvasState
        state.items.removeAll { $0.id == id }
        apply(state, undoName: String(localized: "삭제"))
    }

    /// Live position while dragging; `itemMoved` records the finished move.
    func moveItem(_ id: BlockID, to origin: CGPoint) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].origin = origin
    }

    func itemMoved(_ id: BlockID, from start: CGPoint) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].origin != start else { return }
        finishEditingText()
        var before = canvasState
        before.items[index].origin = start
        thumbnailIsStale = true
        scheduleSave()
        registerUndo(String(localized: "이동")) { $0.apply(before, undoName: String(localized: "이동")) }
    }

    // MARK: Cover tape (decision 0023)

    /// Cover tapes, above everything else.
    private(set) var tapes: [CanvasTape] = []

    /// Adds a tape drawn through `points` (canvas points) and returns its id.
    @discardableResult
    func addTape(through points: [CGPoint], width: CGFloat, color: String) -> BlockID? {
        guard !points.isEmpty else { return nil }
        let made = TapeContent.from(canvasPoints: points.map { Point(x: $0.x, y: $0.y) }, width: width, color: color)
        var state = canvasState
        let id = BlockID()
        state.tapes.append(CanvasTape(id: id, origin: CGPoint(x: made.origin.x, y: made.origin.y), content: made.tape))
        apply(state, undoName: String(localized: "가림 테이프"))
        return id
    }

    /// Gives a tape a new path (a snapped shape resized or moved), keeping
    /// its width, color and whether it's revealed.
    func reshapeTape(_ id: BlockID, through points: [CGPoint]) {
        guard !points.isEmpty, let index = tapes.firstIndex(where: { $0.id == id }) else { return }
        let old = tapes[index].content
        let made = TapeContent.from(canvasPoints: points.map { Point(x: $0.x, y: $0.y) }, width: old.width, color: old.color)
        var state = canvasState
        state.tapes[index].origin = CGPoint(x: made.origin.x, y: made.origin.y)
        state.tapes[index].content.points = made.tape.points
        apply(state, undoName: String(localized: "테이프 모양 바꾸기"))
    }

    /// Reveals a covered tape, or covers a revealed one.
    func toggleTape(_ id: BlockID) {
        guard let index = tapes.firstIndex(where: { $0.id == id }) else { return }
        var state = canvasState
        state.tapes[index].content.revealed.toggle()
        apply(state, undoName: state.tapes[index].content.revealed ? String(localized: "테이프 보이기") : String(localized: "테이프 가리기"))
    }

    /// Reveals (true) or covers (false) every tape.
    func setAllTapes(revealed: Bool) {
        guard tapes.contains(where: { $0.content.revealed != revealed }) else { return }
        var state = canvasState
        for i in state.tapes.indices { state.tapes[i].content.revealed = revealed }
        apply(state, undoName: revealed ? String(localized: "모두 보이기") : String(localized: "모두 가리기"))
    }

    /// The eraser passed over these tapes and stamps.
    func eraseMarks(_ ids: Set<BlockID>) {
        guard tapes.contains(where: { ids.contains($0.id) }) || items.contains(where: { $0.content.isStamp && ids.contains($0.id) }) else { return }
        var state = canvasState
        state.tapes.removeAll { ids.contains($0.id) }
        state.items.removeAll { $0.content.isStamp && ids.contains($0.id) }
        apply(state, undoName: String(localized: "지우기"))
    }

    // MARK: Stamps (decision 0024)

    /// A tap with the stamp tool: removes the stamp under `point`, or places
    /// `stamp` centered there.
    func stamp(_ stamp: StampContent, at point: CGPoint) {
        if let hit = items.last(where: { $0.content.isStamp && $0.frame.contains(point) }) {
            var state = canvasState
            state.items.removeAll { $0.id == hit.id }
            apply(state, undoName: String(localized: "스탬프 지우기"))
        } else {
            addItem(.stamp(stamp), at: point, undoName: String(localized: "스탬프"))
        }
    }

    // MARK: Tables

    /// Tables on the canvas.
    private(set) var tables: [CanvasTable] = []

    /// Adds an empty 3 × 3 table centered at `center` and returns its id.
    @discardableResult
    func addTable(at center: CGPoint) -> BlockID {
        let content = TableContent.empty(rows: 3, columns: 3)
        let table = CanvasTable(id: BlockID(), origin: .zero, content: content)
        let frame = table.frame
        var state = canvasState
        state.tables.append(CanvasTable(id: table.id, origin: CGPoint(x: center.x - frame.width / 2, y: center.y - frame.height / 2),
                                        content: content))
        apply(state, undoName: String(localized: "표 넣기"))
        return table.id
    }

    func setTable(_ id: BlockID, _ content: TableContent) {
        guard let index = tables.firstIndex(where: { $0.id == id }), tables[index].content != content else { return }
        var state = canvasState
        state.tables[index].content = content
        apply(state, undoName: String(localized: "표 편집"))
    }

    /// The lasso moved, resized or turned pictures, text boxes and tables
    /// with its ink: pictures take the transform's frame, text boxes move and
    /// their type scales, tables move. One undo step (with the ink, as both
    /// happen in the same touch).
    func transformObjects(_ objects: LassoObjects, by transform: CGAffineTransform) {
        guard !objects.isEmpty else { return }
        let scale = sqrt(abs(transform.a * transform.d - transform.b * transform.c))
        var state = canvasState
        for i in state.images.indices where objects.images.contains(state.images[i].id) {
            state.images[i].frame = state.images[i].frame.applying(transform)
        }
        for i in state.texts.indices where objects.texts.contains(state.texts[i].id) {
            state.texts[i].origin = state.texts[i].origin.applying(transform)
            state.texts[i].fontSize = min(max(state.texts[i].fontSize * scale, 6), 200)
            state.texts[i].width = max(state.texts[i].width * scale, 40)
        }
        for i in state.tables.indices where objects.tables.contains(state.tables[i].id) {
            state.tables[i].origin = state.tables[i].origin.applying(transform)
        }
        for i in state.maths.indices where objects.maths.contains(state.maths[i].id) {
            state.maths[i].origin = state.maths[i].origin.applying(transform)
            state.maths[i].content.fontSize = min(max(state.maths[i].content.fontSize * scale, 8), 200)
            state.maths[i].size = MathRenderer.size(of: state.maths[i].content)
        }
        for i in state.items.indices where objects.items.contains(state.items[i].id) {
            state.items[i].origin = state.items[i].origin.applying(transform)
            state.items[i].content = state.items[i].content.scaled(by: scale)
        }
        for i in state.tapes.indices where objects.tapes.contains(state.tapes[i].id) {
            let tape = state.tapes[i]
            let points = tape.content.points.map { CGPoint(x: tape.origin.x + $0.x, y: tape.origin.y + $0.y).applying(transform) }
            let made = TapeContent.from(canvasPoints: points.map { Point(x: $0.x, y: $0.y) }, width: tape.content.width * scale,
                                        color: tape.content.color)
            state.tapes[i].origin = CGPoint(x: made.origin.x, y: made.origin.y)
            state.tapes[i].content.points = made.tape.points
            state.tapes[i].content.width = made.tape.width
        }
        apply(state, undoName: String(localized: "선택 항목 이동"))
    }

    /// The lasso deleted pictures, text boxes and tables (with its ink).
    func deleteObjects(_ objects: LassoObjects) {
        guard !objects.isEmpty else { return }
        var state = canvasState
        for image in state.images where objects.images.contains(image.id) { removedImageFiles.insert(image.file) }
        state.images.removeAll { objects.images.contains($0.id) }
        state.texts.removeAll { objects.texts.contains($0.id) }
        state.tables.removeAll { objects.tables.contains($0.id) }
        state.maths.removeAll { objects.maths.contains($0.id) }
        state.items.removeAll { objects.items.contains($0.id) }
        state.tapes.removeAll { objects.tapes.contains($0.id) }
        apply(state, undoName: String(localized: "선택 항목 삭제"))
    }

    func deleteTable(_ id: BlockID) {
        var state = canvasState
        state.tables.removeAll { $0.id == id }
        apply(state, undoName: String(localized: "표 삭제"))
    }

    /// Live position while dragging; `tableMoved` records the finished move.
    func moveTable(_ id: BlockID, to origin: CGPoint) {
        guard let index = tables.firstIndex(where: { $0.id == id }) else { return }
        tables[index].origin = origin
    }

    func tableMoved(_ id: BlockID, from start: CGPoint) {
        guard let index = tables.firstIndex(where: { $0.id == id }), tables[index].origin != start else { return }
        finishEditingText()
        var before = canvasState
        before.tables[index].origin = start
        thumbnailIsStale = true
        scheduleSave()
        // Undo puts the table back; that step registers the redo.
        registerUndo(String(localized: "표 이동")) { $0.apply(before, undoName: String(localized: "표 이동")) }
    }

    // MARK: Frames (infinite notes, decision 0018)

    /// Titled regions on an infinite note.
    private(set) var frames: [CanvasFrame] = []

    /// Adds a frame over `rect` (canvas points).
    func addFrame(_ rect: CGRect) {
        guard pages == nil else { return }
        var state = canvasState
        state.frames.append(CanvasFrame(title: CanvasFrame.nextTitle(base: String(localized: "프레임"), existing: frames), rect: Rect(rect)))
        apply(state, undoName: String(localized: "프레임 추가"))
    }

    func renameFrame(_ id: BlockID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = frames.firstIndex(where: { $0.id == id }), frames[index].title != title else { return }
        var state = canvasState
        state.frames[index].title = title
        apply(state, undoName: String(localized: "프레임 이름 변경"))
    }

    /// Changes a frame's size, keeping its top-left corner. Contents don't move.
    func resizeFrame(_ id: BlockID, to size: CGSize) {
        guard let index = frames.firstIndex(where: { $0.id == id }) else { return }
        let minimum = Double(FrameLayerView.minimumSize)
        var state = canvasState
        state.frames[index].rect.width = max(size.width, minimum)
        state.frames[index].rect.height = max(size.height, minimum)
        guard state.frames[index] != frames[index] else { return }
        apply(state, undoName: String(localized: "프레임 크기 조절"))
    }

    /// Removes the frame; what was inside stays where it is.
    func deleteFrame(_ id: BlockID) {
        var state = canvasState
        state.frames.removeAll { $0.id == id }
        apply(state, undoName: String(localized: "프레임 삭제"))
    }

    /// Moves a frame and everything whose center is inside it.
    func moveFrame(_ id: BlockID, by delta: CGPoint) {
        guard delta != .zero, let index = frames.firstIndex(where: { $0.id == id }) else { return }
        let frame = frames[index]
        func inside(_ point: CGPoint) -> Bool { frame.contains(Point(x: point.x, y: point.y)) }
        var state = canvasState
        state.frames[index].rect.origin = Point(x: frame.rect.minX + delta.x, y: frame.rect.minY + delta.y)
        let shift = CGAffineTransform(translationX: delta.x, y: delta.y)
        var movedInk = false
        let strokes = drawing.strokes.map { stroke in
            let bounds = stroke.renderBounds
            guard inside(CGPoint(x: bounds.midX, y: bounds.midY)) else { return stroke }
            movedInk = true
            // A new stroke, not a copy with a new transform: the canvas skips
            // redrawing a stroke it already drew, so on the second move the
            // ink would stay on screen where it was (until the next zoom).
            return PKStroke(ink: stroke.ink, path: stroke.path, transform: stroke.transform.concatenating(shift),
                            mask: stroke.mask, randomSeed: stroke.randomSeed)
        }
        if movedInk { state.drawing = PKDrawing(strokes: strokes) }
        for i in state.images.indices where inside(CGPoint(x: state.images[i].frame.midX, y: state.images[i].frame.midY)) {
            state.images[i].frame = state.images[i].frame.offsetBy(dx: delta.x, dy: delta.y)
        }
        for i in state.texts.indices where inside(state.texts[i].origin) {
            state.texts[i].origin = CGPoint(x: state.texts[i].origin.x + delta.x, y: state.texts[i].origin.y + delta.y)
        }
        for i in state.tables.indices where inside(CGPoint(x: state.tables[i].frame.midX, y: state.tables[i].frame.midY)) {
            state.tables[i].origin = CGPoint(x: state.tables[i].origin.x + delta.x, y: state.tables[i].origin.y + delta.y)
        }
        for i in state.maths.indices where inside(CGPoint(x: state.maths[i].frame.midX, y: state.maths[i].frame.midY)) {
            state.maths[i].origin = CGPoint(x: state.maths[i].origin.x + delta.x, y: state.maths[i].origin.y + delta.y)
        }
        for i in state.items.indices where inside(CGPoint(x: state.items[i].frame.midX, y: state.items[i].frame.midY)) {
            state.items[i].origin = CGPoint(x: state.items[i].origin.x + delta.x, y: state.items[i].origin.y + delta.y)
        }
        for i in state.tapes.indices where inside(CGPoint(x: state.tapes[i].frame.midX, y: state.tapes[i].frame.midY)) {
            state.tapes[i].origin = CGPoint(x: state.tapes[i].origin.x + delta.x, y: state.tapes[i].origin.y + delta.y)
        }
        apply(state, undoName: String(localized: "프레임 이동"))
    }

    /// Everything a frame edit can change, so undo puts it back exactly.
    private struct CanvasState {
        var drawing: PKDrawing
        var images: [CanvasImage]
        var texts: [CanvasText]
        var frames: [CanvasFrame]
        var tables: [CanvasTable]
        var maths: [CanvasMath]
        var items: [CanvasItem]
        var tapes: [CanvasTape]
    }

    private var canvasState: CanvasState {
        CanvasState(drawing: drawing, images: images, texts: texts, frames: frames, tables: tables, maths: maths, items: items,
                    tapes: tapes)
    }

    private func apply(_ state: CanvasState, undoName: String, registersUndo: Bool = true) {
        var state = state
        if let editing = editingText, finishEditingText(), !texts.contains(where: { $0.id == editing }) {
            state.texts.removeAll { $0.id == editing }   // an empty box went away
        }
        let before = canvasState
        if state.drawing != drawing {
            drawing = state.drawing
            replacement = DrawingReplacement(drawing: state.drawing)
            scheduleRecognition()
        }
        images = state.images
        texts = state.texts
        frames = state.frames
        tables = state.tables
        tapes = state.tapes
        if state.maths != maths || state.items != items {
            maths = state.maths
            items = state.items
            scheduleRecognition()
        }
        if let selectedImage, !images.contains(where: { $0.id == selectedImage }) { self.selectedImage = nil }
        thumbnailIsStale = true
        scheduleSave()
        if registersUndo { registerUndo(undoName) { $0.apply(before, undoName: undoName) } }
    }

    /// Finishes the text box being edited as its own undo step before
    /// another edit takes a snapshot for undo. Otherwise that snapshot held
    /// the unfinished box, and undoing everything brought back a box whose
    /// adding had already been undone (`-debugFuzz`). Not while undoing or
    /// redoing, whose steps restore what they recorded. Returns whether it did.
    @discardableResult
    private func finishEditingText() -> Bool {
        guard let editingText, let manager = undoManager(), !manager.isUndoing, !manager.isRedoing else { return false }
        endText(editingText)
        return true
    }

    /// Everything a page edit changes, so undo puts the pages back exactly (decision 0010).
    private struct PageState {
        var canvas: CanvasState
        var pageCount: Int
        var pdfPages: [Int?]?
        var bookmarks: [Int]
        var recognizedPages: [String]?
    }

    private var pageState: PageState {
        PageState(canvas: canvasState, pageCount: pageCount, pdfPages: pdfPages, bookmarks: bookmarks,
                  recognizedPages: note.recognizedPages)
    }

    private func registerPageUndo(from before: PageState, name: String) {
        registerUndo(name) { $0.restorePages(before, undoName: name) }
    }

    private func restorePages(_ state: PageState, undoName: String) {
        let current = pageState
        pageCount = state.pageCount
        pdfPages = state.pdfPages
        note.pdfPages = state.pdfPages
        bookmarks = state.bookmarks
        note.bookmarks = state.bookmarks
        note.recognizedPages = state.recognizedPages
        visiblePage = min(visiblePage, pageCount - 1)
        apply(state.canvas, undoName: undoName, registersUndo: false)
        registerPageUndo(from: current, name: undoName)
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
        finishEditingText()
        let before = pageState
        editPDFPages { $0.insert($0.remove(at: page), at: target) }
        var order = Array(0..<pageCount)
        order.insert(order.remove(at: page), at: target)
        // order[new] = old  →  new position of each old page
        var newIndex = [Int](repeating: 0, count: pageCount)
        for (new, old) in order.enumerated() { newIndex[old] = new }
        rearrangePages { newIndex[$0] }
        fitPagesToInk()
        registerPageUndo(from: before, name: String(localized: "페이지 이동"))
    }

    /// The current state for rendering page thumbnails and exports.
    var snapshot: NoteSnapshot {
        NoteSnapshot(title: title, drawing: drawing, paper: paper, pages: pages, pdf: pdfURL,
                     images: images.map { (frame: $0.frame, url: imageURL($0.file), edits: $0.edits) }, texts: texts, tables: tables,
                     pictures: renderedPictures, tapes: tapes, stamps: stamps)
    }

    /// Stamp items, drawn above the ink rather than with the other items.
    var stamps: [CanvasItem] { items.filter(\.content.isStamp) }

    /// Drawn blocks and formulas typeset for this paper, for exports and
    /// thumbnails, bottom to top as on screen (formulas above graphs, charts and notes).
    private var renderedPictures: [(frame: CGRect, rendered: VectorPicture)] {
        items.filter { !$0.content.isStamp }.map { (frame: $0.frame, rendered: ItemRenderer.render($0.content, dark: paper.isDark)) }
            + maths.map { (frame: $0.frame, rendered: MathRenderer.render($0.content, dark: paper.isDark)) }
    }

    /// Inserts a blank page after `page`, moving later ink down.
    func insertPage(after page: Int) {
        guard pageLayout != nil else { return }
        finishEditingText()
        let before = pageState
        editPDFPages { $0.insert(nil, at: min(page + 1, $0.endIndex)) }
        rearrangePages { index in index > page ? index + 1 : index }
        pageCount += 1
        fitPagesToInk()
        registerPageUndo(from: before, name: String(localized: "페이지 추가"))
    }

    /// Deletes `page` and its ink, moving later ink up. One page always remains.
    /// A PDF page is only hidden; the PDF file is left as imported.
    func deletePage(_ page: Int) {
        guard pageCount > 1 else { return }
        finishEditingText()
        let before = pageState
        editPDFPages { $0.remove(at: page) }
        rearrangePages { index in index == page ? nil : (index > page ? index - 1 : index) }
        pageCount -= 1
        fitPagesToInk()
        visiblePage = min(visiblePage, pageCount - 1)
        registerPageUndo(from: before, name: String(localized: "페이지 삭제"))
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

    /// Adds pages until no ink hangs past the last page: a tall stroke (a
    /// scaled-up lasso drop) whose page moved to the end, or ink moved down
    /// by an inserted page (`-debugFuzz`: ink below the last page).
    private func fitPagesToInk() {
        guard let pageLayout, pdf == nil, !drawing.strokes.isEmpty else { return }
        let bottom = drawing.bounds.maxY
        guard bottom.isFinite else { return }
        while bottom > pageLayout.frame(ofPage: pageCount - 1).maxY { pageCount += 1 }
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
                // Kept until the note closes, so undo can bring the page back.
                removedImageFiles.insert(image.file)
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
        tables = tables.compactMap { table in
            var table = table
            let page = pageLayout.pageIndex(atY: table.frame.midY, pageCount: pageCount)
            guard let target = newIndex(page) else { return nil }
            table.origin.y += CGFloat(Double(target - page) * pageLayout.stride)
            return table
        }
        maths = maths.compactMap { math in
            var math = math
            let page = pageLayout.pageIndex(atY: math.frame.midY, pageCount: pageCount)
            guard let target = newIndex(page) else { return nil }
            math.origin.y += CGFloat(Double(target - page) * pageLayout.stride)
            return math
        }
        items = items.compactMap { item in
            var item = item
            let page = pageLayout.pageIndex(atY: item.frame.midY, pageCount: pageCount)
            guard let target = newIndex(page) else { return nil }
            item.origin.y += CGFloat(Double(target - page) * pageLayout.stride)
            return item
        }
        tapes = tapes.compactMap { tape in
            var tape = tape
            let page = pageLayout.pageIndex(atY: tape.frame.midY, pageCount: pageCount)
            guard let target = newIndex(page) else { return nil }
            tape.origin.y += CGFloat(Double(target - page) * pageLayout.stride)
            return tape
        }
        if let selectedImage, !kept.contains(where: { $0.id == selectedImage }) { self.selectedImage = nil }
        // Bookmarks and recognized handwriting stay with their page.
        bookmarks = bookmarks.compactMap(newIndex).sorted()
        if let old = note.recognizedPages {
            var moved: [String] = []
            for (index, text) in old.enumerated() {
                guard let target = newIndex(index) else { continue }
                if moved.count <= target { moved += Array(repeating: "", count: target - moved.count + 1) }
                moved[target] = text
            }
            note.recognizedPages = moved
        }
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

    /// One frame of an infinite note, for sharing as a PDF or PNG.
    func frameExport(_ id: BlockID) -> (pdf: NoteExport, png: NoteImageExport)? {
        guard let frame = frames.first(where: { $0.id == id }) else { return nil }
        let snapshot = { @MainActor [weak self] () -> NoteSnapshot? in
            guard let self, let current = frames.first(where: { $0.id == id }) else { return nil }
            var snapshot = self.snapshot
            snapshot.region = CGRect(current.rect)
            snapshot.title = current.title
            return snapshot
        }
        return (NoteExport(title: frame.title, snapshot: snapshot), NoteImageExport(title: frame.title, page: nil, snapshot: snapshot))
    }

    /// What the canvas and paper need to lay out pages.
    var pages: PaperPages? {
        pageLayout.map { PaperPages(layout: $0, count: pageCount, pdfPages: pdf == nil ? nil : pdfPages) }
    }

    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let onSaved: @MainActor (NoteMetadata) -> Void
    @ObservationIgnored private var drawing: PKDrawing
    #if DEBUG
    /// The current ink, for debug checks (`-debugFuzz`).
    var debugDrawing: PKDrawing { drawing }
    #endif
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var thumbnailIsStale = false
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    /// Handwriting recognition, run a few seconds after writing stops.
    @ObservationIgnored private var pendingRecognition: Task<Void, Never>?
    @ObservationIgnored private var recognitionIsStale = false
    private static let recognitionDelay: Duration = .seconds(4)
    @ObservationIgnored private var lastWrite: Task<Void, Never>?
    /// The note as this editor last read or wrote it, and when the file was
    /// written: the base for merging changes synced from another device (0016).
    @ObservationIgnored private var diskBase: Note
    @ObservationIgnored private var diskDate: Date?

    init(note: Note, store: NoteStore, onSaved: @escaping @MainActor (NoteMetadata) -> Void) {
        self.note = note
        diskBase = note
        diskDate = store.modificationDate(of: note.id)
        self.title = note.title
        self.paper = note.paper
        self.store = store
        self.onSaved = onSaved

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
            drawing = PKDrawing(InkContent(strokes: note.canvasInk()))
        }
        initialDrawing = drawing
        images = Self.loadImages(from: note)
        texts = Self.loadTexts(from: note)
        tables = Self.loadTables(from: note)
        maths = Self.loadMaths(from: note)
        items = Self.loadItems(from: note)
        tapes = Self.loadTapes(from: note)
        frames = note.kind == .infinite ? note.canvasFrames : []
        // Reopened before the closed editor stored the text it read: this
        // note's text is older than its ink, and saving it would write the
        // old text over the new one. Read the ink here too.
        if Self.closedRecognitions[note.id] != nil { scheduleRecognition() }
        // A merge may have left the searchable transcript text behind the recordings.
        if !note.recordings.isEmpty || note.transcriptText != nil {
            updateTranscriptText()
            // `note` here is the parameter, as loaded; `self.note` has the rebuilt text.
            if self.note.transcriptText != note.transcriptText { isDirty = true }
        }
    }

    /// Bumped whenever the ink changes (for caches of it, like audio sync's).
    @ObservationIgnored private(set) var drawingVersion = 0

    func drawingChanged(_ newDrawing: PKDrawing) {
        // Undo and redo bring strokes back to where they were; only a stroke
        // drawn now counts as writing on the last page (`-debugFuzz` seeds
        // 257, 296, 326, 383, 385: undoing a delete added a page).
        let replaying = undoManager()?.isUndoing == true || undoManager()?.isRedoing == true
        let added = !replaying && newDrawing.strokes.count == drawing.strokes.count + 1
        drawing = newDrawing
        drawingVersion += 1
        if added {
            // Writing on the last page adds a blank one after it (a pasted
            // stroke may land further down).
            if let pageLayout, pdf == nil, let last = newDrawing.strokes.last?.renderBounds, last.maxY.isFinite {
                while last.maxY >= pageLayout.frame(ofPage: pageCount - 1).minY { pageCount += 1 }
            }
        } else {
            // A lasso drop can put any stroke anywhere, even pages down.
            fitPagesToInk()
        }
        thumbnailIsStale = true
        scheduleRecognition()
        scheduleSave()
    }

    // MARK: Recordings (decision 0031)

    /// The note's audio recordings, oldest first.
    var recordings: [Recording] { note.recordings }
    /// Transcripts read from their sidecars, by recording.
    private(set) var transcripts: [UUID: Transcript] = [:]
    @ObservationIgnored private var removedRecordingFiles: Set<String> = []

    func recordingURL(_ recording: Recording) -> URL { store.attachmentURL(recording.file, of: note.id) }

    /// Moves a finished recording's audio into the note's folder and lists it.
    func addRecording(_ recording: Recording, audio: URL) throws {
        try store.attach(audio, as: recording.file, to: note.id)
        try? FileManager.default.removeItem(at: audio)
        // Already listed (attached in the background before this editor saved it): only the file was refreshed.
        guard !note.recordings.contains(where: { $0.id == recording.id }) else { return }
        note.recordings.append(recording)
        note.recordings.sort { $0.start < $1.start }
        scheduleSave()
        saveNow()
    }

    /// The transcript of `recording`, read from its sidecar on first use.
    func transcript(of recording: Recording) -> Transcript? {
        if let cached = transcripts[recording.id] { return cached }
        guard let file = recording.transcriptFile,
              let data = try? Data(contentsOf: store.attachmentURL(file, of: note.id)),
              let transcript = try? JSONDecoder().decode(Transcript.self, from: data) else { return nil }
        transcripts[recording.id] = transcript
        return transcript
    }

    /// Writes the dictated text of `id` next to its audio and adds it to the note's searchable text.
    func setTranscript(_ transcript: Transcript, for id: UUID) throws {
        guard let index = note.recordings.firstIndex(where: { $0.id == id }) else { return }
        let file = Recording.fileNames(for: id).transcript
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try store.attach(encoder.encode(transcript), as: file, to: note.id)
        transcripts[id] = transcript
        note.recordings[index].transcriptFile = file
        updateTranscriptText()
        scheduleSave()
        saveNow()
    }

    #if DEBUG
    /// Makes this many next saves fail (debug checks).
    @ObservationIgnored var debugFailSaves = 0
    /// Unsaved changes (debug checks).
    var isDirtyForChecks: Bool { isDirty }
    #endif

    /// Waits for the saves started so far, then whether the note on disk lists recording `id`.
    func savedNoteLists(_ id: UUID) async -> Bool {
        await waitForWrites()
        let store = store, noteID = note.id
        return await Task.detached { (try? store.load(noteID))?.recordings.contains { $0.id == id } ?? false }.value
    }

    /// Removes a recording from the note; its files go when the note closes.
    func deleteRecording(_ id: UUID) {
        guard let index = note.recordings.firstIndex(where: { $0.id == id }) else { return }
        let removed = note.recordings.remove(at: index)
        // A part still kept pending (its save hadn't been confirmed) would
        // be added back on the next open: it goes with the recording.
        if !PendingRecordings.claimed.contains(id) { PendingRecordings.remove(id) }
        removedRecordingFiles.formUnion([removed.file] + (removed.transcriptFile.map { [$0] } ?? []))
        transcripts[id] = nil
        updateTranscriptText()
        scheduleSave()
        saveNow()
    }

    private func updateTranscriptText() {
        let text = note.recordings.compactMap { transcript(of: $0)?.text }.filter { !$0.isEmpty }.joined(separator: "\n")
        note.transcriptText = text.isEmpty ? nil : text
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

    /// Handwriting on each page, for finding a page (page notes; `nil` until recognized).
    var recognizedPages: [String]? { note.recognizedPages }

    /// Recognizes now if the ink changed, or if this page note has no
    /// per-page text yet (notes recognized before pages were kept apart).
    func recognizeIfNeeded() async {
        if pages != nil, note.recognizedPages == nil { recognitionIsStale = true }
        pendingRecognition?.cancel()
        await recognizeNow()
    }

    /// The note's searchable text (handwriting, then typed text) and, for a
    /// page note, the handwriting on each page.
    nonisolated private static func recognize(_ drawing: PKDrawing, pages: PaperPages?, typed: [String]) -> (text: String, pages: [String]?) {
        let perPage = pages.map { HandwritingRecognizer.recognizePages(drawing, pages: $0) }
        let handwriting = perPage.map { $0.filter { !$0.isEmpty }.joined(separator: "\n") }
            ?? HandwritingRecognizer.recognize(drawing, pages: nil)
        return (([handwriting] + typed).filter { !$0.isEmpty }.joined(separator: "\n"), perPage)
    }

    /// Reads the current ink and stores the text with the next save.
    private func recognizeNow() async {
        guard recognitionIsStale else { return }
        recognitionIsStale = false
        let drawing = drawing
        let pages = pages
        let typed = texts.map(\.text) + maths.map(\.content.latex) + items.map(\.content.searchText)
        let result = await HandwritingRecognizer.offPool { Self.recognize(drawing, pages: pages, typed: typed) }
        // Newer ink arrived while recognizing: that run will store its own text.
        guard !recognitionIsStale, note.recognizedText != result.text || note.recognizedPages != result.pages else { return }
        note.recognizedText = result.text
        note.recognizedPages = result.pages
        scheduleSave()
    }

    /// Saves now and, if the ink changed since the last recognition, finishes
    /// recognizing it in the background even after the editor has closed.
    /// Notes whose closed editor is still reading its handwriting.
    private static var closedRecognitions: [UUID: Int] = [:]

    func close() {
        if let editingText { endText(editingText) }
        for file in removedImageFiles where !images.contains(where: { $0.file == file }) {
            store.removeAttachment(file, of: note.id)
        }
        removedImageFiles = []
        isClosed = true
        let removedRecordings = removedRecordingFiles
        removedRecordingFiles = []
        pendingRecognition?.cancel()
        pendingRecognition = nil
        saveNow()
        // Parts kept after their save wasn't confirmed (marked attached) that the
        // saved note now lists are safe in it: they go, so a later deletion (also
        // on another device) isn't undone by adding them back.
        let kept = PendingRecordings.all().filter { $0.noteID == note.id && $0.attachedAt != nil && !PendingRecordings.claimed.contains($0.id) }.map(\.id)
        if !removedRecordings.isEmpty || !kept.isEmpty {
            // Deleted recordings' files go once the note on disk no longer lists
            // them: if this last save fails, the recording stays with its audio.
            let previous = lastWrite, store = store, id = note.id
            lastWrite = Task {
                await previous?.value
                let confirmed = await Task.detached(priority: .utility) { () -> [UUID] in
                    guard let saved = try? store.load(id) else { return [] }
                    let listed = Set(saved.recordingFiles)
                    for file in removedRecordings where !listed.contains(file) { store.removeAttachment(file, of: id) }
                    return kept.filter { part in saved.recordings.contains { $0.id == part } }
                }.value
                for part in confirmed where !PendingRecordings.claimed.contains(part) { PendingRecordings.remove(part) }
            }
        }
        guard recognitionIsStale else { return }
        recognitionIsStale = false
        let drawing = drawing
        let pages = pages
        let typed = texts.map(\.text) + maths.map(\.content.latex) + items.map(\.content.searchText)
        let store = store
        let id = note.id
        let onSaved = onSaved
        let previous = lastWrite
        Self.closedRecognitions[id, default: 0] += 1
        Task {
            await previous?.value
            let recognized = await HandwritingRecognizer.offPool { Self.recognize(drawing, pages: pages, typed: typed) }
            let result = await Task.detached(priority: .utility) {
                try store.update(id) {
                    $0.recognizedText = recognized.text
                    $0.recognizedPages = recognized.pages
                }
            }.result
            Self.closedRecognitions[id, default: 1] -= 1
            if Self.closedRecognitions[id] == 0 { Self.closedRecognitions[id] = nil }
            // Read back now, on the main thread: the library may have changed
            // the note (tags, folder, …) since this write, and the metadata
            // it returned would put the old values back in the list.
            if case .success(let meta) = result { onSaved(store.metadata(of: id) ?? meta) }
        }
    }

    /// Counts changes waiting to be saved, so a save can tell whether the
    /// editor changed while it was being written.
    @ObservationIgnored private var changeCount = 0

    private func scheduleSave() {
        isDirty = true
        changeCount += 1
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
        // What the snapshot's library fields (folder, tags, …) were read
        // against. A save still queued behind another must compare with this,
        // not with what the earlier save wrote: that one may have taken the
        // library's change, which this older snapshot doesn't have yet.
        let libraryBase = diskBase.metadata
        let changesAtSnapshot = changeCount
        let renderThumbnail = thumbnailIsStale
        thumbnailIsStale = false
        let paper = paper
        var failThis = false
        #if DEBUG
        if debugFailSaves > 0 {
            debugFailSaves -= 1
            failThis = true
        }
        #endif
        let fail = failThis

        let store = store
        let onSaved = onSaved
        let previous = lastWrite
        let drawing = drawing
        let pages = pages
        let pdfURL = pdfURL
        let images = images
        let texts = texts
        let tables = tables
        let maths = maths
        let items = items
        let tapes = tapes
        let stamps = stamps
        let renderedPictures = renderedPictures
        let frames = frames
        let imageFiles = images.map { (frame: $0.frame, url: imageURL($0.file), edits: $0.edits) }
        lastWrite = Task {
            await previous?.value
            // Start from the blocks the previous save wrote, so tiles and pages keep their ids.
            var base = snapshot
            base.adoptBlocks(of: self.note)
            let diskBase = self.diskBase
            let diskDate = self.diskDate
            let result = await Task.detached(priority: .utility) { [base] () throws -> (note: Note, date: Date?, merged: Bool, local: Note) in
                if fail { throw CocoaError(.fileWriteUnknown) }
                var snapshot = base
                if let pages {
                    let strokes = InkContent(drawing).strokes
                    try snapshot.setPages(pages.layout.split(strokes, pageCount: pages.count), size: pages.layout.pageSize)
                } else {
                    try snapshot.setCanvasInk(InkContent(drawing).strokes)
                }
                if pages == nil { try snapshot.setCanvasFrames(frames) }
                try Self.storeImages(images, in: &snapshot, pages: pages)
                try Self.storeTexts(texts, in: &snapshot, pages: pages)
                try Self.storeTables(tables, in: &snapshot, pages: pages)
                try Self.storeMaths(maths, in: &snapshot, pages: pages)
                try Self.storeItems(items, in: &snapshot, pages: pages)
                try Self.storeTapes(tapes, in: &snapshot, pages: pages)
                let thumbnail: NoteStore.ThumbnailUpdate =
                    renderThumbnail ? .replace(Thumbnail.png(for: drawing, paper: paper, pages: pages, pdf: pdfURL,
                                                              images: imageFiles, texts: texts, tables: tables,
                                                              pictures: renderedPictures, tapes: tapes, stamps: stamps)) : .keep
                // Another device changed the note since this editor read it: merge, don't overwrite.
                // Read and written with no other write in between (the library's, a closed editor's).
                return try store.withWriteLock { () throws -> (note: Note, date: Date?, merged: Bool, local: Note) in
                    var merged = false
                    var local = snapshot
                    if store.coordinated, store.modificationDate(of: snapshot.id) != diskDate,
                       let disk = try? store.load(snapshot.id), disk != diskBase,
                       // Only the library's fields (title, tags, folder…) changed:
                       // kept below without a merge, which would replace the
                       // note on screen and clear its undo history.
                       disk.blocks != diskBase.blocks || disk.paper != diskBase.paper
                        || disk.bookmarks != diskBase.bookmarks || disk.pdfPages != diskBase.pdfPages {
                        local = snapshot
                        snapshot = NoteMerge.merge(base: diskBase, local: snapshot, remote: disk).note
                        merged = true
                        #if DEBUG
                        print("[OpenInk] save merged with disk: \(snapshot.canvasInk().count) strokes")
                        #endif
                    } else if let disk = store.metadata(of: snapshot.id) {
                        // The library (another window) may have moved, favorited, renamed,
                        // tagged or reordered the note since this editor read it: keep that.
                        snapshot = NoteMerge.keepingLibraryChanges(snapshot, base: libraryBase, disk: disk)
                    }
                    try store.save(snapshot, thumbnail: thumbnail)
                    return (snapshot, store.modificationDate(of: snapshot.id), merged, local)
                }
            }.result
            if case .success(let saved) = result {
                if saved.merged, self.changeCount != changesAtSnapshot {
                    // Edited while this merging save was written: showing the
                    // merged note would drop those edits (they aren't in it).
                    // Keep what's on screen and merge again with the next save
                    // (already scheduled by the edit): its base is this save's
                    // own snapshot, whose block ids the editor takes on, and
                    // the old disk date makes it read the merged note back.
                    self.note.adoptBlocks(of: saved.local)
                    self.diskBase = saved.local
                } else if saved.merged {
                    self.diskBase = saved.note
                    self.diskDate = saved.date
                    // Recordings added, changed or deleted here while this save was
                    // being written aren't in the merged note: keep them.
                    var merged = saved.note
                    merged.recordings = Self.reapplying(from: snapshot.recordings, to: self.note.recordings, onto: merged.recordings)
                    self.adopt(merged)
                    self.scheduleSave()   // writes a thumbnail of the merged note
                } else {
                    self.diskBase = saved.note
                    self.diskDate = saved.date
                    self.note.adoptBlocks(of: saved.note)
                    // Library changes kept by the save become this editor's too,
                    // so its next save doesn't write the old values back.
                    self.note = NoteMerge.keepingLibraryChanges(self.note, base: base.metadata, disk: saved.note.metadata)
                    if self.title != self.note.title { self.title = self.note.title }
                }
                // As stored now: a library change made while this save was
                // writing is on disk but not in `saved` (see `close`).
                onSaved(store.metadata(of: saved.note.id) ?? saved.note.metadata)
            } else {
                // Not on disk: the next save (at the latest on close) tries again.
                self.isDirty = true
                if renderThumbnail { self.thumbnailIsStale = true }
                // Closed while it was being written: no later save will come, so try once more now.
                if self.isClosed, !self.retriedAfterClose {
                    self.retriedAfterClose = true
                    self.saveNow()
                }
            }
        }
    }

    // MARK: Sync

    /// `merged` with the recording changes made between `before` and `now`.
    private static func reapplying(from before: [Recording], to now: [Recording], onto merged: [Recording]) -> [Recording] {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let current = Set(now.map(\.id))
        var result = merged.filter { old[$0.id] == nil || current.contains($0.id) }
        for recording in now where old[recording.id] != recording {
            if let index = result.firstIndex(where: { $0.id == recording.id }) { result[index] = recording } else { result.append(recording) }
        }
        return result.sorted { $0.start < $1.start }
    }

    /// Waits for the saves started so far to reach the disk.
    func waitForWrites() async {
        // A write may chain another (a retry after closing): wait until none is added.
        while let task = lastWrite {
            await task.value
            if task == lastWrite { return }
        }
    }

    /// The editor closed: a save failing after this is tried once more.
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var retriedAfterClose = false

    /// Called when synced files changed: if this note was written by another
    /// device and there are no unsaved edits here, shows the new version.
    /// Unsaved edits are merged when they are saved instead.
    func reloadIfChangedOnDisk() {
        guard store.coordinated, !isDirty, editingText == nil else { return }
        let id = note.id
        let store = store
        let known = diskDate
        guard store.modificationDate(of: id) != known else { return }
        let previous = lastWrite
        Task {
            await previous?.value
            guard let disk = await Task.detached(operation: { try? store.load(id) }).value,
                  !self.isDirty, disk != self.diskBase else { return }
            self.diskBase = disk
            self.diskDate = store.modificationDate(of: id)
            #if DEBUG
            print("[OpenInk] reloaded from disk: \(disk.canvasInk().count) strokes")
            #endif
            self.adopt(disk)
            self.onSaved(disk.metadata)
        }
    }

    /// Shows `note` (a merged or synced version) in place of what's on screen.
    /// Undo history is cleared: its steps refer to the replaced state.
    private func adopt(_ newNote: Note) {
        // A recording the synced version no longer lists was deleted on another
        // device (a merge keeps every recording it doesn't know was deleted):
        // a part of it still kept pending here must not add it back.
        let kept = Set(newNote.recordings.map(\.id))
        for recording in note.recordings where !kept.contains(recording.id) && !PendingRecordings.claimed.contains(recording.id) {
            PendingRecordings.remove(recording.id)
        }
        note = newNote
        if title != newNote.title { title = newNote.title }
        if paper != newNote.paper { paper = newNote.paper }
        pdfPages = newNote.pdfPages
        bookmarks = newNote.bookmarks
        if let pageLayout {
            pageCount = max(newNote.pages.count, 1)
            drawing = PKDrawing(InkContent(strokes: pageLayout.join(newNote.pageInk)))
        } else {
            drawing = PKDrawing(InkContent(strokes: newNote.canvasInk()))
        }
        replacement = DrawingReplacement(drawing: drawing)
        drawingVersion += 1
        images = Self.loadImages(from: newNote)
        texts = Self.loadTexts(from: newNote)
        tables = Self.loadTables(from: newNote)
        maths = Self.loadMaths(from: newNote)
        items = Self.loadItems(from: newNote)
        tapes = Self.loadTapes(from: newNote)
        frames = newNote.kind == .infinite ? newNote.canvasFrames : []
        transcripts = [:]
        // A merge on either side may have left text of a deleted recording behind: save the rebuilt text.
        let storedText = newNote.transcriptText
        updateTranscriptText()
        if note.transcriptText != storedText { scheduleSave() }
        if let selectedImage, !images.contains(where: { $0.id == selectedImage }) { self.selectedImage = nil }
        undoManager()?.removeAllActions()
        onUndoChange()
        thumbnailIsStale = true
        scheduleRecognition()
    }

    /// Image blocks as canvas pictures: page placements are relative to their page.
    private static func loadImages(from note: Note) -> [CanvasImage] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasImage? in
            guard case .image(let file, let size, let edits) = block.content else { return nil }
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
            return CanvasImage(id: block.id, file: file, frame: CGRect(origin: origin, size: CGSize(width: size.width, height: size.height)),
                               edits: edits)
        }
        .sorted { $0.id.description < $1.id.description }
    }

    private static func loadTexts(from note: Note) -> [CanvasText] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasText? in
            guard case .textBox(let text, let width, let fontSize, let style) = block.content else { return nil }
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
            return CanvasText(id: block.id, text: text, origin: origin, width: width, fontSize: fontSize, style: style)
        }
        .sorted { $0.id.description < $1.id.description }
    }

    private static func loadTables(from note: Note) -> [CanvasTable] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasTable? in
            guard case .table(let content) = block.content else { return nil }
            switch block.placement {
            case .canvas(let point):
                return CanvasTable(id: block.id, origin: CGPoint(x: point.x, y: point.y), content: content)
            case .page(let index, let point):
                let page = layout?.frame(ofPage: index).origin ?? .zero
                return CanvasTable(id: block.id, origin: CGPoint(x: page.x + point.x, y: page.y + point.y), content: content)
            case .flow:
                return nil
            }
        }
        .sorted { $0.id.description < $1.id.description }
    }

    private static func loadMaths(from note: Note) -> [CanvasMath] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasMath? in
            guard case .math(let content) = block.content else { return nil }
            let size = MathRenderer.size(of: content)
            switch block.placement {
            case .canvas(let point):
                return CanvasMath(id: block.id, origin: CGPoint(x: point.x, y: point.y), content: content, size: size)
            case .page(let index, let point):
                let page = layout?.frame(ofPage: index).origin ?? .zero
                return CanvasMath(id: block.id, origin: CGPoint(x: page.x + point.x, y: page.y + point.y), content: content, size: size)
            case .flow:
                return nil
            }
        }
        .sorted { $0.id.description < $1.id.description }
    }

    private static func loadItems(from note: Note) -> [CanvasItem] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasItem? in
            guard let content = ItemContent(block.content) else { return nil }
            switch block.placement {
            case .canvas(let point):
                return CanvasItem(id: block.id, origin: CGPoint(x: point.x, y: point.y), content: content)
            case .page(let index, let point):
                let page = layout?.frame(ofPage: index).origin ?? .zero
                return CanvasItem(id: block.id, origin: CGPoint(x: page.x + point.x, y: page.y + point.y), content: content)
            case .flow:
                return nil
            }
        }
        .sorted { $0.id.description < $1.id.description }
    }

    private static func loadTapes(from note: Note) -> [CanvasTape] {
        let layout = note.kind == .page ? note.pageLayout : nil
        return note.blocks.values.compactMap { block -> CanvasTape? in
            guard case .tape(let content) = block.content else { return nil }
            switch block.placement {
            case .canvas(let point):
                return CanvasTape(id: block.id, origin: CGPoint(x: point.x, y: point.y), content: content)
            case .page(let index, let point):
                let page = layout?.frame(ofPage: index).origin ?? .zero
                return CanvasTape(id: block.id, origin: CGPoint(x: page.x + point.x, y: page.y + point.y), content: content)
            case .flow:
                return nil
            }
        }
        .sorted { $0.id.description < $1.id.description }
    }

    nonisolated private static func storeTapes(_ tapes: [CanvasTape], in note: inout Note, pages: PaperPages?) throws {
        for block in note.blocks.values {
            if case .tape = block.content { try note.remove(block.id) }
        }
        for tape in tapes {
            let placement: Placement
            if let pages {
                let index = pages.layout.pageIndex(atY: tape.frame.midY, pageCount: pages.count)
                let page = pages.layout.frame(ofPage: index).origin
                placement = .page(index: index, origin: Point(x: tape.origin.x - page.x, y: tape.origin.y - page.y))
            } else {
                placement = .canvas(origin: Point(x: tape.origin.x, y: tape.origin.y))
            }
            try note.insert(Block(id: tape.id, placement: placement, content: .tape(tape.content)))
        }
    }

    /// Replaces the note's drawn-item blocks with `items`, keeping their ids.
    nonisolated private static func storeItems(_ items: [CanvasItem], in note: inout Note, pages: PaperPages?) throws {
        for block in note.blocks.values where ItemContent(block.content) != nil {
            try note.remove(block.id)
        }
        for item in items {
            let placement: Placement
            if let pages {
                let index = pages.layout.pageIndex(atY: item.frame.midY, pageCount: pages.count)
                let page = pages.layout.frame(ofPage: index).origin
                placement = .page(index: index, origin: Point(x: item.origin.x - page.x, y: item.origin.y - page.y))
            } else {
                placement = .canvas(origin: Point(x: item.origin.x, y: item.origin.y))
            }
            try note.insert(Block(id: item.id, placement: placement, content: item.content.block))
        }
    }

    /// Replaces the note's formula blocks with `maths`, keeping their ids.
    nonisolated private static func storeMaths(_ maths: [CanvasMath], in note: inout Note, pages: PaperPages?) throws {
        for block in note.blocks.values {
            if case .math = block.content { try note.remove(block.id) }
        }
        for math in maths {
            let placement: Placement
            if let pages {
                let index = pages.layout.pageIndex(atY: math.frame.midY, pageCount: pages.count)
                let page = pages.layout.frame(ofPage: index).origin
                placement = .page(index: index, origin: Point(x: math.origin.x - page.x, y: math.origin.y - page.y))
            } else {
                placement = .canvas(origin: Point(x: math.origin.x, y: math.origin.y))
            }
            try note.insert(Block(id: math.id, placement: placement, content: .math(math.content)))
        }
    }

    /// Replaces the note's table blocks with `tables`, keeping their ids.
    nonisolated private static func storeTables(_ tables: [CanvasTable], in note: inout Note, pages: PaperPages?) throws {
        for block in note.blocks.values {
            if case .table = block.content { try note.remove(block.id) }
        }
        for table in tables {
            let placement: Placement
            if let pages {
                let index = pages.layout.pageIndex(atY: table.frame.midY, pageCount: pages.count)
                let page = pages.layout.frame(ofPage: index).origin
                placement = .page(index: index, origin: Point(x: table.origin.x - page.x, y: table.origin.y - page.y))
            } else {
                placement = .canvas(origin: Point(x: table.origin.x, y: table.origin.y))
            }
            try note.insert(Block(id: table.id, placement: placement, content: .table(table.content)))
        }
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
                                  content: .textBox(text: text.text, width: text.width, fontSize: text.fontSize, style: text.style)))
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
                                  content: .image(file: image.file, size: Size(width: image.frame.width, height: image.frame.height),
                                                  edits: image.edits)))
        }
    }
}
