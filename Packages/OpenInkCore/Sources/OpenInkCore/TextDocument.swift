import Foundation

// Text documents (decision 0033, proposed): a `document` note's root holds an
// ordered flow of blocks; typed text is one `textBlock` per paragraph.

/// How a paragraph of a text document is set.
public enum TextStyle: String, Codable, Hashable, Sendable, CaseIterable {
    case paragraph
    case heading1, heading2, heading3
    case bullet, numbered, checklist
    case quote
    case code

    public var isListItem: Bool { self == .bullet || self == .numbered || self == .checklist }
}

/// An inline mark on a run of text.
public enum TextMark: String, Codable, Hashable, Sendable, CaseIterable, Comparable {
    case bold, italic, underline, strike, code, highlight

    public static func < (a: TextMark, b: TextMark) -> Bool { a.rawValue < b.rawValue }
}

/// A run of text with the same marks.
public struct TextRun: Codable, Hashable, Sendable {
    public var text: String
    public var marks: Set<TextMark>
    public var link: String?

    public init(_ text: String, marks: Set<TextMark> = [], link: String? = nil) {
        self.text = text
        self.marks = marks
        self.link = link
    }

    private enum CodingKeys: String, CodingKey { case text, marks, link }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        // Marks a newer version adds are dropped rather than failing the note.
        let names = try c.decodeIfPresent([String].self, forKey: .marks) ?? []
        marks = Set(names.compactMap(TextMark.init(rawValue:)))
        link = try c.decodeIfPresent(String.self, forKey: .link)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        if !marks.isEmpty { try c.encode(marks.sorted().map(\.rawValue), forKey: .marks) }
        try c.encodeIfPresent(link, forKey: .link)
    }
}

/// One paragraph of a text document: its style and its text as runs.
public struct TextBlockContent: Codable, Hashable, Sendable {
    public static let maxIndent = 5

    public var style: TextStyle
    /// Nesting of list items, 0–5 (lists are flat; nesting is the indent).
    public var indent: Int
    /// Whether a checklist item is ticked.
    public var checked: Bool
    public var runs: [TextRun]

    public init(_ style: TextStyle = .paragraph, runs: [TextRun] = [], indent: Int = 0, checked: Bool = false) {
        self.style = style
        self.indent = min(max(indent, 0), Self.maxIndent)
        self.checked = checked
        self.runs = Self.normalized(runs)
    }

    public init(_ style: TextStyle = .paragraph, text: String, indent: Int = 0, checked: Bool = false) {
        self.init(style, runs: [TextRun(text)], indent: indent, checked: checked)
    }

    public var text: String { runs.map(\.text).joined() }

    /// Adjacent runs with the same marks joined, empty runs dropped.
    public static func normalized(_ runs: [TextRun]) -> [TextRun] {
        var result: [TextRun] = []
        for run in runs where !run.text.isEmpty {
            if let last = result.last, last.marks == run.marks, last.link == run.link {
                result[result.count - 1].text += run.text
            } else {
                result.append(run)
            }
        }
        return result
    }

    private enum CodingKeys: String, CodingKey { case style, indent, checked, runs }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let style = (try? c.decodeIfPresent(TextStyle.self, forKey: .style)) ?? .paragraph
        self.init(style,
                  runs: try c.decodeIfPresent([TextRun].self, forKey: .runs) ?? [],
                  indent: try c.decodeIfPresent(Int.self, forKey: .indent) ?? 0,
                  checked: try c.decodeIfPresent(Bool.self, forKey: .checked) ?? false)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(style, forKey: .style)
        if indent != 0 { try c.encode(indent, forKey: .indent) }
        if checked { try c.encode(checked, forKey: .checked) }
        try c.encode(runs, forKey: .runs)
    }

    /// A typed shortcut at the start of a paragraph ("# ", "- ", "1. ", "[] ", "> ", "```")
    /// turned into its style, with the shortcut removed. `nil` when the text starts with none.
    public static func shortcut(in text: String) -> (style: TextStyle, checked: Bool, rest: String)? {
        let table: [(String, TextStyle, Bool)] = [
            ("### ", .heading3, false), ("## ", .heading2, false), ("# ", .heading1, false),
            ("- ", .bullet, false), ("* ", .bullet, false), ("1. ", .numbered, false),
            ("[] ", .checklist, false), ("[ ] ", .checklist, false), ("[x] ", .checklist, true),
            ("> ", .quote, false), ("```", .code, false),
        ]
        for (prefix, style, checked) in table where text.hasPrefix(prefix) {
            return (style, checked, String(text.dropFirst(prefix.count)))
        }
        return nil
    }
}

/// One item of a document as an editor sees it: an existing block id (or a new one) and its content.
public struct DocumentItem: Hashable, Sendable {
    public var id: BlockID
    public var content: BlockContent

    public init(id: BlockID = BlockID(), content: BlockContent) {
        self.id = id
        self.content = content
    }
}

extension Note {
    /// A new, empty text document with one empty paragraph.
    public static func textDocument(title: String, folderID: UUID? = nil, createdAt: Date = Date()) -> Note {
        var note = Note(title: title, kind: .document, folderID: folderID, createdAt: createdAt)
        try? note.insert(Block(placement: .flow, content: .textBlock(TextBlockContent())))
        return note
    }

    /// The document's blocks in reading order (the root's children).
    public var documentItems: [DocumentItem] {
        children(of: rootID).map { DocumentItem(id: $0.id, content: $0.content) }
    }

    /// Replaces the document's text blocks with `items`, in that order. Blocks whose id is
    /// in `items` keep their id (so sync merges them as the same paragraph); text blocks
    /// missing from `items` are removed; other blocks the editor doesn't show stay, after
    /// the items. Returns whether anything changed.
    @discardableResult
    public mutating func setDocument(_ items: [DocumentItem]) -> Bool {
        let before = blocks
        let wanted = Set(items.map(\.id))
        for child in root.children {
            guard let block = blocks[child], !wanted.contains(child) else { continue }
            switch block.content {
            case .textBlock, .sketch, .table: try? remove(child)
            default: break
            }
        }
        let kept = root.children.filter { !wanted.contains($0) }
        for item in items {
            if blocks[item.id] != nil {
                blocks[item.id]?.content = item.content
            } else {
                blocks[item.id] = Block(id: item.id, parent: rootID, placement: .flow, content: item.content)
            }
        }
        blocks[rootID]?.children = items.map(\.id) + kept
        return blocks != before
    }

    /// The document's sketch strips, in order.
    public var documentSketches: [SketchContent] {
        documentItems.compactMap { if case .sketch(let sketch) = $0.content { sketch } else { nil } }
    }

    /// The document as plain text, one line per paragraph (for search).
    public var documentPlainText: String { documentPlainText(sketch: nil) }

    /// The document as plain text; each sketch strip becomes the `sketch` line when given.
    public func documentPlainText(sketch placeholder: String?) -> String {
        documentItems.compactMap { item -> String? in
            if case .sketch = item.content { return placeholder }
            if case .table(let table) = item.content { return table.tabSeparated }
            guard case .textBlock(let text) = item.content else { return nil }
            if text.style == .checklist { return (text.checked ? "☑ " : "☐ ") + text.text }
            if text.style == .bullet { return "• " + text.text }
            return text.text
        }.joined(separator: "\n")
    }

    /// The document as Markdown, sketch strips left out.
    public var documentMarkdown: String { documentMarkdown(sketch: { _ in nil }) }

    /// The document as Markdown; `sketch` gives each strip's line (e.g. an image), nil leaves it out.
    public func documentMarkdown(sketch: (SketchContent) -> String?) -> String {
        var lines: [String] = []
        var number = 0
        var inCode = false
        for item in documentItems {
            if case .table(let table) = item.content {
                if inCode { lines.append("```"); inCode = false }
                number = 0
                lines.append(table.markdown)
                continue
            }
            if case .sketch(let strip) = item.content {
                if inCode { lines.append("```"); inCode = false }
                number = 0
                if let line = sketch(strip) { lines.append(line) }
                continue
            }
            guard case .textBlock(let block) = item.content else { continue }
            if block.style == .code {
                if !inCode { lines.append("```"); inCode = true }
                lines.append(block.text)
                continue
            }
            if inCode { lines.append("```"); inCode = false }
            number = block.style == .numbered ? number + 1 : 0
            let pad = String(repeating: "  ", count: block.indent)
            let body = block.runs.map(Self.markdown).joined()
            switch block.style {
            case .paragraph: lines.append(body)
            case .heading1: lines.append("# " + body)
            case .heading2: lines.append("## " + body)
            case .heading3: lines.append("### " + body)
            case .bullet: lines.append(pad + "- " + body)
            case .numbered: lines.append(pad + "\(number). " + body)
            case .checklist: lines.append(pad + (block.checked ? "- [x] " : "- [ ] ") + body)
            case .quote: lines.append("> " + body)
            case .code: break
            }
        }
        if inCode { lines.append("```") }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func markdown(_ run: TextRun) -> String {
        var text = run.marks.contains(.code) ? "`" + run.text + "`" : run.text
        if run.marks.contains(.bold) { text = "**" + text + "**" }
        if run.marks.contains(.italic) { text = "*" + text + "*" }
        if run.marks.contains(.strike) { text = "~~" + text + "~~" }
        if let link = run.link { text = "[" + text + "](" + link + ")" }
        return text
    }
}

extension TableContent {
    /// The rows as tab-separated lines (plain text export, search).
    public var tabSeparated: String {
        rows.indices.map { rows[$0].map { $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }
            .joined(separator: "\t") }.joined(separator: "\n")
    }

    /// The table as a Markdown pipe table; without a header row, an empty one is added
    /// (Markdown tables need one).
    public var markdown: String {
        func line(_ cells: [String]) -> String {
            "| " + (0..<columnCount).map { c in
                (c < cells.count ? cells[c] : "").replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
            }.joined(separator: " | ") + " |"
        }
        var shown = Array(rows.indices)   // every row: exports and search never hide filtered rows
        var lines: [String] = []
        if hasHeader, let first = shown.first, first == 0 {
            lines.append(line(rows[0]))
            shown.removeFirst()
        } else {
            lines.append(line(Array(repeating: "", count: columnCount)))
        }
        lines.append("|" + String(repeating: " --- |", count: columnCount))
        lines += shown.map { line(rows[$0]) }
        return lines.joined(separator: "\n")
    }
}
