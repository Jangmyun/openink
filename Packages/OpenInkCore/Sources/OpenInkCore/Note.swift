import Foundation

public enum NoteKind: String, Codable, Hashable, Sendable {
    case page, infinite, document
}

public enum NoteError: Error, Equatable {
    case unknownBlock(BlockID)
    case cannotRemoveRoot
}

/// A note is one block tree. Later this becomes one CRDT document (y-octo),
/// so all mutations go through the methods below.
public struct Note: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var kind: NoteKind
    public var paper: PaperStyle
    public var createdAt: Date
    public var updatedAt: Date
    public let rootID: BlockID
    public private(set) var blocks: [BlockID: Block]

    public init(id: UUID = UUID(), title: String, kind: NoteKind, paper: PaperStyle = .default, createdAt: Date = Date()) {
        let root = Block(placement: .flow, content: .text(""))
        self.init(id: id, title: title, kind: kind, paper: paper, createdAt: createdAt, updatedAt: createdAt, rootID: root.id, blocks: [root.id: root])
    }

    private init(id: UUID, title: String, kind: NoteKind, paper: PaperStyle, createdAt: Date, updatedAt: Date, rootID: BlockID, blocks: [BlockID: Block]) {
        self.id = id
        self.title = title
        self.kind = kind
        self.paper = paper
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.rootID = rootID
        self.blocks = blocks
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, kind, paper, createdAt, updatedAt, rootID, blocks
    }

    /// Fields added after format version 1 shipped are decoded with defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            title: try c.decode(String.self, forKey: .title),
            kind: try c.decode(NoteKind.self, forKey: .kind),
            paper: try c.decodeIfPresent(PaperStyle.self, forKey: .paper) ?? .default,
            createdAt: try c.decode(Date.self, forKey: .createdAt),
            updatedAt: try c.decode(Date.self, forKey: .updatedAt),
            rootID: try c.decode(BlockID.self, forKey: .rootID),
            blocks: try c.decode([BlockID: Block].self, forKey: .blocks)
        )
    }

    /// A copy with a new identity and the same block tree.
    public func duplicated(title: String, at date: Date = Date()) -> Note {
        Note(id: UUID(), title: title, kind: kind, paper: paper, createdAt: date, updatedAt: date, rootID: rootID, blocks: blocks)
    }

    public var root: Block { blocks[rootID]! }

    public subscript(id: BlockID) -> Block? { blocks[id] }

    public func children(of id: BlockID) -> [Block] {
        blocks[id]?.children.compactMap { blocks[$0] } ?? []
    }

    /// Inserts `block` as the last child of `parent` (the root by default).
    public mutating func insert(_ block: Block, under parent: BlockID? = nil) throws {
        let parentID = parent ?? rootID
        guard blocks[parentID] != nil else { throw NoteError.unknownBlock(parentID) }
        var block = block
        block.parent = parentID
        blocks[block.id] = block
        blocks[parentID]!.children.append(block.id)
    }

    public mutating func update(_ id: BlockID, _ change: (inout Block) -> Void) throws {
        guard var block = blocks[id] else { throw NoteError.unknownBlock(id) }
        change(&block)
        blocks[id] = block
    }

    /// Removes a block and its whole subtree.
    public mutating func remove(_ id: BlockID) throws {
        guard id != rootID else { throw NoteError.cannotRemoveRoot }
        guard let block = blocks[id] else { throw NoteError.unknownBlock(id) }
        for child in block.children { try remove(child) }
        if let parent = block.parent {
            blocks[parent]?.children.removeAll { $0 == id }
        }
        blocks[id] = nil
    }
}

/// The small part of a note the library list needs, stored on its own so
/// listing never decodes stroke data.
public struct NoteMetadata: Codable, Hashable, Sendable, Identifiable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public let id: UUID
    public var title: String
    public var kind: NoteKind
    /// `nil` in metadata written before paper styles existed.
    public var paper: PaperStyle?
    public var createdAt: Date
    public var updatedAt: Date
}

extension Note {
    public var metadata: NoteMetadata {
        NoteMetadata(formatVersion: NoteMetadata.currentFormatVersion, id: id, title: title, kind: kind, paper: paper, createdAt: createdAt, updatedAt: updatedAt)
    }
}
