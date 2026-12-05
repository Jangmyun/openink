import Foundation

/// A table block: rows of text cells and a width per column (points).
/// Every row has one cell per column.
public struct TableContent: Codable, Hashable, Sendable {
    public var columnWidths: [Double]
    public var rows: [[String]]
    public var fontSize: Double
    /// The first row is a header (drawn bold, on a tint).
    public var hasHeader: Bool

    public init(columnWidths: [Double], rows: [[String]], fontSize: Double = 18, hasHeader: Bool = true) {
        self.columnWidths = columnWidths
        self.rows = rows
        self.fontSize = fontSize
        self.hasHeader = hasHeader
        normalize()
    }

    /// An empty table.
    public static func empty(rows: Int, columns: Int, columnWidth: Double = 160) -> TableContent {
        TableContent(columnWidths: Array(repeating: columnWidth, count: max(columns, 1)),
                     rows: Array(repeating: Array(repeating: "", count: max(columns, 1)), count: max(rows, 1)))
    }

    public var columnCount: Int { columnWidths.count }
    public var width: Double { columnWidths.reduce(0, +) }

    /// Pads or trims every row to the column count; at least one row and column.
    public mutating func normalize() {
        if columnWidths.isEmpty { columnWidths = [160] }
        if rows.isEmpty { rows = [[]] }
        rows = rows.map { row in
            row.count >= columnCount ? Array(row.prefix(columnCount)) : row + Array(repeating: "", count: columnCount - row.count)
        }
    }

    public mutating func insertRow(at index: Int) {
        rows.insert(Array(repeating: "", count: columnCount), at: min(max(index, 0), rows.count))
    }

    public mutating func removeRow(at index: Int) {
        guard rows.count > 1, rows.indices.contains(index) else { return }
        rows.remove(at: index)
    }

    public mutating func insertColumn(at index: Int, width: Double = 160) {
        let at = min(max(index, 0), columnCount)
        columnWidths.insert(width, at: at)
        for i in rows.indices { rows[i].insert("", at: at) }
    }

    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, columnWidths.indices.contains(index) else { return }
        columnWidths.remove(at: index)
        for i in rows.indices { rows[i].remove(at: index) }
    }
}
