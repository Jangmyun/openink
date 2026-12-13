import Foundation

public struct BlockID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue.uuidString }

    /// A second id that always follows from this one (the last byte flipped), for a
    /// block split off this one that must keep the same id on every pass.
    public var companion: BlockID {
        var bytes = rawValue.uuid
        bytes.15 ^= 0xA5
        return BlockID(UUID(uuid: bytes))
    }

    // Encoded as a bare UUID string.
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UUID.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Lets `[BlockID: Block]` encode as a JSON object keyed by UUID
/// instead of a flat key/value array.
extension BlockID: CodingKeyRepresentable {
    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public var codingKey: any CodingKey { Key(stringValue: rawValue.uuidString) }

    public init?<T: CodingKey>(codingKey: T) {
        guard let uuid = UUID(uuidString: codingKey.stringValue) else { return nil }
        self.init(uuid)
    }
}

/// Where a block sits. The same block data can be placed in any note kind,
/// which is what makes page ↔ infinite ↔ document conversion cheap.
public enum Placement: Codable, Hashable, Sendable {
    /// Free position on an infinite canvas.
    case canvas(origin: Point)
    /// Position on a fixed-size page of a page note.
    case page(index: Int, origin: Point)
    /// Laid out in document order (text documents, inline in a parent).
    case flow
}

/// What a block holds. New formats (chart, mind map, board, …) are added
/// as new cases so they share the same tree, placement and sync.
///
/// Encoded as `{"<kind>": {<fields>}}`. A kind this version doesn't know
/// (written by a newer version) is kept as `.unknown` and written back
/// unchanged, so older versions can still open, edit and sync such notes.
public enum BlockContent: Codable, Hashable, Sendable {
    case ink(InkContent)
    case text(String)
    /// A named region on an infinite canvas; children are the blocks inside.
    case frame(title: String, size: Rect)
    /// A picture stored as a file in the note's folder, shown at `size`.
    /// `edits` (crop, opacity, turn, border, corners) are format 7 (decision
    /// 0028) and written only when something is edited.
    case image(file: String, size: Size, edits: ImageEdits = ImageEdits())
    /// Typed text in a box `width` points wide that grows downward. `style`
    /// is absent in notes written before styles existed (plain text).
    case textBox(text: String, width: Double, fontSize: Double, style: TextBoxStyle? = nil)
    /// A grid of typed cells.
    case table(TableContent)
    /// A typed LaTeX formula (format version 4).
    case math(MathContent)
    /// A function graph (format version 5, decision 0022).
    case graph(GraphContent)
    /// A bar, line or pie chart (format version 5).
    case chart(ChartContent)
    /// A mind map or flowchart (format version 5).
    case diagram(DiagramContent)
    /// A sticky note (format version 5).
    case sticky(StickyContent)
    /// A cover tape stroke (format version 5, decision 0023).
    case tape(TapeContent)
    /// A stamp (format version 6, decision 0024).
    case stamp(StampContent)
    /// A paragraph of a text document (0033, proposed).
    case textBlock(TextBlockContent)
    /// A sketch strip of a text document (0033, proposed).
    case sketch(SketchContent)
    /// A block kind from a newer version, kept as it was read.
    case unknown(kind: String, payload: JSONValue)

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private enum Fields: String, CodingKey {
        case _0, title, size, file, text, width, fontSize, style, edits
    }

    public init(from decoder: Decoder) throws {
        let outer = try decoder.container(keyedBy: Key.self)
        guard let key = outer.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Empty block content"))
        }
        switch key.stringValue {
        case "ink":
            self = .ink(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(InkContent.self, forKey: ._0))
        case "text":
            self = .text(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(String.self, forKey: ._0))
        case "frame":
            let c = try outer.nestedContainer(keyedBy: Fields.self, forKey: key)
            self = .frame(title: try c.decode(String.self, forKey: .title), size: try c.decode(Rect.self, forKey: .size))
        case "image":
            let c = try outer.nestedContainer(keyedBy: Fields.self, forKey: key)
            self = .image(file: try c.decode(String.self, forKey: .file), size: try c.decode(Size.self, forKey: .size),
                          edits: try c.decodeIfPresent(ImageEdits.self, forKey: .edits) ?? ImageEdits())
        case "table":
            self = .table(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(TableContent.self, forKey: ._0))
        case "math":
            self = .math(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(MathContent.self, forKey: ._0))
        case "graph":
            self = .graph(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(GraphContent.self, forKey: ._0))
        case "chart":
            self = .chart(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(ChartContent.self, forKey: ._0))
        case "diagram":
            self = .diagram(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(DiagramContent.self, forKey: ._0))
        case "sticky":
            self = .sticky(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(StickyContent.self, forKey: ._0))
        case "tape":
            self = .tape(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(TapeContent.self, forKey: ._0))
        case "stamp":
            self = .stamp(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(StampContent.self, forKey: ._0))
        case "sketch":
            self = .sketch(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(SketchContent.self, forKey: ._0))
        case "textBlock":
            self = .textBlock(try outer.nestedContainer(keyedBy: Fields.self, forKey: key).decode(TextBlockContent.self, forKey: ._0))
        case "textBox":
            let c = try outer.nestedContainer(keyedBy: Fields.self, forKey: key)
            self = .textBox(text: try c.decode(String.self, forKey: .text), width: try c.decode(Double.self, forKey: .width),
                            fontSize: try c.decode(Double.self, forKey: .fontSize),
                            style: try? c.decodeIfPresent(TextBoxStyle.self, forKey: .style))
        default:
            self = .unknown(kind: key.stringValue, payload: try outer.decode(JSONValue.self, forKey: key))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var outer = encoder.container(keyedBy: Key.self)
        switch self {
        case .ink(let content):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("ink"))
            try c.encode(content, forKey: ._0)
        case .text(let text):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("text"))
            try c.encode(text, forKey: ._0)
        case .frame(let title, let size):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("frame"))
            try c.encode(title, forKey: .title)
            try c.encode(size, forKey: .size)
        case .image(let file, let size, let edits):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("image"))
            try c.encode(file, forKey: .file)
            try c.encode(size, forKey: .size)
            if !edits.isDefault { try c.encode(edits, forKey: .edits) }
        case .textBox(let text, let width, let fontSize, let style):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("textBox"))
            try c.encode(text, forKey: .text)
            try c.encode(width, forKey: .width)
            try c.encode(fontSize, forKey: .fontSize)
            try c.encodeIfPresent(style, forKey: .style)
        case .table(let table):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("table"))
            try c.encode(table, forKey: ._0)
        case .math(let math):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("math"))
            try c.encode(math, forKey: ._0)
        case .graph(let graph):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("graph"))
            try c.encode(graph, forKey: ._0)
        case .chart(let chart):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("chart"))
            try c.encode(chart, forKey: ._0)
        case .diagram(let diagram):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("diagram"))
            try c.encode(diagram, forKey: ._0)
        case .sticky(let sticky):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("sticky"))
            try c.encode(sticky, forKey: ._0)
        case .tape(let tape):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("tape"))
            try c.encode(tape, forKey: ._0)
        case .stamp(let stamp):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("stamp"))
            try c.encode(stamp, forKey: ._0)
        case .sketch(let sketch):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("sketch"))
            try c.encode(sketch, forKey: ._0)
        case .textBlock(let text):
            var c = outer.nestedContainer(keyedBy: Fields.self, forKey: Key("textBlock"))
            try c.encode(text, forKey: ._0)
        case .unknown(let kind, let payload):
            try outer.encode(payload, forKey: Key(kind))
        }
    }
}

/// Any JSON value, for keeping data this version doesn't understand.
public enum JSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

public struct Block: Codable, Hashable, Sendable, Identifiable {
    public let id: BlockID
    public var parent: BlockID?
    public var children: [BlockID]
    public var placement: Placement
    public var content: BlockContent

    public init(id: BlockID = BlockID(), parent: BlockID? = nil, children: [BlockID] = [], placement: Placement, content: BlockContent) {
        self.id = id
        self.parent = parent
        self.children = children
        self.placement = placement
        self.content = content
    }
}

/// How a text box's text is set.
public enum TextBoxStyle: String, Codable, Hashable, Sendable {
    case plain
    /// Monospaced on a tinted background, for code.
    case code
}
