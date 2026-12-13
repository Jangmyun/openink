import Foundation

/// A library folder. Folders nest through `parentID`; notes point at their
/// folder with `Note.folderID`.
///
/// `color` and `icon` (decision 0029, folder colors and icons)
/// and `rank` (decision 0030, manual order) are written only when set, so a
/// folder without them encodes exactly as before they existed, and older
/// `folders.json` files read unchanged.
public struct Folder: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var parentID: UUID?
    public var createdAt: Date
    /// sRGB "#RRGGBBAA", or nil for the default look.
    public var color: String?
    /// A symbol or emoji shown instead of the folder symbol.
    public var icon: LibraryIcon?
    /// Place in its location's manual order (a fractional index, smaller
    /// first); nil until the user arranges the location (`LibraryRank`).
    public var rank: Double?

    public init(id: UUID = UUID(), name: String, parentID: UUID? = nil, createdAt: Date = Date(),
                color: String? = nil, icon: LibraryIcon? = nil, rank: Double? = nil) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.createdAt = createdAt
        self.color = color
        self.icon = icon
        self.rank = rank
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, parentID, createdAt, color, icon, rank
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        parentID = try container.decodeIfPresent(UUID.self, forKey: .parentID)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        // A color or icon this version can't read (say, a kind of icon from a
        // newer app) is dropped rather than failing the whole folder list.
        color = (try? container.decodeIfPresent(String.self, forKey: .color)) ?? nil
        icon = (try? container.decodeIfPresent(LibraryIcon.self, forKey: .icon)) ?? nil
        rank = (try? container.decodeIfPresent(Double.self, forKey: .rank)) ?? nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(parentID, forKey: .parentID)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(color, forKey: .color)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encodeIfPresent(rank, forKey: .rank)
    }
}

/// A folder's icon: an SF Symbol by name, or one emoji. Stored as
/// `{"symbol": "book"}` or `{"emoji": "📚"}`.
public enum LibraryIcon: Codable, Hashable, Sendable {
    case symbol(String)
    case emoji(String)

    private enum CodingKeys: String, CodingKey {
        case symbol, emoji
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let name = try container.decodeIfPresent(String.self, forKey: .symbol) {
            self = .symbol(name)
        } else if let emoji = try container.decodeIfPresent(String.self, forKey: .emoji) {
            self = .emoji(emoji)
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown icon"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .symbol(let name): try container.encode(name, forKey: .symbol)
        case .emoji(let emoji): try container.encode(emoji, forKey: .emoji)
        }
    }

    /// Whether a character shows as an emoji: one drawn as emoji by default
    /// (😀, 🇰🇷), or a text character asked to be one (❤️, 1️⃣).
    public static func isEmoji(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation
            || (first.properties.isEmoji && character.unicodeScalars.count > 1)
    }

    /// The last emoji typed in `text` (one grapheme, so 👩‍💻 and 🇰🇷 stay
    /// whole), or nil when it has none. Typing another emoji into the field
    /// replaces the one before.
    public static func emoji(in text: String) -> String? {
        text.last(where: isEmoji).map(String.init)
    }
}

extension [Folder] {
    /// `id` and every folder nested under it.
    public func subtree(of id: UUID) -> Set<UUID> {
        var result: Set<UUID> = [id]
        var frontier = [id]
        while let current = frontier.popLast() {
            for folder in self where folder.parentID == current && !result.contains(folder.id) {
                result.insert(folder.id)
                frontier.append(folder.id)
            }
        }
        return result
    }

    /// Folder names from the top level down to `id`.
    public func path(to id: UUID) -> [Folder] {
        var path: [Folder] = []
        var current: UUID? = id
        var seen: Set<UUID> = []
        while let currentID = current, !seen.contains(currentID), let folder = first(where: { $0.id == currentID }) {
            seen.insert(currentID)
            path.insert(folder, at: 0)
            current = folder.parentID
        }
        return path
    }
}
