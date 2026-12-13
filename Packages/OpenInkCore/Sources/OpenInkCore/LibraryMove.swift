import Foundation

extension [Folder] {
    /// Folders directly under `parent` (the top level when nil), by name.
    public func children(of parent: UUID?) -> [Folder] {
        filter { $0.parentID == parent }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Folders as a flat list in outline order with their depth, for menus,
    /// pickers and the sidebar. The contents of `collapsed` folders are left
    /// out. A folder whose parent is missing (deleted on another device)
    /// shows at the top level rather than disappearing.
    public func tree(collapsed: Set<UUID> = []) -> [(folder: Folder, depth: Int)] {
        let ids = Set(map(\.id))
        var byParent: [UUID?: [Folder]] = [:]
        for folder in self {
            let parent = folder.parentID.flatMap { ids.contains($0) ? $0 : nil }
            byParent[parent, default: []].append(folder)
        }
        var result: [(folder: Folder, depth: Int)] = []
        var seen: Set<UUID> = []
        func walk(_ parent: UUID?, _ depth: Int) {
            let folders = (byParent[parent] ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            for folder in folders where seen.insert(folder.id).inserted {
                result.append((folder, depth))
                if !collapsed.contains(folder.id) { walk(folder.id, depth + 1) }
            }
        }
        walk(nil, 0)
        return result
    }

    /// Whether any folder sits directly under `id`.
    public func hasChildren(_ id: UUID) -> Bool {
        contains { $0.parentID == id }
    }

    /// Folders that can take all of `moving` (and their contents): every
    /// folder except the moving ones and anything nested in them.
    public func moveTargets(forMoving moving: some Sequence<UUID>) -> Set<UUID> {
        var excluded: Set<UUID> = []
        for id in moving { excluded.formUnion(subtree(of: id)) }
        return Set(map(\.id)).subtracting(excluded)
    }

    /// Of `ids`, the ones not nested in another of `ids`, in their given
    /// order: moving a folder already carries what's inside it.
    public func outermost(_ ids: some Sequence<UUID>) -> [UUID] {
        var unique: [UUID] = []
        for id in ids where !unique.contains(id) { unique.append(id) }
        let chosen = Set(unique)
        return unique.filter { id in
            !path(to: id).dropLast().contains { chosen.contains($0.id) }
        }
    }
}

/// What moving a set of notes and folders to one destination does, worked
/// out before anything is written so the library can save once.
public struct LibraryMove: Equatable, Sendable {
    /// The folder everything goes into; nil is the top level.
    public let destination: UUID?
    /// Notes whose folder changes (those already there are left out).
    public private(set) var notes: [UUID] = []
    /// Folders that get `destination` as their parent.
    public private(set) var folders: [UUID] = []
    /// Folders that stay put because `destination` is the folder itself or
    /// inside it.
    public private(set) var refused: [UUID] = []

    public var isEmpty: Bool { notes.isEmpty && folders.isEmpty }

    /// Plans the move. Unknown ids are ignored; a folder inside another
    /// moving folder goes along with it instead of moving on its own; a
    /// destination that doesn't exist moves nothing.
    public init(notes: [NoteMetadata], folders: [Folder], movingNotes: some Sequence<UUID>,
                movingFolders: some Sequence<UUID>, to destination: UUID?) {
        self.destination = destination
        if let destination, !folders.contains(where: { $0.id == destination }) { return }
        let current = Dictionary(notes.map { ($0.id, $0.folderID) }, uniquingKeysWith: { first, _ in first })
        var seenNotes: Set<UUID> = []
        for id in movingNotes where seenNotes.insert(id).inserted {
            if let folder = current[id], folder != destination { self.notes.append(id) }
        }
        let known = Set(folders.map(\.id))
        for id in folders.outermost(movingFolders.filter(known.contains)) {
            if let destination, folders.subtree(of: id).contains(destination) {
                refused.append(id)
            } else if folders.first(where: { $0.id == id })?.parentID != destination {
                self.folders.append(id)
            }
        }
    }

    /// The folder list after the move.
    public func apply(to list: [Folder]) -> [Folder] {
        let moving = Set(folders)
        return list.map { folder in
            var folder = folder
            if moving.contains(folder.id) { folder.parentID = destination }
            return folder
        }
    }
}

/// The text a dragged library item carries. Notes are their bare id (what
/// older builds dragged); folders are marked so a folder dropped on a
/// folder is never taken for a note. Several items are one per line.
public enum LibraryDrag {
    static let folderPrefix = "openink-folder:"

    public static func payload(notes: some Sequence<UUID>, folders: some Sequence<UUID> = [UUID]()) -> String {
        (notes.map(\.uuidString) + folders.map { folderPrefix + $0.uuidString }).joined(separator: "\n")
    }

    /// The notes and folders in dropped strings; anything else is ignored.
    public static func parse(_ strings: [String]) -> (notes: [UUID], folders: [UUID]) {
        var notes: [UUID] = [], folders: [UUID] = []
        for line in strings.flatMap({ $0.split(whereSeparator: \.isNewline) }) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix(folderPrefix) {
                if let id = UUID(uuidString: String(text.dropFirst(folderPrefix.count))), !folders.contains(id) { folders.append(id) }
            } else if let id = UUID(uuidString: text), !notes.contains(id) {
                notes.append(id)
            }
        }
        return (notes, folders)
    }
}
