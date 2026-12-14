import Foundation

extension NoteMerge {
    /// The note an open editor is about to save, with the library's changes
    /// kept: a field the library changed on disk since the editor last read
    /// or wrote the note (`base`) and the editor didn't change is taken from
    /// `disk`. Covers what the library edits while a note is open in
    /// another window: title, folder, favorite, manual rank (0030) and tags.
    public static func keepingLibraryChanges(_ note: Note, base: NoteMetadata, disk: NoteMetadata) -> Note {
        var note = note
        func take<T: Equatable>(_ path: WritableKeyPath<Note, T>, _ field: KeyPath<NoteMetadata, T>) {
            if disk[keyPath: field] != base[keyPath: field], note[keyPath: path] == base[keyPath: field] {
                note[keyPath: path] = disk[keyPath: field]
            }
        }
        take(\.title, \.title)
        take(\.folderID, \.folderID)
        take(\.isFavorite, \.isFavorite)
        take(\.rank, \.rank)
        take(\.tags, \.tags)
        return note
    }
}

/// Merges two versions of a note that were edited apart (two devices, or a
/// file conflict), block by block (decision 0016). `base` is the version
/// both started from, when known.
///
/// - A block changed on one side only takes that side.
/// - Ink blocks changed on both sides keep every stroke either side drew;
///   a stroke disappears only if it was in `base` and one side erased it.
/// - Other blocks changed on both sides take the newer note's version and
///   keep the other as a copy beside it, so no typing is lost.
/// - A block deleted on one side and changed on the other is kept.
/// - Note fields (title, tags, …) follow the same one-side-changed rule;
///   when both changed, the newer note wins.
public enum NoteMerge {
    public struct Result: Sendable {
        public var note: Note
        /// Blocks that both sides changed and that couldn't be combined (a copy was kept).
        public var conflicts: Int
    }

    public static func merge(base: Note?, local: Note, remote: Note) -> Result {
        let localIsNewer = local.updatedAt >= remote.updatedAt
        func pick<T: Equatable>(_ path: KeyPath<Note, T>) -> T {
            let l = local[keyPath: path], r = remote[keyPath: path]
            if l == r { return l }
            if let base {
                if base[keyPath: path] == l { return r }
                if base[keyPath: path] == r { return l }
            }
            return localIsNewer ? l : r
        }

        var note = local
        note.title = pick(\.title)
        note.paper = pick(\.paper)
        note.folderID = pick(\.folderID)
        note.isFavorite = pick(\.isFavorite)
        note.rank = pick(\.rank)
        note.pageSize = pick(\.pageSize)
        note.pdfFile = pick(\.pdfFile)
        note.pdfText = pick(\.pdfText)
        note.pdfPages = pick(\.pdfPages)
        note.bookmarks = Array(Set(local.bookmarks).union(remote.bookmarks)).sorted()
        note.tags = Tags.normalize(local.tags + remote.tags)
        note.recordings = mergeRecordings(base: base?.recordings, local: local.recordings, remote: remote.recordings)
        // Recordings are a union, so their searchable text is too (one line
        // per recording); an editor rebuilds it from the transcripts on open.
        note.transcriptText = mergeLines(local.transcriptText, remote.transcriptText)
        // Recognized text is recomputed from the merged ink.
        note.recognizedText = local.recognizedText == remote.recognizedText ? local.recognizedText : nil
        note.recognizedPages = local.recognizedPages == remote.recognizedPages ? local.recognizedPages : nil
        note.updatedAt = max(local.updatedAt, remote.updatedAt)

        var blocks: [BlockID: Block] = [:]
        var copies: [(of: BlockID, block: Block)] = []
        var conflicts = 0
        let ids = Set(local.blocks.keys).union(remote.blocks.keys)
        for id in ids {
            let b = base?.blocks[id], l = local.blocks[id], r = remote.blocks[id]
            switch (l, r) {
            case let (l?, r?) where l == r:
                blocks[id] = l
            case let (l, r) where base != nil && l == b:
                if let r { blocks[id] = r }                 // only remote changed (or deleted)
            case let (l, r) where base != nil && r == b:
                if let l { blocks[id] = l }                 // only local changed (or deleted)
            case let (l?, nil):
                blocks[id] = l                             // deleted there, changed here: keep
            case let (nil, r?):
                blocks[id] = r
            case let (l?, r?):
                // Changed on both sides.
                if case .ink(let li) = l.content, case .ink(let ri) = r.content, l.placement == r.placement {
                    var merged = localIsNewer ? l : r
                    var baseStrokes: [InkStroke] = []
                    if let b, case .ink(let bi) = b.content, b.placement == l.placement { baseStrokes = bi.strokes }
                    merged.content = .ink(InkContent(strokes: mergeStrokes(base: baseStrokes, local: li.strokes, remote: ri.strokes)))
                    merged.children = mergeChildren(l.children, r.children)
                    blocks[id] = merged
                } else {
                    var winner = localIsNewer ? l : r
                    let loser = localIsNewer ? r : l
                    winner.children = mergeChildren(l.children, r.children)
                    blocks[id] = winner
                    if id != local.rootID, isCopyable(loser.content), loser.content != winner.content {
                        let copy = Block(parent: loser.parent, placement: offset(loser.placement), content: loser.content)
                        copies.append((id, copy))
                        conflicts += 1
                    }
                }
            case (nil, nil):
                break
            }
        }
        for (_, copy) in copies { blocks[copy.id] = copy }

        // Children lists: each parent keeps the merged order, without missing
        // blocks, plus any block whose parent lost track of it.
        for id in blocks.keys {
            guard var block = blocks[id] else { continue }
            block.children = block.children.filter { blocks[$0] != nil }
            blocks[id] = block
        }
        for (id, block) in blocks where id != note.rootID {
            let parent = block.parent.flatMap { blocks[$0] != nil ? $0 : nil } ?? note.rootID
            if blocks[id]?.parent != parent { blocks[id]?.parent = parent }
            if blocks[parent]?.children.contains(id) == false { blocks[parent]?.children.append(id) }
        }
        // Deterministic order for blocks appended above.
        for (of, copy) in copies {
            guard let parent = copy.parent, var children = blocks[parent]?.children,
                  let at = children.firstIndex(of: of), let now = children.firstIndex(of: copy.id) else { continue }
            children.remove(at: now)
            children.insert(copy.id, at: min(at + 1, children.endIndex))
            blocks[parent]?.children = children
        }
        note.blocks = blocks
        return Result(note: note, conflicts: conflicts)
    }

    /// Strokes drawn on either side, in order; a stroke from `base` stays only if both sides kept it.
    static func mergeStrokes(base: [InkStroke], local: [InkStroke], remote: [InkStroke]) -> [InkStroke] {
        let baseSet = Set(base)
        let localSet = Set(local), remoteSet = Set(remote)
        var result = local.filter { !baseSet.contains($0) || remoteSet.contains($0) }
        var seen = Set(result)
        for stroke in remote where !seen.contains(stroke) && (!baseSet.contains(stroke) || localSet.contains(stroke)) {
            result.append(stroke)
            seen.insert(stroke)
        }
        return result
    }

    /// Local order, with each child only remote has inserted right after the
    /// child that precedes it on the remote side (at the start when it has none),
    /// so a paragraph added on another device lands where it was typed (0033).
    static func mergeChildren(_ local: [BlockID], _ remote: [BlockID]) -> [BlockID] {
        var result = local
        var known = Set(local)
        for (index, id) in remote.enumerated() where !known.contains(id) {
            let previous = remote[..<index].last { known.contains($0) }
            let at = previous.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(id, at: at)
            known.insert(id)
        }
        return result
    }

    private static func isCopyable(_ content: BlockContent) -> Bool {
        switch content {
        case .textBox, .image, .text, .textBlock, .sketch, .table, .math, .graph, .chart, .diagram, .sticky, .tape, .stamp: true
        case .ink, .frame, .unknown: false
        }
    }

    /// Copies sit a little apart from the original so both are visible.
    private static func offset(_ placement: Placement) -> Placement {
        switch placement {
        case .canvas(let p): .canvas(origin: Point(x: p.x + 24, y: p.y + 24))
        case .page(let index, let p): .page(index: index, origin: Point(x: p.x + 24, y: p.y + 24))
        case .flow: .flow
        }
    }
}

extension NoteMerge {
    /// Recordings of either side, by id (0031). One in `base` that a side
    /// no longer has was deleted there and stays deleted. A recording both
    /// sides changed (a transcript added on one) takes the local version,
    /// unless only the remote one has a transcript.
    static func mergeLines(_ a: String?, _ b: String?) -> String? {
        guard a != b else { return a }
        var seen: Set<Substring> = []
        let lines = ((a ?? "") + "\n" + (b ?? "")).split(separator: "\n").filter { !$0.isEmpty && seen.insert($0).inserted }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func mergeRecordings(base: [Recording]?, local: [Recording], remote: [Recording]) -> [Recording] {
        let baseIDs = Set(base?.map(\.id) ?? [])
        let localIDs = Set(local.map(\.id)), remoteIDs = Set(remote.map(\.id))
        var result: [Recording] = []
        for recording in local where !(baseIDs.contains(recording.id) && !remoteIDs.contains(recording.id)) {
            if recording.transcriptFile == nil, let other = remote.first(where: { $0.id == recording.id }), other.transcriptFile != nil {
                result.append(other)
            } else {
                result.append(recording)
            }
        }
        for recording in remote where !localIDs.contains(recording.id) && !baseIDs.contains(recording.id) {
            result.append(recording)
        }
        return result.sorted { $0.start < $1.start }
    }
}
