import Foundation
import OpenInkCore

/// Where the library lives: the app's iCloud Drive container when the
/// device is signed in to iCloud, otherwise the app's own Documents folder
/// (decision 0016).
enum CloudStorage {
    static let containerID = "iCloud.io.github.jangmyun.openink"

    struct Location {
        let notes: URL
        let isCloud: Bool
    }

    nonisolated static var localNotes: URL { URL.documentsDirectory.appending(path: "Notes", directoryHint: .isDirectory) }

    /// Resolves the notes folder. Moves notes kept on this device into
    /// iCloud the first time, leaving the local folder as a backup.
    nonisolated static func resolve() -> Location {
        guard FileManager.default.ubiquityIdentityToken != nil,
              let container = FileManager.default.url(forUbiquityContainerIdentifier: containerID) else {
            return Location(notes: localNotes, isCloud: false)
        }
        let notes = container.appending(path: "Notes", directoryHint: .isDirectory)
        migrateLocalNotes(into: notes)
        return Location(notes: notes, isCloud: true)
    }

    /// Copies notes that exist only on this device into iCloud (existing
    /// notes there are never overwritten), then renames the local folder to
    /// "Notes before iCloud" so nothing is deleted.
    nonisolated private static func migrateLocalNotes(into cloud: URL) {
        let manager = FileManager.default
        let local = localNotes
        guard manager.fileExists(atPath: local.path(percentEncoded: false)) else { return }
        do {
            let store = try NoteStore(directory: cloud, coordinated: true)
            let added = try store.restore(from: local)
            let trashed = try store.restoreTrash(from: local)
            var backup = URL.documentsDirectory.appending(path: "Notes before iCloud", directoryHint: .isDirectory)
            if manager.fileExists(atPath: backup.path(percentEncoded: false)) {
                backup = URL.documentsDirectory.appending(path: "Notes before iCloud \(Int(Date.now.timeIntervalSince1970))", directoryHint: .isDirectory)
            }
            try manager.moveItem(at: local, to: backup)
            print("[OpenInk] iCloud: moved \(added) notes and \(trashed) deleted notes; local copy kept in \(backup.lastPathComponent)")
        } catch {
            // Leave the local folder in place; the next launch tries again.
            print("[OpenInk] iCloud: moving local notes failed: \(error)")
        }
    }
}
