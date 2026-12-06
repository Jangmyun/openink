import OpenInkCore
import SwiftUI

/// Open notes, the way a browser's tabs and split view work: a tab strip on
/// top where a split tab shows as a joined pair, and below it one note, or
/// two side by side in rounded panes with a handle between them to change
/// the widths. The pane being worked in is outlined. Each pane has its own
/// navigation bar, so each editor keeps its own title and buttons.
struct NoteWorkspaceView: View {
    @Binding var tabs: OpenTabs
    let library: Library
    /// Back to the library (the tabs stay open).
    var onLibrary: () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(tabs: $tabs, library: library, onLibrary: onLibrary, onNewWindow: openInNewWindow)
            panes
        }
        .background(Color(white: 0.08))
        .onChange(of: library.notes.map(\.id)) { _, ids in tabs.keep(only: Set(ids)) }
    }

    /// A note in its own window: it leaves this window's tabs first (one editor per note).
    private func openInNewWindow(_ id: UUID) {
        tabs.close(id)
        DispatchQueue.main.async { openWindow(id: "note", value: id) }
    }

    /// One layout for one note and for two, so the left note's editor stays
    /// the same when a split opens or closes (rather than being rebuilt).
    @ViewBuilder
    private var panes: some View {
        if let left = tabs.left {
            GeometryReader { geometry in
                let right = tabs.right
                let gap: CGFloat = right == nil ? 0 : 14
                let inset: CGFloat = right == nil ? 0 : 6
                let ratio = tabs.current?.ratio ?? 0.5
                let available = geometry.size.width - gap - 2 * inset
                HStack(spacing: 0) {
                    pane(left, side: right == nil ? .only : .left)
                        .frame(width: right == nil ? geometry.size.width : available * ratio)
                    if let right {
                        SplitHandle { x in
                            tabs.setRatio(Double((x - gap / 2) / max(available, 1)))
                        }
                        .frame(width: gap)
                        pane(right, side: .right)
                    }
                }
                .coordinateSpace(name: "split")
                .padding(inset)
            }
        }
    }

    private enum Side { case only, left, right }

    private func pane(_ id: UUID, side: Side) -> some View {
        let split = side != .only
        let focused = split && tabs.focused == id
        return NavigationStack {
            NoteEditorView(id: id, library: library) { tabs.close(id) }
                .toolbar {
                    ToolbarItemGroup(placement: .navigation) {
                        if side != .right {
                            Button(action: onLibrary) {
                                Label("라이브러리", systemImage: "chevron.backward")
                            }
                        }
                        if split { paneMenu(id) }
                    }
                }
        }
        // A new editor for another note: its document and canvas belong to one note.
        .id(id)
        .clipShape(.rect(cornerRadius: split ? 12 : 0))
        .overlay {
            if split {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(focused ? Color.accentColor : Color.white.opacity(0.12), lineWidth: focused ? 2 : 1)
                    .allowsHitTesting(false)
            }
        }
        .simultaneousGesture(TapGesture().onEnded { if split { tabs.focus(id) } })
    }

    private func paneMenu(_ id: UUID) -> some View {
        Menu {
            Button { tabs.swapPanes() } label: {
                Label("좌우 바꾸기", systemImage: "arrow.left.arrow.right")
            }
            Button {
                tabs.focus(id)
                tabs.unsplit()
            } label: {
                Label("나란히 보기 해제", systemImage: "rectangle")
            }
            Button { openInNewWindow(id) } label: {
                Label("새 창에서 열기", systemImage: "macwindow.badge.plus")
            }
            Button(role: .destructive) { tabs.close(id) } label: {
                Label("이 노트 닫기", systemImage: "xmark")
            }
        } label: {
            Label("나란히 보기", systemImage: "rectangle.split.2x1")
        }
    }
}

/// The handle between two panes: drag to change their widths.
private struct SplitHandle: View {
    /// Called with the handle's x in the split's coordinates while dragging.
    var onDrag: (CGFloat) -> Void
    @State private var dragging = false

    var body: some View {
        ZStack {
            Color.clear.contentShape(.rect)
            Capsule()
                .fill(Color.white.opacity(dragging ? 0.7 : 0.35))
                .frame(width: 4, height: 44)
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("split"))
                .onChanged { value in
                    dragging = true
                    onDrag(value.location.x)
                }
                .onEnded { _ in dragging = false }
        )
        .accessibilityLabel("나란히 보기 너비")
    }
}

private struct TabStrip: View {
    @Binding var tabs: OpenTabs
    let library: Library
    var onLibrary: () -> Void
    var onNewWindow: (UUID) -> Void

    private static let maxWidth: CGFloat = 220
    private static let minWidth: CGFloat = 110

    var body: some View {
        HStack(spacing: 4) {
            GeometryReader { geometry in
                let count = max(tabs.notes.count, 1)
                let width = min(max((geometry.size.width - 16 - CGFloat(tabs.tabs.count) * 8) / CGFloat(count), Self.minWidth), Self.maxWidth)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(tabs.tabs.enumerated()), id: \.element.notes) { index, tab in
                                tabView(tab, index: index, width: width)
                                    .id(tab.notes)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: geometry.size.height)
                    }
                    .onChange(of: tabs.selected) { _, index in
                        if let index, tabs.tabs.indices.contains(index) {
                            withAnimation { proxy.scrollTo(tabs.tabs[index].notes) }
                        }
                    }
                }
            }
            Button {
                if tabs.right == nil { tabs.splitWithNeighbor() } else { tabs.unsplit() }
            } label: {
                Image(systemName: tabs.right == nil ? "rectangle.split.2x1" : "rectangle")
                    .frame(width: 36, height: 32)
            }
            .disabled(tabs.right == nil && tabs.tabs.count < 2)
            .accessibilityLabel(tabs.right == nil ? "나란히 보기" : "나란히 보기 해제")
            Button(action: onLibrary) {
                Image(systemName: "plus")
                    .frame(width: 36, height: 32)
            }
            .accessibilityLabel("다른 노트 열기")
            .padding(.trailing, 8)
        }
        .frame(height: 44)
        .background(Color(white: 0.11))
    }

    private func title(_ id: UUID) -> String {
        library.notes.first { $0.id == id }?.title ?? String(localized: "노트")
    }

    /// One tab: a note, or a split tab's two notes joined in one outlined box.
    private func tabView(_ tab: OpenTabs.Tab, index: Int, width: CGFloat) -> some View {
        let selected = tabs.selected == index
        return HStack(spacing: 2) {
            ForEach(tab.notes, id: \.self) { id in
                chip(id, selected: selected, active: selected && (!tab.isSplit || tabs.focused == id), width: width)
            }
        }
        .padding(tab.isSplit ? 2 : 0)
        .overlay {
            if tab.isSplit {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.9) : Color.white.opacity(0.25), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .draggable(tab.notes[0].uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init(uuidString:)),
                  let from = tabs.tabs.firstIndex(where: { $0.notes.contains(id) }) else { return false }
            withAnimation { tabs.move(from: from, to: index) }
            return true
        }
    }

    private func chip(_ id: UUID, selected: Bool, active: Bool, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text(title(id))
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { withAnimation { tabs.close(id) } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("탭 닫기")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(width: width, height: 34)
        .background(active ? Color(white: 0.24) : (selected ? Color(white: 0.17) : Color.clear), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onTapGesture { tabs.open(id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .contextMenu { menu(for: id) }
    }

    @ViewBuilder
    private func menu(for id: UUID) -> some View {
        let inCurrent = tabs.current?.notes.contains(id) == true
        if !inCurrent, tabs.focused != nil {
            Button { withAnimation { tabs.split(with: id) } } label: {
                Label("현재 탭과 나란히 보기", systemImage: "rectangle.split.2x1")
            }
        }
        if inCurrent, tabs.right != nil {
            Button { tabs.swapPanes() } label: {
                Label("좌우 바꾸기", systemImage: "arrow.left.arrow.right")
            }
            Button {
                tabs.focus(id)
                withAnimation { tabs.unsplit() }
            } label: {
                Label("나란히 보기 해제", systemImage: "rectangle")
            }
        }
        Button { onNewWindow(id) } label: {
            Label("새 창에서 열기", systemImage: "macwindow.badge.plus")
        }
        Divider()
        Button { withAnimation { tabs.close(id) } } label: {
            Label("탭 닫기", systemImage: "xmark")
        }
        if tabs.tabs.count > 1 {
            Button { withAnimation { tabs.closeOthers(than: id) } } label: {
                Label("다른 탭 모두 닫기", systemImage: "xmark.square")
            }
        }
    }
}
