import Foundation
import OpenInkCore

extension Notification.Name {
    /// Files in the iCloud library changed (downloaded from another device or merged).
    static let openInkSyncedFilesChanged = Notification.Name("OpenInkSyncedFilesChanged")
}

/// Watches the iCloud library: downloads what other devices wrote, merges
/// conflicting versions of a note block by block, and tells the library
/// and open notes to refresh (decision 0016).
@MainActor
final class CloudSync {
    private let store: NoteStore
    private let onChange: @MainActor () -> Void
    private let query = NSMetadataQuery()
    private var observers: [NSObjectProtocol] = []
    private var pendingRefresh: Task<Void, Never>?
    /// Modification dates seen last time, to report only real changes.
    private var seen: [URL: Date] = [:]

    init(store: NoteStore, onChange: @escaping @MainActor () -> Void) {
        self.store = store
        self.onChange = onChange
    }

    func start() {
        query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSPredicate(format: "%K BEGINSWITH %@", NSMetadataItemPathKey, store.directory.path(percentEncoded: false))
        let center = NotificationCenter.default
        for name in [NSNotification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(center.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.process() }
            })
        }
        query.start()
    }

    private func process() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        var changed = false
        var conflicts: [URL] = []
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            if status != NSMetadataUbiquitousItemDownloadingStatusCurrent {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                continue
            }
            if (item.value(forAttribute: NSMetadataUbiquitousItemHasUnresolvedConflictsKey) as? Bool) == true {
                conflicts.append(url)
            }
            let date = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date ?? .distantPast
            if seen[url] != date {
                seen[url] = date
                changed = true
            }
        }
        if !conflicts.isEmpty {
            let store = store
            let urls = conflicts
            Task {
                await Task.detached(priority: .utility) {
                    for url in urls { CloudConflicts.resolve(url, store: store) }
                }.value
                self.scheduleRefresh()
            }
        }
        if changed { scheduleRefresh() }
    }

    /// Several files of one note arrive together; refresh once after they settle.
    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.onChange()
            NotificationCenter.default.post(name: .openInkSyncedFilesChanged, object: nil)
        }
    }
}

/// Resolves iCloud file conflicts without losing work.
enum CloudConflicts {
    nonisolated static func resolve(_ url: URL, store: NoteStore) {
        guard let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !versions.isEmpty else { return }
        let decoder = JSONDecoder()
        switch url.lastPathComponent {
        case "note.json":
            // Merge every version into the current one, block by block.
            guard var merged = try? decoder.decode(Note.self, from: Data(contentsOf: url)) else { return }
            for version in versions {
                guard let other = try? decoder.decode(Note.self, from: Data(contentsOf: version.url)) else { continue }
                merged = NoteMerge.merge(base: nil, local: merged, remote: other).note
            }
            do {
                try store.save(merged)
            } catch {
                print("[OpenInk] iCloud: saving merged note failed: \(error)")
                return
            }
            print("[OpenInk] iCloud: merged \(versions.count) conflicting versions of '\(merged.title)'")
        case "meta.json":
            // Rebuilt from the note body.
            let id = UUID(uuidString: url.deletingLastPathComponent().deletingPathExtension().lastPathComponent)
            if let id, let note = try? store.load(id) { try? store.saveMetadata(of: note) }
        case "folders.json":
            // Every folder either device made.
            var folders = (try? decoder.decode([Folder].self, from: Data(contentsOf: url))) ?? []
            for version in versions {
                let other = (try? decoder.decode([Folder].self, from: Data(contentsOf: version.url))) ?? []
                let known = Set(folders.map(\.id))
                folders += other.filter { !known.contains($0.id) }
            }
            try? store.saveFolders(folders)
        default:
            // Thumbnails and attachments: the current version stays.
            break
        }
        for version in versions { version.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }
}
