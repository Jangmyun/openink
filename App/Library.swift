import Foundation
import Observation
import OpenInkCore
import PencilKit
import QuartzCore

/// The list of notes shown on the library screen. Owns the store.
@Observable @MainActor
final class Library {
    let store: NoteStore
    private(set) var notes: [NoteMetadata] = []
    private(set) var folders: [Folder] = []
    /// Deleted notes, kept for `trashDays` days.
    private(set) var trash: [(note: NoteMetadata, deletedAt: Date)] = []
    nonisolated static let trashDays = 30
    var errorMessage: String?

    /// How the library grid is ordered: folders and notes by the same
    /// criterion (decision 0030). Persisted in user defaults.
    var sort: LibrarySort {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: Self.sortKey) }
    }

    /// Folders stay ahead of notes (Finder's "Keep folders on top"), except
    /// in manual order. Persisted in user defaults; on by default.
    var foldersFirst: Bool {
        didSet { UserDefaults.standard.set(foldersFirst, forKey: Self.foldersFirstKey) }
    }

    /// Paper used for new notes. Persisted in user defaults.
    var defaultPaper: PaperStyle {
        didSet {
            if let data = try? JSONEncoder().encode(defaultPaper) {
                UserDefaults.standard.set(data, forKey: Self.defaultPaperKey)
            }
        }
    }

    private static let defaultPaperKey = "defaultPaper"
    private static let sortKey = "librarySort"
    private static let foldersFirstKey = "libraryFoldersFirst"

    /// The library is in iCloud Drive and syncs with the user's other devices.
    let isCloud: Bool
    @ObservationIgnored private var sync: CloudSync?

    /// What the library shows: notes, folders and deleted notes, read from the store.
    struct Contents: Sendable {
        var notes: [NoteMetadata] = []
        var folders: [Folder] = []
        var trash: [(note: NoteMetadata, deletedAt: Date)] = []

        /// Reads the store, first emptying notes deleted more than `trashDays` ago.
        nonisolated static func read(_ store: NoteStore) throws -> Contents {
            try store.emptyTrash(before: Date.now.addingTimeInterval(-Double(Library.trashDays) * 86_400))
            return Contents(notes: try store.list(), folders: try store.listFolders(), trash: try store.listTrash())
        }
    }

    /// `contents`: already read (off the main thread at launch); read now when nil.
    init(store: NoteStore, isCloud: Bool = false, contents: Contents? = nil) {
        self.store = store
        self.isCloud = isCloud
        self.defaultPaper = UserDefaults.standard.data(forKey: Self.defaultPaperKey)
            .flatMap { try? JSONDecoder().decode(PaperStyle.self, from: $0) } ?? .default
        self.sort = UserDefaults.standard.string(forKey: Self.sortKey).flatMap(LibrarySort.init) ?? .updated
        self.foldersFirst = UserDefaults.standard.object(forKey: Self.foldersFirstKey) as? Bool ?? true
        if let contents {
            notes = contents.notes
            folders = contents.folders
            trash = contents.trash
        } else {
            reload()
        }
        if isCloud {
            let sync = CloudSync(store: store) { [weak self] in self?.reload() }
            self.sync = sync
            sync.start()
        }
    }

    /// Opens the user's library. Finding the iCloud container, creating the
    /// notes folder and reading it can each block for seconds on a device
    /// that has never run the app (Apple: never ask for the ubiquity container
    /// on the main thread), so all of it runs in the background while the app
    /// shows its launch screen. If iCloud's folder can't be used, the notes stay
    /// on this device; if even that fails, a temporary folder keeps the app usable.
    static func load() async -> Library {
        #if DEBUG
        if DebugLaunch.sampleLibrary { return DebugSampleLibrary.make() }
        #endif
        let opened = await Task.detached(priority: .userInitiated) { () -> (NoteStore, Bool, Contents?, String?) in
            let location = CloudStorage.resolve()
            var problem: String?
            let candidates = location.isCloud ? [(location.notes, true), (CloudStorage.localNotes, false)] : [(CloudStorage.localNotes, false)]
            for (directory, cloud) in candidates {
                do {
                    let store = try NoteStore(directory: directory, coordinated: cloud)
                    return (store, cloud, try? Contents.read(store), problem)
                } catch {
                    print("[OpenInk] library: can't open \(directory.path(percentEncoded: false)): \(error)")
                    problem = error.localizedDescription
                }
            }
            let fallback = URL.temporaryDirectory.appending(path: "Notes", directoryHint: .isDirectory)
            let store = (try? NoteStore(directory: fallback)) ?? NoteStore(unchecked: fallback)
            return (store, false, Contents(), problem)
        }.value
        let library = Library(store: opened.0, isCloud: opened.1, contents: opened.2)
        if let problem = opened.3 { library.errorMessage = problem }
        return library
    }

    /// Adds notes from a backup folder that aren't in the library yet.
    func restore(from url: URL) -> Int? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let added = perform { try store.restore(from: url) }
        reload()
        indexHandwriting()
        return added
    }

    func reload() {
        perform {
            let contents = try Contents.read(store)
            notes = contents.notes
            folders = contents.folders
            trash = contents.trash
        }
    }

    // MARK: Queries

    /// Notes to show for a sidebar selection, filtered by `search` and sorted.
    /// All Notes (the top level) and a folder show only the notes directly in
    /// them (`items(for:)` adds their folders); searching them searches
    /// everything inside. Recents is every note, last edited first.
    func notes(for selection: LibrarySelection, search: String = "") -> [NoteMetadata] {
        let query = search.trimmingCharacters(in: .whitespaces)
        var result: [NoteMetadata]
        switch selection {
        case .all:
            result = query.isEmpty ? homeNotes : notes
        case .recents:
            result = notes
        case .favorites:
            result = notes.filter(\.isFavorite)
        case .trash:
            result = trash.map(\.note)
        case .tag(let tag):
            result = notes.filter { $0.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }
        case .folder(let id):
            if query.isEmpty {
                result = notes.filter { $0.folderID == id }
            } else {
                let scope = folders.subtree(of: id)
                result = notes.filter { $0.folderID.map(scope.contains) ?? false }
            }
        }
        if query.hasPrefix("#") {
            // "#tag" searches tags only.
            let tag = String(query.dropFirst())
            result = result.filter { note in note.tags.contains { $0.localizedStandardContains(tag) } }
        } else if !query.isEmpty {
            result = result.filter { note in
                note.title.localizedStandardContains(query)
                    || note.tags.contains { $0.localizedStandardContains(query) }
                    || (note.recognizedText?.localizedStandardContains(query) ?? false)
                    || (note.pdfText?.localizedStandardContains(query) ?? false)
                    || (note.transcriptText?.localizedStandardContains(query) ?? false)
            }
        }
        if selection == .recents { return result.sorted { $0.updatedAt > $1.updatedAt } }
        return sortedFlat(result)
    }

    /// Notes not in any folder, or in one that no longer exists.
    private var homeNotes: [NoteMetadata] {
        let known = Set(folders.map(\.id))
        return notes.filter { $0.folderID.map { !known.contains($0) } ?? true }
    }

    /// A flat list (favorites, tags, search results) by the chosen criterion.
    /// It mixes locations, so it has no manual order: Manual shows it last
    /// edited first.
    private func sortedFlat(_ notes: [NoteMetadata]) -> [NoteMetadata] {
        let criterion: LibrarySort = sort == .manual ? .updated : sort
        return LibraryOrder.sorted(notes.map(LibraryEntry.note), by: criterion, foldersFirst: false).compactMap {
            if case .note(let note) = $0 { note } else { nil }
        }
    }

    /// What the grid shows for a sidebar selection. All Notes and folders are
    /// places: their folders and notes together, sorted with `sort` and
    /// `foldersFirst` (Finder-like, decision 0030). Searches and the other
    /// lists are notes only.
    func items(for selection: LibrarySelection, search: String = "") -> [LibraryEntry] {
        let location: UUID?
        switch selection {
        case .all: location = nil
        case .folder(let id): location = id
        default: return notes(for: selection, search: search).map(LibraryEntry.note)
        }
        guard search.trimmingCharacters(in: .whitespaces).isEmpty else {
            return notes(for: selection, search: search).map(LibraryEntry.note)
        }
        return items(in: location, by: sort)
    }

    /// The folders and notes in a location (nil: the top level), in order.
    func items(in location: UUID?, by sort: LibrarySort) -> [LibraryEntry] {
        let contents = LibraryLocation.items(in: location, notes: notes, folders: folders)
        let dates = sort == .updated ? LibraryOrder.folderDates(notes: notes, folders: folders) : [:]
        return LibraryOrder.sorted(contents, by: sort, foldersFirst: foldersFirst, folderDates: dates)
    }

    /// Ranks for items arriving in a location (decision 0030: they go on top
    /// of its manual order). `always` false: nil while the location has no
    /// manual order, where the newest item is on top anyway.
    private func arrivalRanks(in location: UUID?, count: Int, always: Bool) -> [Double]? {
        LibraryRank.top(of: LibraryLocation.items(in: location, notes: notes, folders: folders), count: count, always: always)
    }

    // MARK: Manual order

    /// Puts notes and folders just before or after `target` in `location`'s
    /// manual order (what dropping on a card's edge does). Items from
    /// another place move into the location first. Writes only the ranks
    /// that change: usually one `meta.json`, or `folders.json` once.
    /// `refused`: folders that couldn't come in because the location is
    /// inside them.
    @discardableResult
    func arrange(notes noteIDs: [UUID], folders folderIDs: [UUID], in location: UUID?,
                 beside target: LibraryEntry.ID, after: Bool) -> (arranged: Bool, refused: [UUID]) {
        let here = Set(LibraryLocation.items(in: location, notes: notes, folders: folders).map(\.id))
        let outsideNotes = noteIDs.filter { !here.contains(.note($0)) }
        let outsideFolders = folderIDs.filter { !here.contains(.folder($0)) }
        var refused: [UUID] = []
        if !outsideNotes.isEmpty || !outsideFolders.isEmpty {
            refused = move(notes: outsideNotes, folders: outsideFolders, to: location).refused
        }
        let order = items(in: location, by: .manual)
        guard let targetIndex = order.firstIndex(where: { $0.id == target }) else { return (false, refused) }
        let requested = Set(noteIDs.map(LibraryEntry.ID.note) + folderIDs.map(LibraryEntry.ID.folder))
        let moving = order.map(\.id).filter(requested.contains)
        guard !moving.isEmpty else { return (false, refused) }
        writeRanks(LibraryRank.reorder(order, moving: moving, to: targetIndex + (after ? 1 : 0)))
        return (true, refused)
    }

    /// Rank writes that run in the background (a renumbered location), in order.
    @ObservationIgnored private var rankWrites: Task<Void, Never>?
    /// More notes than this to rank at once (renumbering a location) are
    /// written off the main thread; each is a full note rewrite.
    nonisolated static let backgroundRankWrites = 8

    /// Waits for background rank writes to reach the disk.
    func finishRankWrites() async {
        await rankWrites?.value
    }

    /// Saves new ranks: each note once, the folder list once. The list on
    /// screen changes at once; many note writes go to the background.
    private func writeRanks(_ ranks: [LibraryEntry.ID: Double]) {
        var noteRanks: [(UUID, Double)] = []
        var updated = folders
        var foldersChanged = false
        for (id, rank) in ranks {
            switch id {
            case .note(let noteID):
                noteRanks.append((noteID, rank))
            case .folder(let folderID):
                if let index = updated.firstIndex(where: { $0.id == folderID }) {
                    updated[index].rank = rank
                    foldersChanged = true
                }
            }
        }
        if noteRanks.count > Self.backgroundRankWrites {
            var list = notes
            let byID = Dictionary(noteRanks, uniquingKeysWith: { first, _ in first })
            for index in list.indices { if let rank = byID[list[index].id] { list[index].rank = rank } }
            notes = list
            let store = store, previous = rankWrites, pending = noteRanks
            rankWrites = Task { [weak self] in
                await previous?.value
                let failure = await Task.detached(priority: .userInitiated) { () -> String? in
                    var failure: String?
                    for (id, rank) in pending {
                        do { try store.update(id) { $0.rank = rank } } catch { failure = error.localizedDescription }
                    }
                    return failure
                }.value
                if let failure { self?.errorMessage = failure }
            }
        } else {
            var saved: [NoteMetadata] = []
            for (id, rank) in noteRanks {
                if let meta = perform({ try store.update(id) { $0.rank = rank } }) { saved.append(meta) }
            }
            didSave(saved, keepOrder: true)
        }
        if foldersChanged {
            perform {
                try store.saveFolders(updated)
                folders = updated
            }
        }
    }

    // MARK: Handwriting index

    /// Notes open in an editor; the indexer leaves them to their document.
    private(set) var openNotes: Set<UUID> = []
    private var indexing: Task<Void, Never>?
    /// The languages the running pass reads in, and which pass it is.
    private var indexingLanguages: [String]?
    private var indexingPass = 0
    @ObservationIgnored private var powerWatch: Task<Void, Never>?

    func didOpen(_ id: UUID) { openNotes.insert(id) }
    func didClose(_ id: UUID) { openNotes.remove(id) }

    var isIndexing: Bool { indexing != nil }
    /// Pause between notes read again after a language change, so a big
    /// library re-indexes gradually.
    @ObservationIgnored var reindexPause: Duration = .seconds(2)
    #if DEBUG
    /// For debug checks: notes the indexer wrote, and the longest the main
    /// thread spent on one note's write (seconds).
    @ObservationIgnored var debugIndexWrites = 0
    @ObservationIgnored var debugIndexMainMax: Double = 0
    #endif

    /// Recognizes handwriting in notes saved before search existed, and reads
    /// again notes indexed in other languages than `languages` (nil: the
    /// current setting), one at a time in the background — those with a
    /// pause between notes and not in Low Power Mode (resumed when it ends).
    /// Loading, recognizing and writing run off the main thread; notes open
    /// in an editor are left to their document. A pass in other languages
    /// stops and starts over in these; switching back to the languages the
    /// notes were read in re-reads only notes re-read in between.
    func indexHandwriting(languages: [String]? = nil) {
        watchPowerState()
        let follows = languages == nil
        let languages = languages ?? HandwritingRecognizer.languages()
        if indexing != nil {
            guard indexingLanguages != languages else { return }
            indexing?.cancel()
            indexing = nil
        }
        let directory = store.directory
        var index = HandwritingIndexState.load(for: directory)
        let indexed = notes.filter { $0.recognizedText != nil }.map(\.id)
        index.compact(indexed: indexed, current: languages)
        HandwritingIndexState.save(index, for: directory)
        let missing = notes.filter { $0.recognizedText == nil }.map(\.id)
        let stale = indexed.filter { index.isStale($0, for: languages) }
        let pending = missing.map { ($0, false) } + stale.map { ($0, true) }
        guard !pending.isEmpty else { return }
        let store = store
        let retries = RecognitionLanguages.needsSeveralReadings(languages)
        indexingPass += 1
        let pass = indexingPass
        indexingLanguages = languages
        indexing = Task { [weak self] in
            for (id, isStale) in pending {
                guard let self, !Task.isCancelled else { return }
                // The setting changed: stop and start over in the new languages.
                if follows, HandwritingRecognizer.languages() != languages { break }
                if self.openNotes.contains(id) { continue }
                if isStale {
                    if ProcessInfo.processInfo.isLowPowerModeEnabled { continue }
                    try? await Task.sleep(for: self.reindexPause)
                    if Task.isCancelled || self.openNotes.contains(id) { continue }
                }
                let read = Task.detached(priority: .background) { () -> (text: String, pages: [String]?)? in
                    guard let note = try? store.load(id) else { return nil }
                    return HandwritingIndexState.searchText(for: note, languages: languages, retries: retries)
                }
                let result = await withTaskCancellationHandler { await read.value } onCancel: { read.cancel() }
                guard let result, !Task.isCancelled, !self.openNotes.contains(id) else { continue }
                // Reload just before writing so only the text changes.
                let meta = await Task.detached(priority: .background) {
                    try? store.update(id) {
                        $0.recognizedText = result.text
                        $0.recognizedPages = result.pages
                    }
                }.value
                #if DEBUG
                let start = CACurrentMediaTime()
                #endif
                if let meta { self.didSave(meta, keepOrder: true) }
                var index = HandwritingIndexState.load(for: directory)
                index.indexed(id, in: languages)
                HandwritingIndexState.save(index, for: directory)
                #if DEBUG
                self.debugIndexWrites += 1
                self.debugIndexMainMax = max(self.debugIndexMainMax, CACurrentMediaTime() - start)
                #endif
            }
            guard let self, self.indexingPass == pass else { return }
            self.indexing = nil
            self.indexingLanguages = nil
            var index = HandwritingIndexState.load(for: directory)
            index.compact(indexed: self.notes.filter { $0.recognizedText != nil }.map(\.id), current: languages)
            HandwritingIndexState.save(index, for: directory)
            if follows, HandwritingRecognizer.languages() != languages { self.indexHandwriting() }
        }
    }

    /// Picks up skipped re-reading when Low Power Mode ends.
    private func watchPowerState() {
        guard powerWatch == nil else { return }
        powerWatch = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange).map({ _ in () }) {
                guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { continue }
                self?.indexHandwriting()
            }
        }
    }

    func subfolders(of parent: UUID?) -> [Folder] {
        folders.children(of: parent)
    }

    func folder(_ id: UUID) -> Folder? { folders.first { $0.id == id } }

    /// Number of notes in a folder and everything under it.
    func noteCount(in id: UUID) -> Int {
        let scope = folders.subtree(of: id)
        return notes.count { $0.folderID.map(scope.contains) ?? false }
    }

    /// Folders as a flat, indented list, for menus and the sidebar.
    func folderTree(collapsed: Set<UUID> = []) -> [(folder: Folder, depth: Int)] {
        folders.tree(collapsed: collapsed)
    }

    // MARK: Folders

    @discardableResult
    func createFolder(named name: String, in parent: UUID?) -> Folder? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let folder = Folder(name: name, parentID: parent, rank: arrivalRanks(in: parent, count: 1, always: false)?.first)
        return perform {
            try store.saveFolders(folders + [folder])
            folders.append(folder)
            return folder
        }
    }

    func renameFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        var updated = folders
        updated[index].name = name
        perform {
            try store.saveFolders(updated)
            folders = updated
        }
    }

    /// Sets a folder's color ("#RRGGBBAA") and icon; nil clears them.
    /// Writes `folders.json` once, and only when something changed.
    func setFolderStyle(_ id: UUID, color: String?, icon: LibraryIcon?) {
        guard let index = folders.firstIndex(where: { $0.id == id }),
              folders[index].color != color || folders[index].icon != icon else { return }
        var updated = folders
        updated[index].color = color
        updated[index].icon = icon
        perform {
            try store.saveFolders(updated)
            folders = updated
        }
    }

    /// Deletes a folder. Its notes and subfolders move up to its parent, so
    /// deleting a folder never deletes notes.
    func deleteFolder(_ id: UUID) {
        guard let folder = folder(id) else { return }
        let parent = LibraryLocation.location(of: .folder(folder), folders: folders)
        // What moves up goes on top of the parent's manual order, in its old order.
        let inner = items(in: id, by: .manual).map(\.id)
        // (Duplicate ids, say from a damaged folders.json, keep their first rank.)
        let ranks = Dictionary(zip(inner, arrivalRanks(in: parent, count: inner.count, always: true) ?? []),
                               uniquingKeysWith: { first, _ in first })
        perform {
            for note in notes where note.folderID == id {
                didSave(try store.update(note.id) {
                    $0.folderID = folder.parentID
                    $0.rank = ranks[.note(note.id)]
                }, keepOrder: true)
            }
            var updated = folders.filter { $0.id != id }
            for index in updated.indices where updated[index].parentID == id {
                updated[index].parentID = folder.parentID
                updated[index].rank = ranks[.folder(updated[index].id)]
            }
            try store.saveFolders(updated)
            folders = updated
        }
    }

    /// Moves a folder under another one (or to the top level). Never into
    /// itself or a folder inside it.
    func moveFolder(_ id: UUID, to parent: UUID?) {
        move(notes: [], folders: [id], to: parent)
    }

    // MARK: Notes

    func move(_ noteID: UUID, to folderID: UUID?) {
        move(notes: [noteID], to: folderID)
    }

    /// Moves notes and folders into `destination` (nil: the top level) as one
    /// operation: each moved note is written once, the folder list at most
    /// once, and the list on screen updates once. Folders are never moved
    /// into themselves (the plan's `refused`). Returns what was planned.
    @discardableResult
    func move(notes noteIDs: some Collection<UUID>, folders folderIDs: some Collection<UUID> = [UUID](),
              to destination: UUID?) -> LibraryMove {
        let plan = LibraryMove(notes: notes, folders: folders, movingNotes: noteIDs,
                               movingFolders: folderIDs, to: destination)
        // Moved items go on top of the destination's manual order, folders first.
        let ranks = arrivalRanks(in: destination, count: plan.folders.count + plan.notes.count, always: true) ?? []
        let folderRanks = Dictionary(zip(plan.folders, ranks), uniquingKeysWith: { first, _ in first })
        var saved: [NoteMetadata] = []
        for (id, rank) in zip(plan.notes, ranks.dropFirst(plan.folders.count)) {
            if let meta = perform({ try store.update(id) { $0.folderID = destination; $0.rank = rank } }) { saved.append(meta) }
        }
        didSave(saved, keepOrder: true)
        if !plan.folders.isEmpty {
            var updated = plan.apply(to: folders)
            for index in updated.indices {
                if let rank = folderRanks[updated[index].id] { updated[index].rank = rank }
            }
            perform {
                try store.saveFolders(updated)
                folders = updated
            }
        }
        return plan
    }

    /// Favorites (or unfavorites) several notes, writing only those that change.
    func setFavorite(_ noteIDs: some Collection<UUID>, to isFavorite: Bool) {
        let ids = Set(noteIDs)
        var saved: [NoteMetadata] = []
        for note in notes where ids.contains(note.id) && note.isFavorite != isFavorite {
            if let meta = perform({ try store.update(note.id) { $0.isFavorite = isFavorite } }) { saved.append(meta) }
        }
        didSave(saved, keepOrder: true)
    }

    /// Every tag in use with its note count, by name.
    var tagCounts: [(tag: String, count: Int)] {
        var counts: [String: (name: String, count: Int)] = [:]
        for note in notes {
            for tag in note.tags {
                let key = tag.lowercased()
                counts[key] = (counts[key]?.name ?? tag, (counts[key]?.count ?? 0) + 1)
            }
        }
        return counts.values.map { (tag: $0.name, count: $0.count) }
            .sorted { $0.tag.localizedStandardCompare($1.tag) == .orderedAscending }
    }

    func setTags(_ noteID: UUID, to tags: [String]) {
        let tags = Tags.normalize(tags)
        guard notes.first(where: { $0.id == noteID })?.tags != tags else { return }
        perform { didSave(try store.update(noteID) { $0.tags = tags }, keepOrder: true) }
    }

    func toggleFavorite(_ noteID: UUID) {
        perform { didSave(try store.update(noteID) { $0.isFavorite.toggle() }, keepOrder: true) }
    }

    func create(_ kind: NoteKind, in folderID: UUID? = nil) -> UUID? {
        var note = kind == .document
            ? Note.textDocument(title: defaultTitle(), folderID: folderID)   // 0033
            : Note(title: defaultTitle(), kind: kind, paper: defaultPaper, folderID: folderID)
        note.rank = arrivalRanks(in: folderID, count: 1, always: false)?.first
        return perform {
            try store.save(note, thumbnail: kind == .document ? .replace(DocumentRender.thumbnail(note)) : .keep)
            didSave(note.metadata)
            return note.id
        }
    }

    /// A page note with one blank page of the given size and paper.
    func createPageNote(size: Size, paper: PaperStyle, in folderID: UUID?) -> UUID? {
        var note = Note(title: defaultTitle(), kind: .page, paper: paper, folderID: folderID)
        note.pageSize = size
        note.rank = arrivalRanks(in: folderID, count: 1, always: false)?.first
        return perform {
            try note.setPages([[]], size: size)
            let thumbnail = Thumbnail.png(for: PKDrawing(), paper: paper, pages: note.paperPages)
            try store.save(note, thumbnail: .replace(thumbnail))
            didSave(note.metadata)
            return note.id
        }
    }

    /// Makes a page note from a PDF: one page per PDF page, the PDF copied
    /// into the note's folder.
    /// Imports picked files ([0020](../docs/decisions/0020-import-scope.md)): each PDF and
    /// document becomes a note; images picked together become one note, a page per image.
    /// Returns the last note created.
    func importFiles(_ urls: [URL], in folderID: UUID?) async -> UUID? {
        var last: UUID?
        var images: [URL] = []
        for url in urls {
            switch FileImport.kind(of: url) {
            case .pdf:
                last = importPDF(url, in: folderID) ?? last
            case .image:
                images.append(url)
            case .document:
                last = await importDocument(url, in: folderID) ?? last
            case nil:
                errorMessage = String(localized: "가져올 수 없는 파일입니다: \(url.lastPathComponent)")
            }
        }
        if !images.isEmpty {
            let pictures = FileImport.images(at: images)
            if let data = FileImport.pdf(fromImages: pictures) {
                let title = images.count == 1 ? images[0].deletingPathExtension().lastPathComponent
                                              : String(localized: "이미지 \(pictures.count)장")
                last = importPDF(data: data, title: title, in: folderID) ?? last
            } else {
                errorMessage = String(localized: "이미지를 열 수 없습니다.")
            }
        }
        return last
    }

    /// Converts a Word, PowerPoint, Excel, RTF, text or HTML file to PDF pages and imports it.
    func importDocument(_ url: URL, in folderID: UUID?) async -> UUID? {
        do {
            let data = try await DocumentConverter.pdf(from: url)
            return importPDF(data: data, title: url.deletingPathExtension().lastPathComponent, in: folderID)
        } catch {
            errorMessage = String(localized: "문서를 변환할 수 없습니다: \(error.localizedDescription)")
            return nil
        }
    }

    /// Imports a PDF made in the app (from images or a document).
    func importPDF(data: Data, title: String, in folderID: UUID?) -> UUID? {
        let url = URL.temporaryDirectory.appending(path: "Import-\(UUID().uuidString)").appending(path: "\(title).pdf")
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return importPDF(url, in: folderID)
    }

    func importPDF(_ url: URL, in folderID: UUID?) -> UUID? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let document = CGPDFDocument(url as CFURL), document.numberOfPages > 0 else {
            errorMessage = String(localized: "PDF를 열 수 없습니다.")
            return nil
        }
        var note = Note(title: url.deletingPathExtension().lastPathComponent, kind: .page,
                        paper: PaperStyle(color: .white, pattern: .blank, spacing: .medium), folderID: folderID)
        note.pageSize = PDFPageRenderer.pageSize(for: document)
        note.rank = arrivalRanks(in: folderID, count: 1, always: false)?.first
        note.pdfFile = "document.pdf"
        note.pdfText = PDFPageRenderer.text(of: url)
        let pages = PaperPages(layout: note.pageLayout, count: document.numberOfPages)
        return perform {
            try note.setPages(Array(repeating: [], count: pages.count), size: note.pageLayout.pageSize)
            try store.attach(url, as: "document.pdf", to: note.id)
            let thumbnail = Thumbnail.png(for: PKDrawing(), paper: note.paper, pages: pages,
                                          pdf: store.attachmentURL("document.pdf", of: note.id))
            try store.save(note, thumbnail: .replace(thumbnail))
            didSave(note.metadata)
            return note.id
        }
    }

    func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        perform {
            didSave(try store.update(id) {
                $0.title = title
                $0.updatedAt = .now
            })
        }
    }

    func duplicate(_ id: UUID) {
        guard let original = notes.first(where: { $0.id == id }) else { return }
        let location = LibraryLocation.location(of: .note(original), folders: folders)
        let rank = arrivalRanks(in: location, count: 1, always: false)?.first
        perform {
            var copy = try store.duplicate(id, title: String(localized: "\(original.title) 사본"))
            // On top of a manually ordered folder, like any new note.
            if let rank { copy = try store.update(copy.id) { $0.rank = rank } }
            didSave(copy)
        }
    }

    /// Moves a note to Recently Deleted.
    func delete(_ id: UUID) {
        delete([id])
    }

    /// Moves notes to Recently Deleted, reading the trash back once.
    func delete(_ ids: some Collection<UUID>) {
        var trashed: Set<UUID> = []
        for id in ids where perform({ try store.trash(id) }) != nil { trashed.insert(id) }
        notes.removeAll { trashed.contains($0.id) }
        perform { trash = try store.listTrash() }
    }

    func restoreFromTrash(_ id: UUID) {
        perform {
            try store.restoreFromTrash(id)
            notes = try store.list()
            trash = try store.listTrash()
            // Back on top of its place's manual order, not wherever its old rank falls.
            if let note = notes.first(where: { $0.id == id }), note.rank != nil {
                let location = LibraryLocation.location(of: .note(note), folders: folders)
                let others = LibraryLocation.items(in: location, notes: notes.filter { $0.id != id }, folders: folders)
                let rank = LibraryRank.top(of: others, count: 1, always: false)?.first
                didSave(try store.update(id) { $0.rank = rank }, keepOrder: true)
            }
        }
    }

    func deleteForever(_ id: UUID) {
        perform {
            try store.deleteFromTrash(id)
            trash = try store.listTrash()
        }
    }

    /// Called after any save so the list stays current without re-reading disk.
    /// Organizing a note (moving, favoriting) doesn't count as editing it, so
    /// those keep the stored edit date.
    func didSave(_ meta: NoteMetadata, keepOrder: Bool = false) {
        didSave([meta], keepOrder: keepOrder)
    }

    /// Several saves at once: the list is rebuilt and sorted once.
    func didSave(_ metas: [NoteMetadata], keepOrder: Bool = false) {
        guard !metas.isEmpty else { return }
        var list = notes
        for var meta in metas {
            if let index = list.firstIndex(where: { $0.id == meta.id }) {
                if keepOrder { meta.updatedAt = list[index].updatedAt }
                list[index] = meta
            } else {
                list.append(meta)
            }
        }
        list.sort { $0.updatedAt > $1.updatedAt }
        notes = list
    }

    private func defaultTitle() -> String {
        String(localized: "노트 \(Date.now.formatted(.dateTime.month().day().hour().minute()))")
    }

    @discardableResult
    private func perform<T>(_ work: () throws -> T) -> T? {
        do {
            return try work()
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

enum LibrarySelection: Hashable {
    /// All Notes: the top level of the library, its folders and loose notes.
    case all
    /// Every note, last edited first.
    case recents
    case favorites
    case folder(UUID)
    case tag(String)
    case trash
}

extension LibrarySort {
    var label: String {
        switch self {
        case .updated: String(localized: "수정한 날짜")
        case .created: String(localized: "만든 날짜")
        case .title: String(localized: "이름")
        case .manual: String(localized: "직접 정렬")
        }
    }
}
