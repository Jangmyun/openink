import Foundation

public enum NoteKind: String, Codable, Hashable, Sendable {
    case page, infinite, document
}

public enum NoteError: Error, Equatable {
    case unknownBlock(BlockID)
    case cannotRemoveRoot
    /// The note was saved by a newer version of the app, in a format this one can't read.
    case newerFormat(Int)
}

/// A note is one block tree. Later this becomes one CRDT document (y-octo),
/// so all mutations go through the methods below.
public struct Note: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var kind: NoteKind
    public var paper: PaperStyle
    /// Library folder, `nil` for the top level.
    public var folderID: UUID?
    public var isFavorite: Bool
    /// Place in its folder's manual order (decision 0030); nil until the
    /// user arranges the folder. Library metadata, not note content.
    public var rank: Double?
    /// Handwriting read from the note's ink, for search. `nil` until recognized.
    public var recognizedText: String?
    /// For a page note, the handwriting on each page (empty for a page
    /// without ink), for finding a page. `nil` until recognized.
    public var recognizedPages: [String]?
    /// Page size of a page note; `nil` means A4.
    public var pageSize: Size?
    /// File name of a PDF stored in the note's folder whose pages are the
    /// note's page backgrounds.
    public var pdfFile: String?
    /// The PDF's own text, for search.
    public var pdfText: String?
    /// For each page of a PDF note, the PDF page (0-based) behind it, or
    /// `nil` for a blank page added in the app. `nil` means page n shows PDF page n.
    public var pdfPages: [Int?]?
    /// Bookmarked pages of a page note (0-based, ascending).
    public var bookmarks: [Int]
    /// Library tags, without the leading "#".
    public var tags: [String]
    /// Audio recordings in the note's folder (decision 0031). Written only
    /// when there are some, so notes without recordings stay as they were.
    public var recordings: [Recording] {
        get { storedRecordings ?? [] }
        set { storedRecordings = newValue.isEmpty ? nil : newValue }
    }
    private var storedRecordings: [Recording]?
    /// Dictated text of every recording, for search. `nil` without any.
    public var transcriptText: String?
    public var createdAt: Date
    public var updatedAt: Date
    public let rootID: BlockID
    public internal(set) var blocks: [BlockID: Block]

    public init(id: UUID = UUID(), title: String, kind: NoteKind, paper: PaperStyle = .default, folderID: UUID? = nil, createdAt: Date = Date()) {
        let root = Block(placement: .flow, content: .text(""))
        self.init(id: id, title: title, kind: kind, paper: paper, folderID: folderID, isFavorite: false,
                  createdAt: createdAt, updatedAt: createdAt, rootID: root.id, blocks: [root.id: root])
    }

    private init(id: UUID, title: String, kind: NoteKind, paper: PaperStyle, folderID: UUID?, isFavorite: Bool,
                 createdAt: Date, updatedAt: Date, rootID: BlockID, blocks: [BlockID: Block]) {
        self.id = id
        self.title = title
        self.kind = kind
        self.paper = paper
        self.folderID = folderID
        self.isFavorite = isFavorite
        self.rank = nil
        self.recognizedText = nil
        self.recognizedPages = nil
        self.pageSize = nil
        self.pdfFile = nil
        self.pdfText = nil
        self.pdfPages = nil
        self.bookmarks = []
        self.tags = []
        self.storedRecordings = nil
        self.transcriptText = nil
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.rootID = rootID
        self.blocks = blocks
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, kind, paper, folderID, isFavorite, rank, recognizedText, recognizedPages, pageSize, pdfFile, pdfText, pdfPages, bookmarks, tags, createdAt, updatedAt, rootID, blocks
        case storedRecordings = "recordings", transcriptText
    }

    /// Fields added after format version 1 shipped are decoded with defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            title: try c.decode(String.self, forKey: .title),
            kind: try c.decode(NoteKind.self, forKey: .kind),
            paper: try c.decodeIfPresent(PaperStyle.self, forKey: .paper) ?? .default,
            folderID: try c.decodeIfPresent(UUID.self, forKey: .folderID),
            isFavorite: try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false,
            createdAt: try c.decode(Date.self, forKey: .createdAt),
            updatedAt: try c.decode(Date.self, forKey: .updatedAt),
            rootID: try c.decode(BlockID.self, forKey: .rootID),
            blocks: try c.decode([BlockID: Block].self, forKey: .blocks)
        )
        rank = (try? c.decodeIfPresent(Double.self, forKey: .rank)) ?? nil
        recognizedText = try c.decodeIfPresent(String.self, forKey: .recognizedText)
        recognizedPages = try c.decodeIfPresent([String].self, forKey: .recognizedPages)
        pageSize = try c.decodeIfPresent(Size.self, forKey: .pageSize)
        pdfFile = try c.decodeIfPresent(String.self, forKey: .pdfFile)
        pdfText = try c.decodeIfPresent(String.self, forKey: .pdfText)
        pdfPages = try c.decodeIfPresent([Int?].self, forKey: .pdfPages)
        bookmarks = try c.decodeIfPresent([Int].self, forKey: .bookmarks) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        storedRecordings = try c.decodeIfPresent([Recording].self, forKey: .storedRecordings)
        transcriptText = try c.decodeIfPresent(String.self, forKey: .transcriptText)
    }

    /// How this page note's pages are laid out for editing.
    public var pageLayout: PageLayout { PageLayout(pageSize: pageSize ?? PageLayout.a4) }

    /// A copy with a new identity and the same block tree.
    public func duplicated(title: String, at date: Date = Date()) -> Note {
        var copy = Note(id: UUID(), title: title, kind: kind, paper: paper, folderID: folderID, isFavorite: false,
                        createdAt: date, updatedAt: date, rootID: rootID, blocks: blocks)
        copy.recognizedText = recognizedText
        copy.recognizedPages = recognizedPages
        copy.pageSize = pageSize
        copy.pdfFile = pdfFile
        copy.pdfText = pdfText
        copy.pdfPages = pdfPages
        copy.bookmarks = bookmarks
        copy.tags = tags
        copy.recordings = recordings
        copy.transcriptText = transcriptText
        return copy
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

    /// Takes the block tree of `other`, a later saved version of this note,
    /// keeping this note's other fields. Lets an editor that saves in the
    /// background keep the block ids the save assigned.
    public mutating func adoptBlocks(of other: Note) {
        guard other.id == id, other.rootID == rootID else { return }
        blocks = other.blocks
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
    /// 1: first format. 2: ink points packed as Float32 (decision 0019).
    /// 3: table blocks, which 0.1.0 can't read. Versions after that keep
    /// block kinds they don't know (`BlockContent.unknown`), so new kinds
    /// no longer need a bump.
    /// 6: stamps (0024). 7: edited pictures (0028). 8: audio recordings (0031).
    /// 9: text documents (0033).
    public static let currentFormatVersion = 9

    public var formatVersion: Int
    public let id: UUID
    public var title: String
    public var kind: NoteKind
    /// `nil` in metadata written before paper styles existed.
    public var paper: PaperStyle?
    public var folderID: UUID?
    public var isFavorite: Bool
    /// Place in its folder's manual order (decision 0030), written only when set.
    public var rank: Double?
    public var recognizedText: String?
    public var pdfText: String?
    /// Dictated text of the note's recordings (0031), for search.
    public var transcriptText: String?
    public var tags: [String]
    public var createdAt: Date
    public var updatedAt: Date

    public init(formatVersion: Int, id: UUID, title: String, kind: NoteKind, paper: PaperStyle?,
                folderID: UUID?, isFavorite: Bool, rank: Double? = nil, recognizedText: String? = nil, pdfText: String? = nil,
                transcriptText: String? = nil, tags: [String] = [], createdAt: Date, updatedAt: Date) {
        self.formatVersion = formatVersion
        self.id = id
        self.title = title
        self.kind = kind
        self.paper = paper
        self.folderID = folderID
        self.isFavorite = isFavorite
        self.rank = rank
        self.recognizedText = recognizedText
        self.pdfText = pdfText
        self.transcriptText = transcriptText
        self.tags = tags
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case formatVersion, id, title, kind, paper, folderID, isFavorite, rank, recognizedText, pdfText, transcriptText, tags, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            formatVersion: try c.decode(Int.self, forKey: .formatVersion),
            id: try c.decode(UUID.self, forKey: .id),
            title: try c.decode(String.self, forKey: .title),
            kind: try c.decode(NoteKind.self, forKey: .kind),
            paper: try c.decodeIfPresent(PaperStyle.self, forKey: .paper),
            folderID: try c.decodeIfPresent(UUID.self, forKey: .folderID),
            isFavorite: try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false,
            rank: (try? c.decodeIfPresent(Double.self, forKey: .rank)) ?? nil,
            recognizedText: try c.decodeIfPresent(String.self, forKey: .recognizedText),
            pdfText: try c.decodeIfPresent(String.self, forKey: .pdfText),
            transcriptText: try c.decodeIfPresent(String.self, forKey: .transcriptText),
            tags: try c.decodeIfPresent([String].self, forKey: .tags) ?? [],
            createdAt: try c.decode(Date.self, forKey: .createdAt),
            updatedAt: try c.decode(Date.self, forKey: .updatedAt)
        )
    }
}

extension Note {
    public var metadata: NoteMetadata {
        NoteMetadata(formatVersion: formatVersion, id: id, title: title, kind: kind, paper: paper,
                     folderID: folderID, isFavorite: isFavorite, rank: rank, recognizedText: recognizedText, pdfText: pdfText,
                     transcriptText: transcriptText, tags: tags, createdAt: createdAt, updatedAt: updatedAt)
    }
}

extension Note {
    /// The oldest format that can read this note: 9 for a text document (0033), 8 with a recording (0031), 7 with an edited picture
    /// (crop, opacity, turn, border or corners; 0028), 6 with a stamp (0024), 5 with
    /// a graph, chart, diagram, sticky note or tape (0022, 0023), 4 with a
    /// formula, 3 with a table, else 2.
    public var formatVersion: Int {
        // A text document is 9 whatever it holds: older apps would open it as an
        // empty canvas (they draw nothing placed `.flow`) and could save it back.
        if kind == .document { return 9 }
        if !recordings.isEmpty { return 8 }
        var version = 2
        for block in blocks.values {
            switch block.content {
            case .image(_, _, let edits) where !edits.isDefault: version = max(version, 7)
            case .stamp: version = max(version, 6)
            case .graph, .chart, .diagram, .sticky, .tape: version = max(version, 5)
            case .math: version = max(version, 4)
            case .table: version = max(version, 3)
            default: break
            }
        }
        return version
    }
}

extension Note {
    /// Files of every image block.
    public var imageFiles: [String] {
        blocks.values.compactMap { block in
            if case .image(let file, _, _) = block.content { file } else { nil }
        }
    }
}

public enum Tags {
    /// Tags typed by a person: "#" and surrounding spaces removed, empty and
    /// repeated tags (ignoring case) dropped, order kept.
    public static func normalize<S: Sequence>(_ tags: S) -> [String] where S.Element == String {
        var seen: Set<String> = []
        var result: [String] = []
        for tag in tags {
            let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                .trimmingCharacters(in: .whitespaces)
            guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { continue }
            result.append(clean)
        }
        return result
    }

    /// Splits "수업, #중요 시험" into tags (commas, spaces and "#" separate).
    public static func parse(_ text: String) -> [String] {
        normalize(text.components(separatedBy: CharacterSet(charactersIn: ", #\n")))
    }
}
