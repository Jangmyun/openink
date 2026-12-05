import Foundation
import Testing
@testable import OpenInkCore

@Suite struct TableTests {
    @Test func emptyTableHasTheRequestedShape() {
        let table = TableContent.empty(rows: 3, columns: 2)
        #expect(table.rows.count == 3 && table.columnCount == 2 && table.rows.allSatisfy { $0.count == 2 })
        #expect(table.width == 320)
    }

    @Test func rowsAndColumnsCanBeAddedAndRemovedButNotBelowOne() {
        var table = TableContent.empty(rows: 1, columns: 1)
        table.rows[0][0] = "a"
        table.insertColumn(at: 1)
        table.insertRow(at: 0)
        #expect(table.rows == [["", ""], ["a", ""]])
        table.removeColumn(at: 0)
        #expect(table.rows == [[""], [""]])
        table.removeColumn(at: 0)
        table.removeRow(at: 0)
        table.removeRow(at: 0)
        #expect(table.rows.count == 1 && table.columnCount == 1)
    }

    @Test func raggedRowsAreEvenedOut() {
        let table = TableContent(columnWidths: [100, 100], rows: [["a"], ["b", "c", "d"]])
        #expect(table.rows == [["a", ""], ["b", "c"]])
    }

    @Test func tableBlocksRoundTripInNotes() throws {
        var note = Note(title: "Tables", kind: .infinite)
        var table = TableContent.empty(rows: 2, columns: 3)
        table.rows[0] = ["이름", "학번", "점수"]
        try note.insert(Block(placement: .canvas(origin: Point(x: 10, y: 20)), content: .table(table)))
        #expect(try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note)) == note)
    }

    /// 0.1.0 reads format 2 and refuses newer ones with a message; only notes with tables need 3.
    @Test func onlyNotesWithTablesNeedFormat3() throws {
        var note = Note(title: "Plain", kind: .infinite)
        #expect(note.metadata.formatVersion == 2)
        try note.insert(Block(placement: .canvas(origin: .zero), content: .table(.empty(rows: 1, columns: 1))))
        #expect(note.metadata.formatVersion == 3)
    }
}
