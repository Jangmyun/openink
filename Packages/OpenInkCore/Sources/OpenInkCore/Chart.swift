import Foundation

/// A chart block (decision 0022): bar, line or pie, from a small table.
public struct ChartContent: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case bar, line, pie
    }

    public var kind: Kind
    public var title: String
    /// First row: series names (its first cell is unused); then one row per
    /// label: the label, then a value per series.
    public var data: TableContent
    /// Size on the canvas, in points.
    public var width: Double
    public var height: Double

    public init(kind: Kind, title: String = "", data: TableContent, width: Double = 440, height: Double = 300) {
        self.kind = kind
        self.title = title
        self.data = data
        self.width = width
        self.height = height
    }

    /// A new chart: three labels, two series.
    public static let starter = ChartContent(kind: .bar, title: "", data: TableContent(
        columnWidths: [120, 100, 100],
        rows: [["", "A", "B"], ["1월", "3", "5"], ["2월", "6", "4"], ["3월", "8", "7"]]))

    public struct Entry: Hashable, Sendable {
        public let label: String
        public let series: String
        public let value: Double
    }

    /// The values that read as numbers ("1,200", "3.5", "-2"), by label and series.
    public var entries: [Entry] {
        guard data.rows.count > 1, data.columnCount > 1 else { return [] }
        let header = data.rows[0]
        var result: [Entry] = []
        for row in data.rows.dropFirst() {
            let label = row[0].trimmingCharacters(in: .whitespaces)
            for column in 1..<data.columnCount {
                let text = row[column].replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
                guard let value = Double(text), value.isFinite else { continue }
                let name = header[column].trimmingCharacters(in: .whitespaces)
                result.append(Entry(label: label, series: name.isEmpty ? "\(column)" : name, value: value))
            }
        }
        return result
    }

    /// Series names in column order.
    public var series: [String] {
        guard let header = data.rows.first else { return [] }
        return (1..<max(data.columnCount, 1)).map { column in
            let name = header[column].trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? "\(column)" : name
        }
    }

    public var searchText: String {
        ([title] + data.rows.flatMap { $0 }).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
