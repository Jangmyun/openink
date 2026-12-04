import Foundation

/// A library folder. Folders nest through `parentID`; notes point at their
/// folder with `Note.folderID`.
public struct Folder: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var parentID: UUID?
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, parentID: UUID? = nil, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.createdAt = createdAt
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
