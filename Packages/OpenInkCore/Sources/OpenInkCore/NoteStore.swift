import Foundation

/// File-based note storage. Each note is a folder:
///
///     <id>.oink/
///       meta.json       NoteMetadata — read when listing
///       note.json       the full Note (block tree)
///       thumbnail.png   optional preview
///     folders.json      library folders
public struct NoteStore: Sendable {
    public enum ThumbnailUpdate: Sendable {
        case keep
        case remove
        case replace(Data)
    }

    static let folderExtension = "oink"
    static let metaFile = "meta.json"
    static let noteFile = "note.json"
    static let thumbnailFile = "thumbnail.png"
    static let foldersFile = "folders.json"

    public let directory: URL

    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func folder(for id: UUID) -> URL {
        directory.appending(path: "\(id.uuidString).\(Self.folderExtension)", directoryHint: .isDirectory)
    }

    public func thumbnailURL(for id: UUID) -> URL {
        folder(for: id).appending(path: Self.thumbnailFile)
    }

    /// All readable notes, most recently edited first. Unreadable folders are skipped.
    public func list() throws -> [NoteMetadata] {
        let folders = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == Self.folderExtension }
        let decoder = JSONDecoder()
        return folders
            .compactMap { folder in
                guard let data = try? Data(contentsOf: folder.appending(path: Self.metaFile)) else { return nil }
                return try? decoder.decode(NoteMetadata.self, from: data)
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public func load(_ id: UUID) throws -> Note {
        if let meta = try? Data(contentsOf: folder(for: id).appending(path: Self.metaFile)),
           let version = try? JSONDecoder().decode(FormatVersion.self, from: meta).formatVersion,
           version > NoteMetadata.currentFormatVersion {
            throw NoteError.newerFormat(version)
        }
        let data = try Data(contentsOf: folder(for: id).appending(path: Self.noteFile))
        return try JSONDecoder().decode(Note.self, from: data)
    }

    public func save(_ note: Note, thumbnail: ThumbnailUpdate = .keep) throws {
        let folder = folder(for: note.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        // Note body first, metadata last: a note only shows up in `list()`
        // once its body is fully written.
        try encoder.encode(note).write(to: folder.appending(path: Self.noteFile), options: .atomic)

        let thumbURL = folder.appending(path: Self.thumbnailFile)
        switch thumbnail {
        case .keep: break
        case .remove: try? FileManager.default.removeItem(at: thumbURL)
        case .replace(let data): try data.write(to: thumbURL, options: .atomic)
        }

        try encoder.encode(note.metadata).write(to: folder.appending(path: Self.metaFile), options: .atomic)
    }

    /// Loads a note, applies `change`, and saves it, keeping its thumbnail.
    @discardableResult
    public func update(_ id: UUID, _ change: (inout Note) -> Void) throws -> NoteMetadata {
        var note = try load(id)
        change(&note)
        try save(note)
        return note.metadata
    }

    // MARK: Backup

    /// Adds the notes in a backup (a folder laid out like this store) that
    /// this store doesn't have yet. Existing notes are never overwritten;
    /// folders are merged by id. Returns how many notes were added.
    @discardableResult
    public func restore(from backup: URL) throws -> Int {
        let manager = FileManager.default
        var added = 0
        for item in try manager.contentsOfDirectory(at: backup, includingPropertiesForKeys: nil)
        where item.pathExtension == Self.folderExtension {
            let target = directory.appending(path: item.lastPathComponent, directoryHint: .isDirectory)
            guard !manager.fileExists(atPath: target.path()),
                  manager.fileExists(atPath: item.appending(path: Self.metaFile).path()) else { continue }
            try manager.copyItem(at: item, to: target)
            added += 1
        }
        let backupFolders = (try? JSONDecoder().decode([Folder].self, from: Data(contentsOf: backup.appending(path: Self.foldersFile)))) ?? []
        if !backupFolders.isEmpty {
            let current = try listFolders()
            let known = Set(current.map(\.id))
            try saveFolders(current + backupFolders.filter { !known.contains($0.id) })
        }
        return added
    }

    // MARK: Folders

    public func listFolders() throws -> [Folder] {
        let url = directory.appending(path: Self.foldersFile)
        guard FileManager.default.fileExists(atPath: url.path()) else { return [] }
        return try JSONDecoder().decode([Folder].self, from: Data(contentsOf: url))
    }

    public func saveFolders(_ folders: [Folder]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(folders).write(to: directory.appending(path: Self.foldersFile), options: .atomic)
    }

    // MARK: Trash

    static let trashFolder = "Trash"
    static let deletedAtFile = "deleted-at"

    var trashDirectory: URL { directory.appending(path: Self.trashFolder, directoryHint: .isDirectory) }

    /// Moves a note to the trash, remembering when.
    public func trash(_ id: UUID, at date: Date = Date()) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        let target = trashDirectory.appending(path: folder(for: id).lastPathComponent, directoryHint: .isDirectory)
        if manager.fileExists(atPath: target.path()) { try manager.removeItem(at: target) }
        try manager.moveItem(at: folder(for: id), to: target)
        try Data(ISO8601DateFormatter().string(from: date).utf8).write(to: target.appending(path: Self.deletedAtFile))
    }

    /// Notes in the trash with when they were deleted, most recent first.
    public func listTrash() throws -> [(note: NoteMetadata, deletedAt: Date)] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: trashDirectory.path()) else { return [] }
        let decoder = JSONDecoder()
        let parser = ISO8601DateFormatter()
        return try manager.contentsOfDirectory(at: trashDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == Self.folderExtension }
            .compactMap { folder in
                guard let data = try? Data(contentsOf: folder.appending(path: Self.metaFile)),
                      let meta = try? decoder.decode(NoteMetadata.self, from: data) else { return nil }
                let stamp = (try? String(contentsOf: folder.appending(path: Self.deletedAtFile), encoding: .utf8)).flatMap(parser.date(from:))
                return (meta, stamp ?? meta.updatedAt)
            }
            .sorted { $0.deletedAt > $1.deletedAt }
    }

    public func trashedThumbnailURL(for id: UUID) -> URL {
        trashDirectory.appending(path: folder(for: id).lastPathComponent).appending(path: Self.thumbnailFile)
    }

    /// Puts a trashed note back in the library.
    public func restoreFromTrash(_ id: UUID) throws {
        let source = trashDirectory.appending(path: folder(for: id).lastPathComponent, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: source.appending(path: Self.deletedAtFile))
        try FileManager.default.moveItem(at: source, to: folder(for: id))
    }

    public func deleteFromTrash(_ id: UUID) throws {
        try FileManager.default.removeItem(at: trashDirectory.appending(path: folder(for: id).lastPathComponent))
    }

    /// Permanently deletes notes trashed before `date`. Returns how many.
    @discardableResult
    public func emptyTrash(before date: Date) throws -> Int {
        var count = 0
        for item in try listTrash() where item.deletedAt < date {
            try deleteFromTrash(item.note.id)
            count += 1
        }
        return count
    }

    public func delete(_ id: UUID) throws {
        try FileManager.default.removeItem(at: folder(for: id))
    }

    @discardableResult
    public func duplicate(_ id: UUID, title: String) throws -> NoteMetadata {
        let copy = try load(id).duplicated(title: title)
        // Attachments first, so the copy is complete once it is listed.
        let files = [copy.pdfFile].compactMap { $0 } + copy.imageFiles
        if !files.isEmpty {
            try FileManager.default.createDirectory(at: folder(for: copy.id), withIntermediateDirectories: true)
            for file in files {
                try FileManager.default.copyItem(at: attachmentURL(file, of: id), to: attachmentURL(file, of: copy.id))
            }
        }
        let thumbnail = try? Data(contentsOf: thumbnailURL(for: id))
        try save(copy, thumbnail: thumbnail.map { .replace($0) } ?? .keep)
        return copy.metadata
    }

    // MARK: Attachments

    public func attachmentURL(_ name: String, of id: UUID) -> URL {
        folder(for: id).appending(path: name)
    }

    /// Writes data into the note's folder under `name`.
    public func attach(_ data: Data, as name: String, to id: UUID) throws {
        try FileManager.default.createDirectory(at: folder(for: id), withIntermediateDirectories: true)
        try data.write(to: attachmentURL(name, of: id), options: .atomic)
    }

    public func removeAttachment(_ name: String, of id: UUID) {
        try? FileManager.default.removeItem(at: attachmentURL(name, of: id))
    }

    /// Copies a file into the note's folder under `name`.
    public func attach(_ source: URL, as name: String, to id: UUID) throws {
        let destination = attachmentURL(name, of: id)
        try FileManager.default.createDirectory(at: folder(for: id), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path()) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
    }
}

private struct FormatVersion: Decodable {
    let formatVersion: Int
}
