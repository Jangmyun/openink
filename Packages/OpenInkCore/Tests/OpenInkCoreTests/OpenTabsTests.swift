import Foundation
import Testing
@testable import OpenInkCore

@Suite struct OpenTabsTests {
    let a = UUID(), b = UUID(), c = UUID()

    @Test func openingAddsAndSelectsTabs() {
        var tabs = OpenTabs()
        tabs.open(a)
        tabs.open(b)
        tabs.open(a)
        #expect(tabs.tabs == [a, b])
        #expect(tabs.left == a)
        #expect(tabs.right == nil)
    }

    @Test func sideBySideNeverShowsOneNoteTwice() {
        var tabs = OpenTabs()
        tabs.open(a)
        tabs.showBeside(a)
        #expect(tabs.right == nil)
        tabs.showBeside(b)
        #expect(tabs.tabs == [a, b] && tabs.left == a && tabs.right == b)
        // Selecting the right note swaps the panes.
        tabs.open(b)
        #expect(tabs.left == b && tabs.right == a)
    }

    @Test func toggleSplitPicksAnotherTab() {
        var tabs = OpenTabs()
        tabs.open(a)
        tabs.toggleSplit()
        #expect(tabs.right == nil)
        tabs.open(b)
        tabs.toggleSplit()
        #expect(tabs.left == b && tabs.right == a)
        tabs.toggleSplit()
        #expect(tabs.right == nil)
    }

    @Test func closingFillsTheMainPane() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c)
        tabs.showBeside(a)
        tabs.close(c)
        // The note beside it moves over.
        #expect(tabs.tabs == [a, b] && tabs.left == a && tabs.right == nil)
        tabs.close(a)
        #expect(tabs.tabs == [b] && tabs.left == b)
        tabs.close(b)
        #expect(tabs.isEmpty && tabs.left == nil)
    }

    @Test func closingWithoutSplitSelectsTheNeighbor() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c)
        tabs.open(b)
        tabs.close(b)
        #expect(tabs.tabs == [a, c] && tabs.left == c)
        tabs.closeOthers(than: a)
        #expect(tabs.tabs == [a] && tabs.left == a && tabs.right == nil)
    }

    @Test func deletedNotesLoseTheirTabs() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b)
        tabs.showBeside(a)
        tabs.keep(only: [a])
        #expect(tabs.tabs == [a] && tabs.left == a && tabs.right == nil)
    }

    @Test func restoresWhatWasOpen() {
        var tabs = OpenTabs()
        tabs.open(a); tabs.open(b); tabs.open(c)
        tabs.showBeside(a)
        var restored = OpenTabs()
        restored.restore(tabs.stored, existing: [a, b, c])
        #expect(restored == tabs)
        // A note deleted meanwhile is dropped; garbage is ignored.
        var partial = OpenTabs()
        partial.restore(tabs.stored, existing: [a, b])
        #expect(partial.tabs == [a, b] && partial.left == a && partial.right == nil)
        var none = OpenTabs()
        none.restore("nonsense", existing: [a])
        #expect(none.isEmpty)
    }
}
