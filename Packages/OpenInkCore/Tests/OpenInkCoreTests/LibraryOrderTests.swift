import Foundation
import Testing
@testable import OpenInkCore

@Suite struct LibraryOrderTests {
    private func note(_ title: String, in folder: UUID? = nil, created: Double = 0, updated: Double = 0, rank: Double? = nil) -> NoteMetadata {
        NoteMetadata(formatVersion: 2, id: UUID(), title: title, kind: .infinite, paper: nil, folderID: folder, isFavorite: false,
                     rank: rank, createdAt: Date(timeIntervalSince1970: created), updatedAt: Date(timeIntervalSince1970: updated))
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    /// Applies planned ranks and sorts again, as the library does after a write.
    private func apply(_ ranks: [LibraryEntry.ID: Double], to items: [LibraryEntry]) -> [LibraryEntry] {
        let updated = items.map { item -> LibraryEntry in
            guard let rank = ranks[item.id] else { return item }
            switch item {
            case .folder(var folder): folder.rank = rank; return .folder(folder)
            case .note(var note): note.rank = rank; return .note(note)
            }
        }
        return LibraryOrder.sorted(updated, by: .manual, foldersFirst: true)
    }

    // MARK: Locations

    @Test func topLevelShowsTopFoldersAndLooseNotes() {
        let top = Folder(name: "수업"), inner = Folder(name: "수학", parentID: top.id)
        let orphanFolder = Folder(name: "고아", parentID: UUID())
        let loose = note("loose"), inside = note("inside", in: inner.id), orphan = note("orphan", in: UUID())
        let notes = [loose, inside, orphan], folders = [top, inner, orphanFolder]
        let home = Set(LibraryLocation.items(in: nil, notes: notes, folders: folders).map(\.id))
        #expect(home == [.folder(top.id), .folder(orphanFolder.id), .note(loose.id), .note(orphan.id)])
        let inTop = Set(LibraryLocation.items(in: top.id, notes: notes, folders: folders).map(\.id))
        #expect(inTop == [.folder(inner.id)])
        #expect(Set(LibraryLocation.items(in: inner.id, notes: notes, folders: folders).map(\.id)) == [.note(inside.id)])
        #expect(LibraryLocation.location(of: .note(orphan), folders: folders) == nil)
        #expect(LibraryLocation.location(of: .folder(inner), folders: folders) == top.id)
    }

    @Test func folderThatIsItsOwnParentShowsAtTheTop() {
        let id = UUID()
        let weird = Folder(id: id, name: "self", parentID: id)
        #expect(LibraryLocation.items(in: nil, notes: [], folders: [weird]).map(\.id) == [.folder(id)])
    }

    // MARK: Sorting

    @Test func nameSortMixesFoldersAndNotesLikeFinder() {
        let a = Folder(name: "Folder 10"), b = Folder(name: "folder 2")
        let n1 = note("Apple"), n2 = note("zebra")
        let items: [LibraryEntry] = [.note(n2), .folder(a), .note(n1), .folder(b)]
        let mixed = LibraryOrder.sorted(items, by: .title, foldersFirst: false).map(\.name)
        #expect(mixed == ["Apple", "folder 2", "Folder 10", "zebra"])
        let grouped = LibraryOrder.sorted(items, by: .title, foldersFirst: true).map(\.name)
        #expect(grouped == ["folder 2", "Folder 10", "Apple", "zebra"])
    }

    @Test func createdSortUsesEachItemsOwnDate() {
        let old = Folder(name: "old", createdAt: Date(timeIntervalSince1970: 10))
        let new = Folder(name: "new", createdAt: Date(timeIntervalSince1970: 30))
        let middle = note("middle", created: 20)
        let items: [LibraryEntry] = [.folder(old), .note(middle), .folder(new)]
        #expect(LibraryOrder.sorted(items, by: .created, foldersFirst: false).map(\.name) == ["new", "middle", "old"])
        #expect(LibraryOrder.sorted(items, by: .created, foldersFirst: true).map(\.name) == ["new", "old", "middle"])
    }

    @Test func folderEditDateIsTheNewestNoteInsideIt() {
        let top = Folder(name: "top", createdAt: Date(timeIntervalSince1970: 1))
        let inner = Folder(name: "inner", parentID: top.id, createdAt: Date(timeIntervalSince1970: 2))
        let empty = Folder(name: "empty", createdAt: Date(timeIntervalSince1970: 50))
        let deep = note("deep", in: inner.id, updated: 100)
        let shallow = note("shallow", in: top.id, updated: 40)
        let loose = note("loose", updated: 60)
        let folders = [top, inner, empty], notes = [deep, shallow, loose]
        let dates = LibraryOrder.folderDates(notes: notes, folders: folders)
        #expect(dates[top.id] == Date(timeIntervalSince1970: 100))
        #expect(dates[inner.id] == Date(timeIntervalSince1970: 100))
        #expect(dates[empty.id] == Date(timeIntervalSince1970: 50))
        let home = LibraryLocation.items(in: nil, notes: notes, folders: folders)
        #expect(LibraryOrder.sorted(home, by: .updated, foldersFirst: false, folderDates: dates).map(\.name) == ["top", "loose", "empty"])
        #expect(LibraryOrder.sorted(home, by: .updated, foldersFirst: true, folderDates: dates).map(\.name) == ["top", "empty", "loose"])
    }

    @Test func folderDatesSurviveACycle() {
        var a = Folder(name: "a"), b = Folder(name: "b", parentID: a.id)
        a.parentID = b.id
        let dates = LibraryOrder.folderDates(notes: [note("n", in: a.id, updated: 9)], folders: [a, b])
        #expect(dates[a.id] == Date(timeIntervalSince1970: 9) && dates[b.id] == Date(timeIntervalSince1970: 9))
    }

    @Test func manualOrderPutsRankedFirstThenNewestUnranked() {
        let ranked2 = note("r2", created: 1, rank: 2), ranked1 = Folder(name: "r1", createdAt: Date(timeIntervalSince1970: 0), rank: 1)
        let oldLoose = note("old", created: 5), newLoose = Folder(name: "new", createdAt: Date(timeIntervalSince1970: 9))
        let items: [LibraryEntry] = [.note(oldLoose), .note(ranked2), .folder(newLoose), .folder(ranked1)]
        // Folders-first is ignored in manual order.
        for foldersFirst in [true, false] {
            #expect(LibraryOrder.sorted(items, by: .manual, foldersFirst: foldersFirst).map(\.name) == ["r1", "r2", "new", "old"])
        }
    }

    // MARK: Ranks

    @Test func reorderingInAnUnrankedLocationRanksOnlyWhatItMust() {
        let items = (0..<5).map { LibraryEntry.note(note("n\($0)", created: Double(10 - $0))) }
        let order = LibraryOrder.sorted(items, by: .manual, foldersFirst: true)
        #expect(order.map(\.name) == ["n0", "n1", "n2", "n3", "n4"])
        // n3 before n1: n0, n3 need ranks; n1, n2, n4 stay unranked.
        let ranks = LibraryRank.reorder(order, moving: [order[3].id], to: 1)
        #expect(Set(ranks.keys) == [order[0].id, order[3].id])
        #expect(apply(ranks, to: order).map(\.name) == ["n0", "n3", "n1", "n2", "n4"])
    }

    @Test func reorderingBetweenRankedItemsWritesOnlyTheMovedOne() {
        let items: [LibraryEntry] = [.note(note("a", rank: 1)), .folder(Folder(name: "b", rank: 2)), .note(note("c", rank: 3)), .note(note("d", rank: 4))]
        let order = LibraryOrder.sorted(items, by: .manual, foldersFirst: true)
        let ranks = LibraryRank.reorder(order, moving: [order[3].id], to: 1)
        #expect(ranks == [order[3].id: 1.5])
        #expect(apply(ranks, to: order).map(\.name) == ["a", "d", "b", "c"])
        // To the end and to the front.
        #expect(apply(LibraryRank.reorder(order, moving: [order[0].id], to: 4), to: order).map(\.name) == ["b", "c", "d", "a"])
        let front = LibraryRank.reorder(order, moving: [order[2].id], to: 0)
        #expect(front.count == 1)
        #expect(apply(front, to: order).map(\.name) == ["c", "a", "b", "d"])
    }

    @Test func severalItemsMoveTogetherInTheGivenOrder() {
        let items = ["a", "b", "c", "d", "e"].enumerated().map { LibraryEntry.note(note($1, rank: Double($0 + 1))) }
        let ranks = LibraryRank.reorder(items, moving: [items[4].id, items[0].id], to: 2)
        #expect(apply(ranks, to: items).map(\.name) == ["b", "e", "a", "c", "d"])
        #expect(ranks.count == 2)
    }

    @Test func droppingNextToItselfChangesNothing() {
        let items = ["a", "b", "c"].enumerated().map { LibraryEntry.note(note($1, rank: Double($0 + 1))) }
        #expect(LibraryRank.reorder(items, moving: [items[1].id], to: 1).isEmpty || apply(LibraryRank.reorder(items, moving: [items[1].id], to: 1), to: items).map(\.name) == ["a", "b", "c"])
        #expect(apply(LibraryRank.reorder(items, moving: [items[1].id], to: 2), to: items).map(\.name) == ["a", "b", "c"])
        #expect(LibraryRank.reorder(items, moving: [.note(UUID())], to: 0).isEmpty)
    }

    @Test func tinyGapsAreRenumbered() {
        var items: [LibraryEntry] = [.note(note("a", rank: 1)), .note(note("b", rank: 1 + 1e-7)), .note(note("c", rank: 5)), .note(note("u", created: 0))]
        items = LibraryOrder.sorted(items, by: .manual, foldersFirst: true)
        let ranks = LibraryRank.reorder(items, moving: [items[2].id], to: 1)
        #expect(apply(ranks, to: items).map(\.name) == ["a", "c", "b", "u"])
        #expect(ranks[items[3].id] == nil, "unranked tail stays unranked")
        #expect(Set(ranks.values) == [2, 3])
    }

    @Test func repeatedInsertsAtOneSpotStayOrdered() {
        var items = ["a", "b"].enumerated().map { LibraryEntry.note(note($1, rank: Double($0 + 1))) }
        for index in 0..<80 {
            items.append(.note(note("x\(index)", created: Double(index))))
            items = LibraryOrder.sorted(items, by: .manual, foldersFirst: true)
            let moved = items.first { $0.name == "x\(index)" }!
            // Always right after "a".
            items = apply(LibraryRank.reorder(items, moving: [moved.id], to: 1), to: items)
            #expect(items[0].name == "a" && items[1].name == "x\(index)")
        }
        #expect(items.last?.name == "b")
    }

    @Test func arrivalsGoOnTop() {
        let ranked: [LibraryEntry] = [.note(note("a", rank: 2.5)), .note(note("b", rank: 7))]
        let tops = LibraryRank.top(of: ranked, count: 2, always: false)!
        #expect(tops.count == 2 && tops[0] < tops[1] && tops[1] < 2.5)
        #expect(LibraryRank.top(of: [.note(note("u"))], count: 1, always: false) == nil)
        let forced = LibraryRank.top(of: [.note(note("u"))], count: 1, always: true)!
        let after = LibraryOrder.sorted([.note(note("u", created: 99)), .note(note("moved", created: 0, rank: forced[0]))],
                                        by: .manual, foldersFirst: true)
        #expect(after.first?.name == "moved")
    }

    // MARK: Drop zones

    @Test func dropZones() {
        #expect(LibraryDropZone.zone(x: 10, width: 200, isFolder: true, arranging: false) == .into)
        #expect(LibraryDropZone.zone(x: 10, width: 200, isFolder: false, arranging: false) == nil)
        #expect(LibraryDropZone.zone(x: 10, width: 200, isFolder: true, arranging: true) == .before)
        #expect(LibraryDropZone.zone(x: 100, width: 200, isFolder: true, arranging: true) == .into)
        #expect(LibraryDropZone.zone(x: 190, width: 200, isFolder: true, arranging: true) == .after)
        #expect(LibraryDropZone.zone(x: 90, width: 200, isFolder: false, arranging: true) == .before)
        #expect(LibraryDropZone.zone(x: 110, width: 200, isFolder: false, arranging: true) == .after)
    }

    // MARK: Storage

    @Test func filesWithoutRanksRoundTripByteForByte() throws {
        let folders = [Folder(name: "A", createdAt: Date(timeIntervalSinceReferenceDate: 786_000_123.456)), Folder(name: "B")]
        let folderBytes = try encode(folders)
        #expect(!String(decoding: folderBytes, as: UTF8.self).contains("rank"))
        #expect(try encode(JSONDecoder().decode([Folder].self, from: folderBytes)) == folderBytes)

        let meta = note("n", created: 5, updated: 6)
        let metaBytes = try encode(meta)
        #expect(!String(decoding: metaBytes, as: UTF8.self).contains("rank"))
        #expect(try encode(JSONDecoder().decode(NoteMetadata.self, from: metaBytes)) == metaBytes)

        let full = Note(title: "t", kind: .infinite)
        let noteBytes = try encode(full)
        #expect(!String(decoding: noteBytes, as: UTF8.self).contains("rank"))
        #expect(try encode(JSONDecoder().decode(Note.self, from: noteBytes)) == noteBytes)
    }

    @Test func ranksRoundTripAndReachTheMetadata() throws {
        var full = Note(title: "t", kind: .infinite)
        full.rank = -2.75
        let loaded = try JSONDecoder().decode(Note.self, from: encode(full))
        #expect(loaded.rank == -2.75 && loaded.metadata.rank == -2.75)
        let meta = try JSONDecoder().decode(NoteMetadata.self, from: encode(full.metadata))
        #expect(meta.rank == -2.75)
        let folder = try JSONDecoder().decode([Folder].self, from: encode([Folder(name: "A", rank: 1.5)]))
        #expect(folder[0].rank == 1.5)
        #expect(full.duplicated(title: "copy").rank == nil)
    }

    @Test func unreadableRankIsDroppedNotFatal() throws {
        let id = UUID()
        let json = #"[{"createdAt":0,"id":"\#(id.uuidString)","name":"A","rank":"first"}]"#
        let folders = try JSONDecoder().decode([Folder].self, from: Data(json.utf8))
        #expect(folders.first?.rank == nil && folders.first?.name == "A")
    }

    @Test func editorSaveKeepsLibraryChanges() throws {
        let base = Note(title: "t", kind: .infinite)
        var disk = base
        disk.folderID = UUID()
        disk.isFavorite = true
        disk.rank = 4
        disk.tags = ["a"]
        disk.title = "renamed in library"
        var editor = base
        try editor.insert(Block(placement: .flow, content: .text("typed")))
        let saved = NoteMerge.keepingLibraryChanges(editor, base: base.metadata, disk: disk.metadata)
        #expect(saved.folderID == disk.folderID && saved.isFavorite && saved.rank == 4 && saved.tags == ["a"])
        #expect(saved.title == "renamed in library" && saved.blocks == editor.blocks)
        // The editor's own rename wins; unchanged disk changes nothing.
        editor.title = "renamed in editor"
        #expect(NoteMerge.keepingLibraryChanges(editor, base: base.metadata, disk: disk.metadata).title == "renamed in editor")
        #expect(NoteMerge.keepingLibraryChanges(editor, base: base.metadata, disk: base.metadata) == editor)
    }

    @Test func mergeKeepsTheSideThatMovedTheNote() {
        var base = Note(title: "t", kind: .infinite)
        base.rank = 1
        var local = base, remote = base
        local.rank = 3
        remote.title = "renamed"
        remote.updatedAt = base.updatedAt.addingTimeInterval(5)
        let merged = NoteMerge.merge(base: base, local: local, remote: remote).note
        #expect(merged.rank == 3 && merged.title == "renamed")
    }
}
