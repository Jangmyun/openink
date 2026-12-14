import Foundation
import OpenInkCore

/// At launch, finds recording parts left pending (decision 0031) that no
/// editor will pick up: their note was deleted or trashed, or it hasn't been
/// opened for a day. A part whose note exists is attached to it through
/// `NoteStore`, without an editor; a part whose note is gone becomes a new
/// note, "복구된 녹음 <date>". A pending part is only removed once a saved
/// note on disk lists it.
@MainActor
enum PendingRecovery {
    /// A part waits this long for its note to be opened before the sweep attaches it.
    static let maxAge: TimeInterval = 86_400
    /// A part attached by the sweep is kept this long, then removed if its note still lists it.
    static let keepAfterAttaching: TimeInterval = 3_600

    struct Outcome: Sendable {
        var attached: [UUID] = []
        var newNotes: [UUID] = []
        var removed: [UUID] = []
        var failed: [UUID] = []
    }

    private static var swept = false

    /// Once per launch, after the library has loaded.
    static func sweepOnce(_ library: Library) {
        guard !swept else { return }
        swept = true
        #if DEBUG
        // The orphan check runs its own sweeps.
        if ProcessInfo.processInfo.arguments.contains("-debugAudioOrphans") { return }
        // `audioRecover` checks the editor's recovery of what a terminated run left.
        if DebugLaunch.ui == "audioRecover" { return }
        #endif
        Task { await sweep(library) }
    }

    @discardableResult
    static func sweep(_ library: Library, now: Date = Date()) async -> Outcome {
        var outcome = Outcome()
        let store = library.store
        for pending in PendingRecordings.all()
        where !PendingRecordings.claimed.contains(pending.id) && !PendingRecordings.recording.contains(pending.id) {
            let noteExists = library.notes.contains { $0.id == pending.noteID }
            // An open editor adds its note's parts itself.
            if library.openNotes.contains(pending.noteID) { continue }
            if noteExists {
                if let attachedAt = pending.attachedAt {
                    let id = pending.noteID
                    let listed = await Task.detached { (try? store.load(id))?.recordings.contains { $0.id == pending.id } ?? false }.value
                    if listed {
                        if now.timeIntervalSince(attachedAt) >= keepAfterAttaching {
                            PendingRecordings.remove(pending.id)
                            outcome.removed.append(pending.id)
                        }
                        continue
                    }
                } else if now.timeIntervalSince(pending.start) < maxAge {
                    continue
                }
                if await attach(pending, library: library, now: now) {
                    outcome.attached.append(pending.id)
                } else {
                    outcome.failed.append(pending.id)
                }
            } else if await listedInTrash(pending, store: store) {
                // Its note is in Recently Deleted and already lists it: the
                // recording goes (or comes back) with the note, not as a copy.
                PendingRecordings.remove(pending.id)
                outcome.removed.append(pending.id)
            } else if let note = await newNote(for: pending, library: library) {
                outcome.newNotes.append(note)
            } else {
                outcome.failed.append(pending.id)
            }
        }
        return outcome
    }

    /// Whether the part's note is in the trash and lists it.
    private static func listedInTrash(_ pending: PendingRecording, store: NoteStore) async -> Bool {
        let id = pending.noteID
        return await Task.detached { (try? store.loadTrashed(id))?.recordings.contains { $0.id == pending.id } ?? false }.value
    }

    /// Encodes a part into a temporary m4a; nil when it can't be read.
    private static func encode(_ pending: PendingRecording) async -> (url: URL, duration: TimeInterval)? {
        let caf = PendingRecordings.audioURL(pending.id)
        let m4a = URL.temporaryDirectory.appending(path: "recovered-" + Recording.fileNames(for: pending.id).audio)
        guard let duration = await Task.detached(operation: { try? PendingRecordings.encode(caf, to: m4a) }).value else { return nil }
        return (m4a, duration)
    }

    /// Adds the part to its existing note on disk and marks it attached.
    private static func attach(_ pending: PendingRecording, library: Library, now: Date) async -> Bool {
        PendingRecordings.claimed.insert(pending.id)
        defer { PendingRecordings.claimed.remove(pending.id) }
        guard let audio = await encode(pending) else { return false }
        defer { try? FileManager.default.removeItem(at: audio.url) }
        // Opened while encoding: leave it to that editor.
        guard !library.openNotes.contains(pending.noteID) else { return false }
        let store = library.store
        let recording = Recording(id: pending.id, file: Recording.fileNames(for: pending.id).audio, start: pending.start, duration: audio.duration)
        let saved = await Task.detached { () -> NoteMetadata? in
            do {
                try store.attach(audio.url, as: recording.file, to: pending.noteID)
                let meta = try store.update(pending.noteID) { note in
                    guard !note.recordings.contains(where: { $0.id == recording.id }) else { return }
                    note.recordings.append(recording)
                    note.recordings.sort { $0.start < $1.start }
                }
                let listed = try store.load(pending.noteID).recordings.contains { $0.id == recording.id }
                return listed ? meta : nil
            } catch {
                return nil
            }
        }.value
        guard let saved else { return false }
        library.didSave(saved, keepOrder: true)
        var marked = pending
        marked.attachedAt = now
        _ = try? PendingRecordings.begin(marked)
        return true
    }

    /// Makes a new note holding the part (its own note was deleted or trashed).
    private static func newNote(for pending: PendingRecording, library: Library) async -> UUID? {
        PendingRecordings.claimed.insert(pending.id)
        defer { PendingRecordings.claimed.remove(pending.id) }
        guard let audio = await encode(pending) else { return nil }
        defer { try? FileManager.default.removeItem(at: audio.url) }
        let date = pending.start.formatted(date: .abbreviated, time: .shortened)
        var note = Note(title: String(localized: "복구된 녹음 \(date)"), kind: .infinite, paper: library.defaultPaper)
        note.recordings = [Recording(id: pending.id, file: Recording.fileNames(for: pending.id).audio,
                                     start: pending.start, duration: audio.duration)]
        let store = library.store
        let made = note
        let saved = await Task.detached { () -> NoteMetadata? in
            do {
                try store.attach(audio.url, as: made.recordings[0].file, to: made.id)
                try store.save(made)
                return try store.load(made.id).recordings == made.recordings ? made.metadata : nil
            } catch {
                return nil
            }
        }.value
        guard let saved else { return nil }
        library.didSave(saved)
        PendingRecordings.remove(pending.id)
        return saved.id
    }
}
