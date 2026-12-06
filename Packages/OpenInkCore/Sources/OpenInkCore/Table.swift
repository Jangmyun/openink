import Foundation

/// A table block: rows of text cells and a width per column (points).
/// Every row has one cell per column.
public struct TableContent: Codable, Hashable, Sendable {
    public var columnWidths: [Double]
    public var rows: [[String]]
    public var fontSize: Double
    /// The first row is a header (drawn bold, on a tint).
    public var hasHeader: Bool

    // Database view (decision 0022): optional, absent in plain tables, so
    // they're written exactly as before.

    /// What each column holds; nil means all text.
    public var columnTypes: [ColumnType]?
    /// The options of each `choice` column.
    public var choices: [[String]]?
    /// Rows shown sorted by this column.
    public var sortColumn: Int?
    public var sortAscending: Bool?
    /// Rows shown only if this column contains `filterText` (a checkbox
    /// column: only checked rows).
    public var filterColumn: Int?
    public var filterText: String?

    public enum ColumnType: String, Codable, CaseIterable, Sendable {
        case text, number, date, checkbox, choice
    }

    /// The value a checked checkbox cell holds.
    public static let checked = "1"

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
        if var types = columnTypes {
            types.insert(.text, at: min(at, types.count))
            columnTypes = types
        }
        if var options = choices {
            options.insert([], at: min(at, options.count))
            choices = options
        }
        if let column = sortColumn, column >= at { sortColumn = column + 1 }
        if let column = filterColumn, column >= at { filterColumn = column + 1 }
    }

    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, columnWidths.indices.contains(index) else { return }
        columnWidths.remove(at: index)
        for i in rows.indices { rows[i].remove(at: index) }
        if columnTypes?.indices.contains(index) == true { columnTypes?.remove(at: index) }
        if choices?.indices.contains(index) == true { choices?.remove(at: index) }
        if sortColumn == index { sortColumn = nil; sortAscending = nil } else if let c = sortColumn, c > index { sortColumn = c - 1 }
        if filterColumn == index { filterColumn = nil; filterText = nil } else if let c = filterColumn, c > index { filterColumn = c - 1 }
    }

    // MARK: Database view

    public func type(of column: Int) -> ColumnType {
        guard let types = columnTypes, types.indices.contains(column) else { return .text }
        return types[column]
    }

    public mutating func setType(_ type: ColumnType, of column: Int) {
        guard column >= 0, column < columnCount else { return }
        var types = columnTypes ?? Array(repeating: .text, count: columnCount)
        while types.count < columnCount { types.append(.text) }
        types[column] = type
        columnTypes = types.allSatisfy { $0 == .text } ? nil : types
        if type == .choice, (choices?.indices.contains(column) != true) || choices?[column].isEmpty == true {
            // Start from what the column already holds.
            let existing = Array(NSOrderedSet(array: dataRows.map { rows[$0][column] }.filter { !$0.isEmpty })) as? [String] ?? []
            setChoices(existing, of: column)
        }
    }

    public func choices(of column: Int) -> [String] {
        guard let all = choices, all.indices.contains(column) else { return [] }
        return all[column]
    }

    public mutating func setChoices(_ options: [String], of column: Int) {
        guard column >= 0, column < columnCount else { return }
        var all = choices ?? Array(repeating: [], count: columnCount)
        while all.count < columnCount { all.append([]) }
        all[column] = options
        choices = all.allSatisfy(\.isEmpty) ? nil : all
    }

    /// Sorts by `column` (nil: the order as entered).
    public mutating func sort(by column: Int?, ascending: Bool = true) {
        sortColumn = column
        sortAscending = column == nil ? nil : ascending
    }

    public mutating func filter(column: Int?, text: String?) {
        let trimmed = text?.trimmingCharacters(in: .whitespaces)
        filterColumn = column
        filterText = column == nil ? nil : trimmed
    }

    /// Indices of the rows below the header.
    public var dataRows: Range<Int> { (hasHeader ? 1 : 0)..<rows.count }

    /// Row indices as shown: the header, then the data rows filtered and sorted.
    public var shownRows: [Int] {
        var data = Array(dataRows)
        if let column = filterColumn, column < columnCount {
            if type(of: column) == .checkbox {
                data = data.filter { rows[$0][column] == Self.checked }
            } else if let text = filterText, !text.isEmpty {
                data = data.filter { rows[$0][column].localizedCaseInsensitiveContains(text) }
            }
        }
        if let column = sortColumn, column < columnCount {
            let ascending = sortAscending ?? true
            let kind = type(of: column)
            data.sort { a, b in
                let x = rows[a][column], y = rows[b][column]
                // Empty cells last either way.
                if x.isEmpty != y.isEmpty { return !x.isEmpty }
                let ordered: ComparisonResult
                switch kind {
                case .number:
                    let p = Double(x.replacingOccurrences(of: ",", with: "")) ?? .infinity
                    let q = Double(y.replacingOccurrences(of: ",", with: "")) ?? .infinity
                    ordered = p == q ? .orderedSame : (p < q ? .orderedAscending : .orderedDescending)
                case .checkbox:
                    ordered = x == y ? .orderedSame : (x == Self.checked ? .orderedAscending : .orderedDescending)
                case .choice:
                    let options = choices(of: column)
                    let i = options.firstIndex(of: x) ?? Int.max, j = options.firstIndex(of: y) ?? Int.max
                    ordered = i == j ? x.localizedStandardCompare(y) : (i < j ? .orderedAscending : .orderedDescending)
                case .text, .date:
                    ordered = x.localizedStandardCompare(y)
                }
                if ordered == .orderedSame { return a < b }
                return (ordered == .orderedAscending) == ascending
            }
        }
        return (hasHeader && !rows.isEmpty ? [0] : []) + data
    }

    /// Whether this table uses any database option.
    public var isDatabase: Bool { columnTypes != nil || sortColumn != nil || filterColumn != nil }
}
