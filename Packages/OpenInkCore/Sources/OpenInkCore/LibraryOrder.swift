import Foundation

/// A folder or a note, the two kinds of item a library location shows side
/// by side (decision 0030, Finder-like library).
public enum LibraryEntry: Hashable, Sendable, Identifiable {
    case folder(Folder)
    case note(NoteMetadata)

    public enum ID: Hashable, Sendable {
        case folder(UUID)
        case note(UUID)
    }

    public var id: ID {
        switch self {
        case .folder(let folder): .folder(folder.id)
        case .note(let note): .note(note.id)
        }
    }

    /// A folder's name or a note's title.
    public var name: String {
        switch self {
        case .folder(let folder): folder.name
        case .note(let note): note.title
        }
    }

    public var createdAt: Date {
        switch self {
        case .folder(let folder): folder.createdAt
        case .note(let note): note.createdAt
        }
    }

    public var rank: Double? {
        switch self {
        case .folder(let folder): folder.rank
        case .note(let note): note.rank
        }
    }

    public var isFolder: Bool {
        if case .folder = self { true } else { false }
    }
}

/// How a library location is ordered. Folders and notes follow the same
/// criterion (decision 0030).
public enum LibrarySort: String, CaseIterable, Sendable, Identifiable {
    public var id: Self { self }

    /// Last edited first; a folder counts as edited when a note anywhere in it was.
    case updated
    /// Newest first.
    case created
    /// By name, as Finder sorts (numbers by value, case-insensitive).
    case title
    /// The order the user arranged (`LibraryRank`).
    case manual
}

/// What a library location (the top level, or one folder) contains.
public enum LibraryLocation {
    /// The folders and notes shown in `parent` (nil: the top level). A folder
    /// or note whose folder is missing (deleted on another device) shows at
    /// the top level rather than disappearing.
    public static func items(in parent: UUID?, notes: [NoteMetadata], folders: [Folder]) -> [LibraryEntry] {
        let known = Set(folders.map(\.id))
        func location(_ id: UUID?) -> UUID? { id.flatMap { known.contains($0) ? $0 : nil } }
        // A folder that names itself as its parent would be inside itself; it shows at the top.
        return folders.filter { ($0.parentID == $0.id ? nil : location($0.parentID)) == parent }.map(LibraryEntry.folder)
            + notes.filter { location($0.folderID) == parent }.map(LibraryEntry.note)
    }

    /// The location an item shows in, by the same rule as `items(in:)`.
    public static func location(of item: LibraryEntry, folders: [Folder]) -> UUID? {
        let parent: UUID? = switch item {
        case .folder(let folder): folder.parentID == folder.id ? nil : folder.parentID
        case .note(let note): note.folderID
        }
        guard let parent, folders.contains(where: { $0.id == parent }) else { return nil }
        return parent
    }
}

public enum LibraryOrder {
    /// For each folder, when a note anywhere inside it was last edited; a
    /// folder with no notes uses the date it was made.
    public static func folderDates(notes: [NoteMetadata], folders: [Folder]) -> [UUID: Date] {
        var dates = Dictionary(folders.map { ($0.id, $0.createdAt) }, uniquingKeysWith: { first, _ in first })
        var latest: [UUID: Date] = [:]
        let parent = Dictionary(folders.map { ($0.id, $0.parentID) }, uniquingKeysWith: { first, _ in first })
        for note in notes {
            var current = note.folderID
            var seen: Set<UUID> = []
            while let id = current, parent[id] != nil, seen.insert(id).inserted {
                if latest[id].map({ note.updatedAt > $0 }) ?? true { latest[id] = note.updatedAt }
                current = parent[id] ?? nil
            }
        }
        for (id, date) in latest { dates[id] = date }
        return dates
    }

    /// `items` in display order.
    ///
    /// - `updated` and `created`: newest first; `title`: by name.
    /// - `foldersFirst` keeps folders ahead of notes (each group in the same
    ///   order); otherwise they interleave. Manual order ignores it.
    /// - `manual`: ranked items by rank, then unranked ones newest first.
    /// Ties fall back to the name, then the id, so the order never flickers.
    public static func sorted(_ items: [LibraryEntry], by sort: LibrarySort, foldersFirst: Bool,
                              folderDates: [UUID: Date] = [:]) -> [LibraryEntry] {
        func updated(_ item: LibraryEntry) -> Date {
            switch item {
            case .folder(let folder): folderDates[folder.id] ?? folder.createdAt
            case .note(let note): note.updatedAt
            }
        }
        func tieBreak(_ a: LibraryEntry, _ b: LibraryEntry) -> Bool {
            let byName = a.name.localizedStandardCompare(b.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            if a.isFolder != b.isFolder { return a.isFolder }
            return key(a.id) < key(b.id)
        }
        func before(_ a: LibraryEntry, _ b: LibraryEntry) -> Bool {
            if sort != .manual, foldersFirst, a.isFolder != b.isFolder { return a.isFolder }
            switch sort {
            case .updated:
                let da = updated(a), db = updated(b)
                return da != db ? da > db : tieBreak(a, b)
            case .created:
                return a.createdAt != b.createdAt ? a.createdAt > b.createdAt : tieBreak(a, b)
            case .title:
                let byName = a.name.localizedStandardCompare(b.name)
                if byName != .orderedSame { return byName == .orderedAscending }
                return a.createdAt != b.createdAt ? a.createdAt > b.createdAt : tieBreak(a, b)
            case .manual:
                switch (a.rank, b.rank) {
                case let (ra?, rb?) where ra != rb: return ra < rb
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.createdAt != b.createdAt ? a.createdAt > b.createdAt : tieBreak(a, b)
                }
            }
        }
        return items.sorted(by: before)
    }

    private static func key(_ id: LibraryEntry.ID) -> String {
        switch id {
        case .folder(let uuid): "f" + uuid.uuidString
        case .note(let uuid): "n" + uuid.uuidString
        }
    }
}

/// Manual order as fractional indexes (decision 0030): each item stores a
/// `rank`, smaller first. Moving one item between two others gives it a
/// rank between theirs, so only that item is rewritten (one `meta.json`,
/// which merges well through iCloud). Items without a rank follow the
/// ranked ones, newest first.
public enum LibraryRank {
    /// Gaps smaller than this are spread out again (every ranked item in the
    /// location gets 1, 2, 3, …) before Double runs out of precision.
    public static let minimumGap = 1e-6

    /// New ranks after moving `moving` (in this order) to sit together
    /// before `order[index]` (`index == order.count`: at the end), where
    /// `order` is the location in manual order. Ids not in `order` are
    /// ignored. Returns only the ranks that change: the moved items, any
    /// unranked items that now need a rank to stay ahead of them, or, when
    /// the gap is too small, every ranked item.
    public static func reorder(_ order: [LibraryEntry], moving: [LibraryEntry.ID], to index: Int) -> [LibraryEntry.ID: Double] {
        let present = Set(order.map(\.id))
        var movingIDs: [LibraryEntry.ID] = []
        for id in moving where present.contains(id) && !movingIDs.contains(id) { movingIDs.append(id) }
        guard !movingIDs.isEmpty else { return [:] }
        let movingSet = Set(movingIDs)
        let index = min(max(index, 0), order.count)
        let remaining = order.filter { !movingSet.contains($0.id) }
        let position = order[..<index].count { !movingSet.contains($0.id) }
        let byID = Dictionary(order.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sequence = Array(remaining[..<position]) + movingIDs.compactMap { byID[$0] } + Array(remaining[position...])

        // Everything up to the last moved item needs a rank; past it, items
        // keep theirs (ranked ones come first in `remaining`, so the tail is
        // still in order).
        let end = position + movingIDs.count
        let lower = remaining[..<position].last(where: { $0.rank != nil })?.rank
        let upper = position < remaining.count ? remaining[position].rank : nil
        let needing = sequence[..<end].filter { $0.rank == nil || movingSet.contains($0.id) }.map(\.id)
        let count = Double(needing.count)

        var ranks: [Double]
        switch (lower, upper) {
        case (nil, nil): ranks = (1...needing.count).map(Double.init)
        case (let low?, nil): ranks = (1...needing.count).map { low + Double($0) }
        case (nil, let high?): ranks = (1...needing.count).map { high - count - 1 + Double($0) }
        case (let low?, let high?):
            let step = (high - low) / (count + 1)
            ranks = (1...needing.count).map { low + step * Double($0) }
            if !(step >= minimumGap) { return renumber(sequence, through: end) }
        }
        // Unranked items placed before lower would break the order; that
        // can't happen because unranked items never precede ranked ones.
        var result: [LibraryEntry.ID: Double] = [:]
        for (id, rank) in zip(needing, ranks) where byID[id]?.rank != rank { result[id] = rank }
        return result
    }

    /// Ranks 1, 2, 3, … for the whole location: everything up to `end` and
    /// every ranked item after it.
    static func renumber(_ sequence: [LibraryEntry], through end: Int) -> [LibraryEntry.ID: Double] {
        var result: [LibraryEntry.ID: Double] = [:]
        var next = 1.0
        for (offset, item) in sequence.enumerated() where offset < end || item.rank != nil {
            if item.rank != next { result[item.id] = next }
            next += 1
        }
        return result
    }

    /// Ranks for `count` items arriving in a location (made or moved there),
    /// in order, placing them before everything already ranked. nil when the
    /// location has no ranks and `always` is false: unranked items already
    /// show newest first, so a new note is on top without one.
    public static func top(of items: [LibraryEntry], count: Int, always: Bool) -> [Double]? {
        guard count > 0 else { return [] }
        let first = items.compactMap(\.rank).min()
        guard first != nil || always else { return nil }
        let base = (first ?? 1).rounded(.down) - Double(count)
        return (0..<count).map { base + Double($0) }
    }
}

/// Where a drop lands on a library card (decision 0030). Its middle half
/// puts the dragged items into a folder; its outer quarters, and either
/// half of a note card, place them before or after it in manual order.
public enum LibraryDropZone: Equatable, Sendable {
    case before, after, into

    /// `x` from the card's leading edge. `arranging`: the location is in
    /// manual order. Outside manual order only folders take drops.
    public static func zone(x: Double, width: Double, isFolder: Bool, arranging: Bool) -> LibraryDropZone? {
        guard width > 0 else { return nil }
        let fraction = x / width
        if isFolder, !arranging || (0.25...0.75).contains(fraction) { return .into }
        guard arranging else { return nil }
        return fraction < 0.5 ? .before : .after
    }
}
