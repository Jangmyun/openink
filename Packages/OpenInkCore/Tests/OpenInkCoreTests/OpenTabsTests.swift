import Foundation
import Testing
@testable import OpenInkCore

@Suite struct OpenTabsTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    private func notes(_ tabs: OpenTabs) -> [[UUID]] { tabs.tabs.map(\.notes) }

    @Test func openingAddsTabsAfterTheCurrentOne() {
        var tabs = OpenTabs()
        tabs.open(a)
        tabs.open(b)
        tabs.open(a)
        tabs.open(c)
        #expect(notes(tabs) == [[a], [c], [b]])
        #expect(tabs.left == c && tabs.right == nil)
    }

    @Test func splitJoinsTwoNotesInOneTab() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c)
        tabs.open(a)
        tabs.split(with: c)
        #expect(notes(tabs) == [[a, c], [b]])
        #expect(tabs.left == a && tabs.right == c && tabs.focused == c)
        // Another tab shows its note alone; back to the pair shows both.
        tabs.open(b)
        #expect(tabs.left == b && tabs.right == nil)
        tabs.open(c)
        #expect(tabs.left == a && tabs.right == c && tabs.focused == c)
        // A note is never in both panes.
        tabs.split(with: c)
        #expect(notes(tabs) == [[a, c], [b]])
    }

    @Test func splittingASplitTabReplacesTheOtherPane() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c)
        tabs.open(a)
        tabs.split(with: b)       // [a, b], focus b
        tabs.focus(a)
        tabs.split(with: c)       // b leaves for its own tab
        #expect(notes(tabs) == [[a, c], [b]])
    }

    @Test func splitWithNeighborAndUnsplit() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b)
        tabs.open(a)
        tabs.splitWithNeighbor()
        #expect(notes(tabs) == [[a, b]])
        tabs.focus(a)
        tabs.unsplit()
        #expect(notes(tabs) == [[a], [b]] && tabs.left == a)
    }

    @Test func swapAndRatio() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b)
        tabs.split(with: a)       // focused b, split with a → [b, a]
        tabs.setRatio(0.9)
        #expect(tabs.current?.ratio == 1 - OpenTabs.minimumRatio)
        tabs.swapPanes()
        #expect(tabs.current?.notes == [a, b])
        #expect(abs((tabs.current?.ratio ?? 0) - OpenTabs.minimumRatio) < 0.0001)
    }

    @Test func closing() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c)
        tabs.split(with: b)       // [[a], [c, b]]
        tabs.close(b)
        #expect(notes(tabs) == [[a], [c]] && tabs.left == c && tabs.right == nil)
        tabs.close(c)
        #expect(notes(tabs) == [[a]] && tabs.left == a)
        tabs.close(a)
        #expect(tabs.isEmpty && tabs.left == nil)
    }

    @Test func closeOthersAndMove() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c); tabs.open(d)
        tabs.move(from: 3, to: 0)
        #expect(notes(tabs) == [[d], [a], [b], [c]] && tabs.left == d)
        tabs.closeOthers(than: b)
        #expect(notes(tabs) == [[b]] && tabs.left == b)
    }

    @Test func deletedNotesLeave() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b)
        tabs.split(with: a)
        tabs.keep(only: [a])
        #expect(notes(tabs) == [[a]] && tabs.left == a)
    }

    @Test func restoresWhatWasOpen() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c)
        tabs.split(with: a)
        tabs.setRatio(0.4)
        #expect(OpenTabs.restored(tabs.stored, existing: [a, b, c]) == tabs)
        let partial = OpenTabs.restored(tabs.stored, existing: [b, c])
        #expect(notes(partial) == [[b], [c]] && partial.left != nil)
        #expect(OpenTabs.restored("nonsense", existing: [a]).isEmpty)
    }
}
