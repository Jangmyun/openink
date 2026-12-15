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
    /// Reads and writes go through file coordination, for a folder that
    /// iCloud Drive syncs (decision 0016).
    public let coordinated: Bool
    var io: FileAccess { FileAccess(coordinated: coordinated) }
    /// The newest note format this store opens; newer notes are refused with
    /// `NoteError.newerFormat`. Lowered only by tests that play an older app.
    public var newestReadableFormat = NoteMetadata.currentFormatVersion

    public init(directory: URL, coordinated: Bool = false) throws {
        self.directory = directory
        self.coordinated = coordinated
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// A store for a folder that may not exist (its reads and writes fail
    /// instead), so the app can still start when no folder can be made.
    public init(unchecked directory: URL) {
        self.directory = directory
        self.coordinated = false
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
                guard let data = try? io.read(folder.appending(path: Self.metaFile)) else { return nil }
                return try? decoder.decode(NoteMetadata.self, from: data)
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public func load(_ id: UUID) throws -> Note {
        if let meta = try? io.read(folder(for: id).appending(path: Self.metaFile)),
           let version = try? JSONDecoder().decode(FormatVersion.self, from: meta).formatVersion,
           version > newestReadableFormat {
            throw NoteError.newerFormat(version)
        }
        let data = try io.read(folder(for: id).appending(path: Self.noteFile))
        return try JSONDecoder().decode(Note.self, from: data)
    }

    /// The note's `meta.json` alone (no block tree), or nil when unreadable.
    public func metadata(of id: UUID) -> NoteMetadata? {
        guard let data = try? io.read(folder(for: id).appending(path: Self.metaFile)) else { return nil }
        return try? JSONDecoder().decode(NoteMetadata.self, from: data)
    }

    /// When the note's body was last written, by this device or a synced one.
    public func modificationDate(of id: UUID) -> Date? {
        let url = folder(for: id).appending(path: Self.noteFile)
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// Writes only the metadata derived from `note` (after a merge rewrote the body elsewhere).
    public func saveMetadata(of note: Note) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try withWriteLock { try io.write(encoder.encode(note.metadata), to: folder(for: note.id).appending(path: Self.metaFile)) }
    }

    /// Held while a note's files are written, and across the read and the
    /// write of `update`. Without it a whole-note rewrite made from an older
    /// read (the library tagging a note, a closed editor storing the text it
    /// recognized) could land after an editor's save and put older ink back.
    /// One lock for the process: writes are short, and it is reentrant so
    /// `update` and `withWriteLock` can call `save`.
    private static let writeLock = NSRecursiveLock()

    /// Runs `body` with no other note write in between: for reading what's on
    /// disk and writing a note made from it.
    public func withWriteLock<T>(_ body: () throws -> T) rethrows -> T {
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        return try body()
    }

    public func save(_ note: Note, thumbnail: ThumbnailUpdate = .keep) throws {
        try withWriteLock { try write(note, thumbnail: thumbnail) }
    }

    private func write(_ note: Note, thumbnail: ThumbnailUpdate) throws {
        let folder = folder(for: note.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        // Note body first, metadata last: a note only shows up in `list()`
        // once its body is fully written.
        try io.write(encoder.encode(note), to: folder.appending(path: Self.noteFile))

        let thumbURL = folder.appending(path: Self.thumbnailFile)
        switch thumbnail {
        case .keep: break
        case .remove: try? io.remove(thumbURL)
        case .replace(let data): try io.write(data, to: thumbURL)
        }

        try io.write(encoder.encode(note.metadata), to: folder.appending(path: Self.metaFile))
    }

    /// Loads a note, applies `change`, and saves it, keeping its thumbnail.
    @discardableResult
    public func update(_ id: UUID, _ change: (inout Note) -> Void) throws -> NoteMetadata {
        try withWriteLock {
            var note = try load(id)
            change(&note)
            try write(note, thumbnail: .keep)
            return note.metadata
        }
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
            guard !manager.fileExists(atPath: target.path(percentEncoded: false)),
                  manager.fileExists(atPath: item.appending(path: Self.metaFile).path(percentEncoded: false)) else { continue }
            try io.copy(item, to: target)
            added += 1
        }
        let backupFolders = (try? JSONDecoder().decode([Folder].self, from: io.read(backup.appending(path: Self.foldersFile)))) ?? []
        if !backupFolders.isEmpty {
            let current = try listFolders()
            let known = Set(current.map(\.id))
            try saveFolders(current + backupFolders.filter { !known.contains($0.id) })
        }
        return added
    }

    /// Adds the deleted notes of a backup (or an older library folder) that
    /// this store's trash doesn't have. Returns how many.
    @discardableResult
    public func restoreTrash(from backup: URL) throws -> Int {
        let manager = FileManager.default
        let source = backup.appending(path: Self.trashFolder, directoryHint: .isDirectory)
        guard manager.fileExists(atPath: source.path(percentEncoded: false)) else { return 0 }
        try manager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        var added = 0
        for item in try manager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        where item.pathExtension == Self.folderExtension {
            let target = trashDirectory.appending(path: item.lastPathComponent, directoryHint: .isDirectory)
            guard !manager.fileExists(atPath: target.path(percentEncoded: false)) else { continue }
            try io.copy(item, to: target)
            added += 1
        }
        return added
    }

    // MARK: Folders

    public func listFolders() throws -> [Folder] {
        let url = directory.appending(path: Self.foldersFile)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return [] }
        return try JSONDecoder().decode([Folder].self, from: io.read(url))
    }

    public func saveFolders(_ folders: [Folder]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try io.write(encoder.encode(folders), to: directory.appending(path: Self.foldersFile))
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
        if manager.fileExists(atPath: target.path(percentEncoded: false)) { try io.remove(target) }
        try io.move(folder(for: id), to: target)
        try io.write(Data(ISO8601DateFormatter().string(from: date).utf8), to: target.appending(path: Self.deletedAtFile))
    }

    /// Notes in the trash with when they were deleted, most recent first.
    public func listTrash() throws -> [(note: NoteMetadata, deletedAt: Date)] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: trashDirectory.path(percentEncoded: false)) else { return [] }
        let decoder = JSONDecoder()
        let parser = ISO8601DateFormatter()
        return try manager.contentsOfDirectory(at: trashDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == Self.folderExtension }
            .compactMap { folder in
                guard let data = try? io.read(folder.appending(path: Self.metaFile)),
                      let meta = try? decoder.decode(NoteMetadata.self, from: data) else { return nil }
                let stamp = (try? String(contentsOf: folder.appending(path: Self.deletedAtFile), encoding: .utf8)).flatMap(parser.date(from:))
                return (meta, stamp ?? meta.updatedAt)
            }
            .sorted { $0.deletedAt > $1.deletedAt }
    }

    public func trashedThumbnailURL(for id: UUID) -> URL {
        trashDirectory.appending(path: folder(for: id).lastPathComponent).appending(path: Self.thumbnailFile)
    }

    /// A note in the trash, as it was saved.
    public func loadTrashed(_ id: UUID) throws -> Note {
        let folder = trashDirectory.appending(path: folder(for: id).lastPathComponent, directoryHint: .isDirectory)
        return try JSONDecoder().decode(Note.self, from: io.read(folder.appending(path: Self.noteFile)))
    }

    /// Puts a trashed note back in the library.
    public func restoreFromTrash(_ id: UUID) throws {
        let source = trashDirectory.appending(path: folder(for: id).lastPathComponent, directoryHint: .isDirectory)
        try? io.remove(source.appending(path: Self.deletedAtFile))
        try io.move(source, to: folder(for: id))
    }

    public func deleteFromTrash(_ id: UUID) throws {
        try io.remove(trashDirectory.appending(path: folder(for: id).lastPathComponent))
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
        try io.remove(folder(for: id))
    }

    @discardableResult
    public func duplicate(_ id: UUID, title: String) throws -> NoteMetadata {
        var copy = try load(id).duplicated(title: title)
        // A recording whose audio is missing (a merge brought back a deleted
        // one) is left out of the copy instead of failing it.
        let manager = FileManager.default
        func exists(_ file: String) -> Bool { manager.fileExists(atPath: attachmentURL(file, of: id).path(percentEncoded: false)) }
        copy.recordings = copy.recordings.compactMap { recording in
            guard exists(recording.file) else { return nil }
            var recording = recording
            if let transcript = recording.transcriptFile, !exists(transcript) { recording.transcriptFile = nil }
            return recording
        }
        // Attachments first, so the copy is complete once it is listed.
        let files = [copy.pdfFile].compactMap { $0 } + copy.imageFiles + copy.recordingFiles
        if !files.isEmpty {
            try FileManager.default.createDirectory(at: folder(for: copy.id), withIntermediateDirectories: true)
            for file in files {
                try io.copy(attachmentURL(file, of: id), to: attachmentURL(file, of: copy.id))
            }
        }
        let thumbnail = try? io.read(thumbnailURL(for: id))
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
        try io.write(data, to: attachmentURL(name, of: id))
    }

    public func removeAttachment(_ name: String, of id: UUID) {
        try? io.remove(attachmentURL(name, of: id))
    }

    /// Copies a file into the note's folder under `name`.
    public func attach(_ source: URL, as name: String, to id: UUID) throws {
        let destination = attachmentURL(name, of: id)
        try FileManager.default.createDirectory(at: folder(for: id), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            try io.remove(destination)
        }
        try io.copy(source, to: destination)
    }
}

private struct FormatVersion: Decodable {
    let formatVersion: Int
}
