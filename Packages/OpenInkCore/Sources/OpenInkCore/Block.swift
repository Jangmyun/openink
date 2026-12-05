import Foundation

public struct BlockID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue.uuidString }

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
public enum BlockContent: Codable, Hashable, Sendable {
    case ink(InkContent)
    case text(String)
    /// A named region on an infinite canvas; children are the blocks inside.
    case frame(title: String, size: Rect)
    /// A picture stored as a file in the note's folder, shown at `size`.
    case image(file: String, size: Size)
    /// Typed text in a box `width` points wide that grows downward. `style`
    /// is absent in notes written before styles existed (plain text).
    case textBox(text: String, width: Double, fontSize: Double, style: TextBoxStyle? = nil)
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
