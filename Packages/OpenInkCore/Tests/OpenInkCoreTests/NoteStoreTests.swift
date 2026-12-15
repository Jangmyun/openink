import Foundation
import Testing
@testable import OpenInkCore

@Suite struct NoteStoreTests {
    let store: NoteStore

    init() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "OpenInkTests-\(UUID().uuidString)")
        store = try NoteStore(directory: dir)
    }

    private func sampleNote(title: String = "Sample", updatedAt: Date = Date()) throws -> Note {
        var note = Note(title: title, kind: .infinite)
        note.updatedAt = updatedAt
        let stroke = InkStroke(tool: .fountainPen, color: "#112233FF", width: 3, points: [
            InkPoint(location: Point(x: 1, y: 2), timeOffset: 0, size: Size(width: 3, height: 3), opacity: 0.875, pressure: 0.375, altitude: 1.5),
            InkPoint(location: Point(x: 5, y: 8), timeOffset: 0.015625, size: Size(width: 4, height: 4), opacity: 1, pressure: 0.75, altitude: 1.5),
        ], createdAt: Date(timeIntervalSince1970: 1_800_000_000))
        try note.insert(Block(placement: .canvas(origin: .zero), content: .ink(InkContent(strokes: [stroke]))))
        return note
    }

    // Values in `sampleNote` are exact in Float32, the precision ink points are stored at (0019).
    @Test func saveThenLoadIsLossless() throws {
        let note = try sampleNote()
        try store.save(note)
        #expect(try store.load(note.id) == note)
    }

    /// A save that starts while `update` is between its read and its write
    /// waits for it, so the update can't put the older ink back over it
    /// (`-debugFuzz`: a closed editor storing recognized text, or the
    /// library tagging a note, while the reopened editor saved).
    @Test func saveDuringUpdateIsNotOverwritten() throws {
        let note = try sampleNote()
        try store.save(note)
        var newer = note
        try newer.setCanvasInk(note.canvasInk() + note.canvasInk().map { $0.offset(by: Point(x: 100, y: 0)) })
        let store = store, id = note.id
        let loaded = DispatchSemaphore(value: 0), done = DispatchSemaphore(value: 0)
        Thread {
            _ = try? store.update(id) { note in
                loaded.signal()
                Thread.sleep(forTimeInterval: 0.3)
                note.tags = ["late"]
            }
            done.signal()
        }.start()
        loaded.wait()
        try store.save(newer)
        done.wait()
        #expect(try store.load(id).canvasInk().count == 2)
    }

    /// A page note's ink as saved equals what loading it reads back, so a
    /// merge that uses the saved note as its base sees no change in it.
    @Test func pageInkSavesAsItLoads() throws {
        var note = Note(title: "pages", kind: .page)
        let stroke = InkStroke(tool: .pen, color: "#000000FF", width: 3, points: [
            InkPoint(location: Point(x: 10.123456789, y: 20.987654321), timeOffset: 0.1234567, size: Size(width: 3.33333, height: 3.33333), opacity: 0.77777, pressure: 0.3333333, altitude: 1.23456789),
            InkPoint(location: Point(x: 30.1, y: 40.7), timeOffset: 0.2, size: Size(width: 3, height: 3), opacity: 1, pressure: 0.5, altitude: 1.5),
        ])
        try note.setPages([[stroke], []], size: PageLayout.a4)
        try store.save(note)
        let loaded = try store.load(note.id)
        #expect(loaded.blocks == note.blocks)
        let merged = NoteMerge.merge(base: note, local: note, remote: loaded).note
        #expect(merged.pageInk.joined().count == 1)
    }

    @Test func listReturnsMetadataNewestFirst() throws {
        let old = try sampleNote(title: "Old", updatedAt: Date(timeIntervalSince1970: 100))
        let new = try sampleNote(title: "New", updatedAt: Date(timeIntervalSince1970: 200))
        try store.save(old)
        try store.save(new)
        #expect(try store.list().map(\.title) == ["New", "Old"])
    }

    @Test func listSkipsUnreadableFolders() throws {
        try store.save(try sampleNote())
        let junk = store.directory.appending(path: "broken.oink")
        try FileManager.default.createDirectory(at: junk, withIntermediateDirectories: true)
        #expect(try store.list().count == 1)
    }

    @Test func blocksEncodeAsJSONObject() throws {
        let note = try sampleNote()
        try store.save(note)
        let data = try Data(contentsOf: store.folder(for: note.id).appending(path: "note.json"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let blocks = try #require(json["blocks"] as? [String: Any])
        #expect(blocks.keys.contains(note.rootID.rawValue.uuidString))
    }

    @Test func thumbnailReplaceKeepRemove() throws {
        let note = try sampleNote()
        try store.save(note, thumbnail: .replace(Data([1, 2, 3])))
        try store.save(note, thumbnail: .keep)
        #expect(try Data(contentsOf: store.thumbnailURL(for: note.id)) == Data([1, 2, 3]))
        try store.save(note, thumbnail: .remove)
        #expect(!FileManager.default.fileExists(atPath: store.thumbnailURL(for: note.id).path(percentEncoded: false)))
    }

    @Test func duplicateCopiesBlocksWithNewIdentity() throws {
        let note = try sampleNote()
        try store.save(note, thumbnail: .replace(Data([9])))
        let copyMeta = try store.duplicate(note.id, title: "Copy")
        let copy = try store.load(copyMeta.id)
        #expect(copy.id != note.id)
        #expect(copy.title == "Copy")
        #expect(copy.blocks == note.blocks)
        #expect(try Data(contentsOf: store.thumbnailURL(for: copy.id)) == Data([9]))
    }

    @Test func paperIsSavedAndListed() throws {
        var note = try sampleNote()
        note.paper = PaperStyle(color: .slate, pattern: .grid, spacing: .wide)
        try store.save(note)
        #expect(try store.load(note.id).paper == note.paper)
        #expect(try store.list().first?.paper == note.paper)
    }

    @Test func notesWithoutPaperDecodeWithDefault() throws {
        let note = try sampleNote()
        try store.save(note)
        // Strip "paper" to simulate a file written before paper styles existed.
        for file in ["note.json", "meta.json"] {
            let url = store.folder(for: note.id).appending(path: file)
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            json["paper"] = nil
            try JSONSerialization.data(withJSONObject: json).write(to: url)
        }
        #expect(try store.load(note.id).paper == .default)
        #expect(try store.list().first?.paper == nil)
    }

    @Test func deleteRemovesNote() throws {
        let note = try sampleNote()
        try store.save(note)
        try store.delete(note.id)
        #expect(try store.list().isEmpty)
        #expect(throws: (any Error).self) { try store.load(note.id) }
    }

    @Test func folderAndFavoriteRoundTrip() throws {
        var note = try sampleNote()
        let folder = Folder(name: "수업")
        note.folderID = folder.id
        note.isFavorite = true
        try store.save(note)
        try store.saveFolders([folder])
        let listed = try #require(try store.list().first)
        #expect(listed.folderID == folder.id)
        #expect(listed.isFavorite)
        #expect(try store.listFolders() == [folder])
    }

    @Test func notesWithoutFolderFieldsDecode() throws {
        let note = try sampleNote()
        try store.save(note)
        for file in ["note.json", "meta.json"] {
            let url = store.folder(for: note.id).appending(path: file)
            var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            json["folderID"] = nil
            json["isFavorite"] = nil
            try JSONSerialization.data(withJSONObject: json).write(to: url)
        }
        #expect(try store.load(note.id).isFavorite == false)
        #expect(try store.list().first?.folderID == nil)
    }

    @Test func updateKeepsThumbnail() throws {
        let note = try sampleNote()
        try store.save(note, thumbnail: .replace(Data([1, 2, 3])))
        let meta = try store.update(note.id) { $0.isFavorite = true }
        #expect(meta.isFavorite)
        #expect(try Data(contentsOf: store.thumbnailURL(for: note.id)) == Data([1, 2, 3]))
    }

    @Test func noFoldersFileMeansNoFolders() throws {
        #expect(try store.listFolders().isEmpty)
    }

    @Test func folderSubtreeAndPath() {
        let a = Folder(name: "a")
        let b = Folder(name: "b", parentID: a.id)
        let c = Folder(name: "c", parentID: b.id)
        let d = Folder(name: "d")
        let folders = [a, b, c, d]
        #expect(folders.subtree(of: a.id) == [a.id, b.id, c.id])
        #expect(folders.path(to: c.id).map(\.name) == ["a", "b", "c"])
    }

    @Test func customPaperColorDecidesDarkness() {
        var paper = PaperStyle.default
        #expect(!paper.isDark)
        paper.customColor = "#1A2B3CFF"
        #expect(paper.isDark)
        #expect(paper.backgroundHex == "#1A2B3CFF")
        paper.customColor = "#FFE4B5FF"
        #expect(!paper.isDark)
    }

    @Test func customPaperColorRoundTrips() throws {
        var note = try sampleNote()
        note.paper.customColor = "#334455FF"
        try store.save(note)
        #expect(try store.load(note.id).paper.customColor == "#334455FF")
    }

    @Test func recognizedTextIsListed() throws {
        var note = try sampleNote()
        try store.save(note)
        #expect(try store.list().first?.recognizedText == nil)
        note.recognizedText = "테스트 필기"
        try store.save(note)
        #expect(try store.list().first?.recognizedText == "테스트 필기")
        #expect(try store.load(note.id).recognizedText == "테스트 필기")
    }

    @Test func duplicateCopiesAttachedPDF() throws {
        var note = Note(title: "pdf", kind: .page)
        note.pdfFile = "document.pdf"
        note.pageSize = Size(width: 820, height: 1061)
        let source = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        try Data("%PDF-1.4 fake".utf8).write(to: source)
        try store.attach(source, as: "document.pdf", to: note.id)
        try store.save(note)

        let copy = try store.duplicate(note.id, title: "copy")
        let loaded = try store.load(copy.id)
        #expect(loaded.pdfFile == "document.pdf")
        #expect(loaded.pageLayout.pageSize.height == 1061)
        #expect(try Data(contentsOf: store.attachmentURL("document.pdf", of: copy.id)) == Data("%PDF-1.4 fake".utf8))
    }

    @Test func imageBlocksRoundTripAndDuplicateCopiesFiles() throws {
        var note = Note(title: "img", kind: .infinite)
        try store.attach(Data([9, 9, 9]), as: "img-1.jpg", to: note.id)
        try note.insert(Block(placement: .canvas(origin: Point(x: 10, y: 20)), content: .image(file: "img-1.jpg", size: Size(width: 300, height: 200))))
        try store.save(note)
        #expect(try store.load(note.id) == note)
        #expect(note.imageFiles == ["img-1.jpg"])

        let copy = try store.duplicate(note.id, title: "copy")
        #expect(try Data(contentsOf: store.attachmentURL("img-1.jpg", of: copy.id)) == Data([9, 9, 9]))
    }

    @Test func textBoxesRoundTrip() throws {
        var note = Note(title: "text", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: Point(x: 5, y: 6)), content: .textBox(text: "안녕\nOpenInk", width: 400, fontSize: 20)))
        try store.save(note)
        #expect(try store.load(note.id) == note)
    }

    @Test func tagsRoundTripAndNormalize() throws {
        var note = try sampleNote()
        note.tags = Tags.parse("수업, #중요  시험 #수업")
        #expect(note.tags == ["수업", "중요", "시험"])
        try store.save(note)
        #expect(try store.list().first?.tags == ["수업", "중요", "시험"])
        #expect(try store.load(note.id).tags == note.tags)
    }

    @Test func restoreAddsOnlyMissingNotes() throws {
        let existing = try sampleNote(title: "here")
        try store.save(existing)

        let backupDir = FileManager.default.temporaryDirectory.appending(path: "Backup-\(UUID().uuidString)")
        let backup = try NoteStore(directory: backupDir)
        var changed = existing
        changed.title = "older copy"
        try backup.save(changed)                       // same id: must not overwrite
        let new = try sampleNote(title: "new")
        try backup.save(new)
        let folder = Folder(name: "백업 폴더")
        try backup.saveFolders([folder])

        #expect(try store.restore(from: backupDir) == 1)
        #expect(try store.load(existing.id).title == "here")
        #expect(try store.load(new.id).title == "new")
        #expect(try store.listFolders().map(\.name) == ["백업 폴더"])
        #expect(try store.restore(from: backupDir) == 0)
    }

    @Test func trashRestoreAndEmpty() throws {
        let kept = try sampleNote(title: "kept")
        let old = try sampleNote(title: "old")
        try store.save(kept)
        try store.save(old)

        try store.trash(kept.id)
        try store.trash(old.id, at: Date(timeIntervalSinceNow: -40 * 86_400))
        #expect(try store.list().isEmpty)
        #expect(try store.listTrash().map(\.note.title) == ["kept", "old"])
        #expect(try store.loadTrashed(kept.id) == kept)
        #expect((try? store.loadTrashed(UUID())) == nil)

        #expect(try store.emptyTrash(before: Date(timeIntervalSinceNow: -30 * 86_400)) == 1)
        try store.restoreFromTrash(kept.id)
        #expect(try store.list().map(\.title) == ["kept"])
        #expect(try store.load(kept.id) == kept)
        #expect(try store.listTrash().isEmpty)
    }

    @Test func coordinatedStoreWorksTheSame() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "OpenInkTests-\(UUID().uuidString)")
        let coordinated = try NoteStore(directory: dir, coordinated: true)
        let note = try sampleNote()
        try coordinated.save(note, thumbnail: .replace(Data([7])))
        #expect(try coordinated.load(note.id) == note)
        #expect(coordinated.modificationDate(of: note.id) != nil)
        try coordinated.trash(note.id)
        #expect(try coordinated.list().isEmpty)
        try coordinated.restoreFromTrash(note.id)
        let copy = try coordinated.duplicate(note.id, title: "Copy")
        #expect(try coordinated.list().count == 2)
        try coordinated.delete(copy.id)
        #expect(try coordinated.list().map(\.id) == [note.id])
    }

    @Test func restoreTrashCopiesOnlyMissingNotes() throws {
        let note = try sampleNote()
        try store.save(note)
        try store.trash(note.id)
        let other = try NoteStore(directory: FileManager.default.temporaryDirectory.appending(path: "OpenInkTests-\(UUID().uuidString)"))
        #expect(try other.restoreTrash(from: store.directory) == 1)
        #expect(try other.restoreTrash(from: store.directory) == 0)
        #expect(try other.listTrash().map(\.note.id) == [note.id])
    }

    /// iCloud's folder is "Mobile Documents": paths must not be percent-encoded.
    @Test func folderWithSpacesWorks() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "Mobile Documents \(UUID().uuidString)/Notes")
        let spaced = try NoteStore(directory: dir, coordinated: true)
        let note = try sampleNote()
        try spaced.save(note, thumbnail: .replace(Data([1])))
        try spaced.trash(note.id)
        #expect(try spaced.listTrash().count == 1)
        try spaced.restoreFromTrash(note.id)
        let other = try NoteStore(directory: FileManager.default.temporaryDirectory.appending(path: "OpenInkTests-\(UUID().uuidString)"))
        try other.save(note)
        #expect(try spaced.restore(from: other.directory) == 0)   // already there: not copied again
        #expect(FileManager.default.fileExists(atPath: spaced.thumbnailURL(for: note.id).path(percentEncoded: false)))
    }

    /// Code boxes keep their style; text boxes saved before styles existed read as plain.
    @Test func textBoxStyleRoundTripsAndOldBoxesStayPlain() throws {
        let code = BlockContent.textBox(text: "let x = 1", width: 300, fontSize: 18, style: .code)
        #expect(try JSONDecoder().decode(BlockContent.self, from: JSONEncoder().encode(code)) == code)
        let old = Data(#"{"textBox":{"text":"hi","width":200,"fontSize":20}}"#.utf8)
        #expect(try JSONDecoder().decode(BlockContent.self, from: old) == .textBox(text: "hi", width: 200, fontSize: 20, style: nil))
    }
}
