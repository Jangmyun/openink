import Foundation
import Observation
import OpenInkCore

/// The list of notes shown on the library screen. Owns the store.
@Observable @MainActor
final class Library {
    let store: NoteStore
    private(set) var notes: [NoteMetadata] = []
    var errorMessage: String?

    /// Paper used for new notes. Persisted in user defaults.
    var defaultPaper: PaperStyle {
        didSet {
            if let data = try? JSONEncoder().encode(defaultPaper) {
                UserDefaults.standard.set(data, forKey: Self.defaultPaperKey)
            }
        }
    }

    private static let defaultPaperKey = "defaultPaper"

    init(store: NoteStore) {
        self.store = store
        self.defaultPaper = UserDefaults.standard.data(forKey: Self.defaultPaperKey)
            .flatMap { try? JSONDecoder().decode(PaperStyle.self, from: $0) } ?? .default
        reload()
    }

    static func live() -> Library {
        let documents = URL.documentsDirectory.appending(path: "Notes", directoryHint: .isDirectory)
        do {
            return Library(store: try NoteStore(directory: documents))
        } catch {
            fatalError("Cannot create notes folder at \(documents.path()): \(error)")
        }
    }

    func reload() {
        perform { notes = try store.list() }
    }

    func create(_ kind: NoteKind) -> UUID? {
        let note = Note(title: defaultTitle(), kind: kind, paper: defaultPaper)
        return perform {
            try store.save(note)
            didSave(note.metadata)
            return note.id
        }
    }

    func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        perform {
            var note = try store.load(id)
            note.title = title
            note.updatedAt = .now
            try store.save(note)
            didSave(note.metadata)
        }
    }

    func duplicate(_ id: UUID) {
        guard let original = notes.first(where: { $0.id == id }) else { return }
        perform { didSave(try store.duplicate(id, title: "\(original.title) 사본")) }
    }

    func delete(_ id: UUID) {
        perform {
            try store.delete(id)
            notes.removeAll { $0.id == id }
        }
    }

    /// Called after any save so the list stays current without re-reading disk.
    func didSave(_ meta: NoteMetadata) {
        notes.removeAll { $0.id == meta.id }
        notes.append(meta)
        notes.sort { $0.updatedAt > $1.updatedAt }
    }

    private func defaultTitle() -> String {
        "노트 \(Date.now.formatted(.dateTime.month().day().hour().minute()))"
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
