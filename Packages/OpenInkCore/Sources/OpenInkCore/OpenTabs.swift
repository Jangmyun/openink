import Foundation

/// The notes open in a window, as tabs, the way a browser's split view works:
/// a tab holds one note, or two shown side by side (a split tab, shown as a
/// joined pair in the tab strip). Selecting a split tab shows both notes;
/// selecting any other tab shows that note alone. One note is in one tab only,
/// since two editors on one note would overwrite each other's saves.
public struct OpenTabs: Equatable, Codable, Sendable {
    public struct Tab: Equatable, Codable, Sendable {
        /// One note, or two side by side (left, right).
        public internal(set) var notes: [UUID]
        /// The left pane's share of the width, for a split tab.
        public internal(set) var ratio: Double = 0.5

        public var isSplit: Bool { notes.count == 2 }
    }

    public private(set) var tabs: [Tab] = []
    /// Index of the tab on screen.
    public private(set) var selected: Int?
    /// In a split tab, the pane being worked in (0 left, 1 right).
    public private(set) var focus = 0

    public static let minimumRatio = 0.25

    public init() {}

    public var isEmpty: Bool { tabs.isEmpty }
    public var current: Tab? { selected.map { tabs[$0] } }
    /// The note in the left (or only) pane.
    public var left: UUID? { current?.notes.first }
    /// The note in the right pane of a split tab.
    public var right: UUID? { current?.isSplit == true ? current?.notes[1] : nil }
    /// The note being worked in.
    public var focused: UUID? { current.map { $0.notes[min(focus, $0.notes.count - 1)] } }
    public var notes: [UUID] { tabs.flatMap(\.notes) }

    private func index(of id: UUID) -> Int? { tabs.firstIndex { $0.notes.contains(id) } }

    /// Shows `id`: its tab (focusing its pane), or a new tab after the current one.
    public mutating func open(_ id: UUID) {
        if let i = index(of: id) {
            selected = i
            focus = tabs[i].notes.firstIndex(of: id) ?? 0
            return
        }
        let at = selected.map { $0 + 1 } ?? tabs.endIndex
        tabs.insert(Tab(notes: [id]), at: at)
        selected = at
        focus = 0
    }

    /// Shows `id` side by side with the note being worked in. A note from
    /// another tab moves into this one; a split tab's other note gets its own tab.
    public mutating func split(with id: UUID) {
        guard let s = selected, let main = focused, main != id else { return }
        var at = s
        if let i = index(of: id) {
            if tabs[i].isSplit {
                tabs[i].notes.removeAll { $0 == id }
            } else {
                tabs.remove(at: i)
                if i < at { at -= 1 }
            }
        }
        if tabs[at].isSplit {
            // The pane not being worked in leaves for a tab of its own.
            let other = tabs[at].notes.first { $0 != main }!
            tabs.insert(Tab(notes: [other]), at: at + 1)
        }
        tabs[at].notes = [main, id]
        tabs[at].ratio = 0.5
        selected = at
        focus = 1
    }

    /// Splits with the next tab's note (or the previous one's), for a quick side by side.
    public mutating func splitWithNeighbor() {
        guard let s = selected, !tabs[s].isSplit else { return }
        let neighbor = s + 1 < tabs.count ? s + 1 : s - 1
        guard tabs.indices.contains(neighbor) else { return }
        split(with: tabs[neighbor].notes[0])
    }

    /// Ends the side by side: the two notes become tabs next to each other.
    public mutating func unsplit() {
        guard let s = selected, tabs[s].isSplit else { return }
        let notes = tabs[s].notes
        let keep = notes[min(focus, 1)]
        tabs[s] = Tab(notes: [notes[0]])
        tabs.insert(Tab(notes: [notes[1]]), at: s + 1)
        selected = keep == notes[0] ? s : s + 1
        focus = 0
    }

    public mutating func swapPanes() {
        guard let s = selected, tabs[s].isSplit else { return }
        tabs[s].notes.reverse()
        tabs[s].ratio = 1 - tabs[s].ratio
        focus = 1 - focus
    }

    public mutating func focus(_ id: UUID) {
        guard let i = index(of: id), i == selected else { return open(id) }
        focus = tabs[i].notes.firstIndex(of: id) ?? 0
    }

    public mutating func setRatio(_ ratio: Double) {
        guard let s = selected, tabs[s].isSplit else { return }
        tabs[s].ratio = min(max(ratio, Self.minimumRatio), 1 - Self.minimumRatio)
    }

    /// Closes the note: a split tab keeps the other note; otherwise the tab goes
    /// and the one after it (or before) is shown.
    public mutating func close(_ id: UUID) {
        guard let i = index(of: id) else { return }
        if tabs[i].isSplit {
            tabs[i].notes.removeAll { $0 == id }
            if selected == i { focus = 0 }
            return
        }
        tabs.remove(at: i)
        guard let s = selected else { return }
        if tabs.isEmpty {
            selected = nil
        } else if s == i {
            selected = min(i, tabs.count - 1)
            focus = 0
        } else if s > i {
            selected = s - 1
        }
    }

    /// Keeps only the tab holding `id`.
    public mutating func closeOthers(than id: UUID) {
        guard let i = index(of: id) else { return }
        tabs = [tabs[i]]
        selected = 0
        focus = tabs[0].notes.firstIndex(of: id) ?? 0
    }

    /// Moves the tab at `from` to `to`, keeping the same tab on screen.
    public mutating func move(from: Int, to: Int) {
        guard tabs.indices.contains(from), from != to else { return }
        let current = selected.map { tabs[$0] }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: min(max(to, 0), tabs.count))
        if let current { selected = tabs.firstIndex(of: current) }
    }

    /// Drops notes that are gone.
    public mutating func keep(only existing: Set<UUID>) {
        for id in notes where !existing.contains(id) { close(id) }
    }

    // MARK: Restoring

    /// A text form for scene storage.
    public var stored: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// Reads `stored`, leaving out notes that no longer exist.
    public static func restored(_ stored: String, existing: Set<UUID>) -> OpenTabs {
        guard var tabs = try? JSONDecoder().decode(OpenTabs.self, from: Data(stored.utf8)) else { return OpenTabs() }
        tabs.tabs = tabs.tabs.filter { !$0.notes.isEmpty && $0.notes.count <= 2 }
        if let s = tabs.selected, !tabs.tabs.indices.contains(s) { tabs.selected = tabs.tabs.isEmpty ? nil : 0 }
        if tabs.selected == nil, !tabs.tabs.isEmpty { tabs.selected = 0 }
        tabs.focus = min(max(tabs.focus, 0), 1)
        tabs.keep(only: existing)
        return tabs
    }
}
