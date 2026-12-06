import Foundation
import Testing
@testable import OpenInkCore

@Suite struct TableDatabaseTests {
    private func sample() -> TableContent {
        TableContent(columnWidths: [120, 80, 80, 120], rows: [
            ["과목", "점수", "완료", "상태"],
            ["수학", "90", "1", "진행"],
            ["영어", "1,200", "", "끝"],
            ["과학", "75", "1", "시작"],
            ["국어", "", "", "진행"],
        ])
    }

    @Test func plainTablesEncodeAsBefore() throws {
        let table = TableContent.empty(rows: 2, columns: 2)
        let json = String(decoding: try JSONEncoder().encode(table), as: UTF8.self)
        #expect(!json.contains("columnTypes") && !json.contains("sort") && !json.contains("filter"))
        #expect(!table.isDatabase)
    }

    @Test func sortsByType() {
        var table = sample()
        table.setType(.number, of: 1)
        table.sort(by: 1, ascending: true)
        #expect(table.shownRows == [0, 3, 1, 2, 4])     // 75, 90, 1200, empty last
        table.sort(by: 1, ascending: false)
        #expect(table.shownRows == [0, 2, 1, 3, 4])
        table.setType(.checkbox, of: 2)
        table.sort(by: 2)
        #expect(Array(table.shownRows.prefix(3)) == [0, 1, 3])
        table.setType(.choice, of: 3)
        #expect(table.choices(of: 3) == ["진행", "끝", "시작"])
        table.setChoices(["시작", "진행", "끝"], of: 3)
        table.sort(by: 3)
        #expect(table.shownRows == [0, 3, 1, 4, 2])
        table.sort(by: nil)
        #expect(table.shownRows == [0, 1, 2, 3, 4])
    }

    @Test func filters() {
        var table = sample()
        table.filter(column: 0, text: "학")
        #expect(table.shownRows == [0, 1, 3])
        table.setType(.checkbox, of: 2)
        table.filter(column: 2, text: nil)
        #expect(table.shownRows == [0, 1, 3])
        table.filter(column: nil, text: nil)
        #expect(table.shownRows.count == 5)
    }

    @Test func columnEditsKeepOptionsAligned() throws {
        var table = sample()
        table.setType(.number, of: 1)
        table.sort(by: 2)
        table.insertColumn(at: 0)
        #expect(table.type(of: 2) == .number && table.sortColumn == 3)
        table.removeColumn(at: 3)
        #expect(table.sortColumn == nil && table.type(of: 2) == .number)
        let decoded = try JSONDecoder().decode(TableContent.self, from: JSONEncoder().encode(table))
        #expect(decoded == table && decoded.isDatabase)
    }
}
