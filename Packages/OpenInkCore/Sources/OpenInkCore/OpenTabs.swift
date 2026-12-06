import Foundation

/// The notes open in a window as tabs, and which one or two are on screen.
public struct OpenTabs: Equatable, Sendable {
    public private(set) var tabs: [UUID] = []
    /// The note in the main (left) pane.
    public private(set) var left: UUID?
    /// The note beside it, or nil when one note fills the window.
    public private(set) var right: UUID?

    public var isEmpty: Bool { tabs.isEmpty }

    public init() {}

    /// Shows `id` in the main pane, adding a tab if needed. A note shown on
    /// the right moves to the left (one note can't be open twice).
    public mutating func open(_ id: UUID) {
        if !tabs.contains(id) { tabs.append(id) }
        if right == id { right = left == id ? nil : left }
        left = id
        if right == left { right = nil }
    }

    /// Shows `id` beside the main note.
    public mutating func showBeside(_ id: UUID) {
        guard id != left else { return }
        if !tabs.contains(id) { tabs.append(id) }
        right = id
    }

    /// Side by side with the next tab, or back to one note.
    public mutating func toggleSplit() {
        if right != nil {
            right = nil
        } else if let other = tabs.first(where: { $0 != left }) {
            right = other
        }
    }

    public mutating func closeSplit() { right = nil }

    public mutating func close(_ id: UUID) {
        guard let index = tabs.firstIndex(of: id) else { return }
        tabs.remove(at: index)
        if right == id { right = nil }
        if left == id {
            // The note beside it takes its place, else the neighboring tab.
            left = right ?? (tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)])
            if right == left { right = nil }
        }
    }

    public mutating func closeOthers(than id: UUID) {
        tabs = tabs.filter { $0 == id }
        left = id
        right = nil
    }

    /// Drops tabs whose notes are gone.
    public mutating func keep(only existing: Set<UUID>) {
        for id in tabs where !existing.contains(id) { close(id) }
    }

    // MARK: Restoring

    /// "left,right|tab,tab,…" for scene storage.
    public var stored: String {
        [left?.uuidString ?? "", right?.uuidString ?? ""].joined(separator: ",") + "|" + tabs.map(\.uuidString).joined(separator: ",")
    }

    public mutating func restore(_ stored: String, existing: Set<UUID>) {
        let parts = stored.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return }
        tabs = parts[1].split(separator: ",").compactMap { UUID(uuidString: String($0)) }.filter(existing.contains)
        let shown = parts[0].split(separator: ",", omittingEmptySubsequences: false).map { UUID(uuidString: String($0)) }
        left = shown.first.flatMap { $0 }.flatMap { tabs.contains($0) ? $0 : nil } ?? tabs.first
        right = shown.count > 1 ? shown[1].flatMap { tabs.contains($0) && $0 != left ? $0 : nil } : nil
    }
}
