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
    /// Choosing the note to put beside the current one (the right pane shows the choices).
    @State private var choosing: SplitPicker.Mode?
    /// The split's width share while its handle is dragged; stored in the tabs on release.
    @State private var liveRatio: Double?

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(tabs: $tabs, library: library, onLibrary: onLibrary, onNewWindow: openInNewWindow,
                     onSplit: startSplit, choosing: choosing != nil)
            // Down to the screen's edge: a tool bar docked at the bottom reaches over
            // the home indicator, and the panes' clip would cut it off at the safe area.
            panes
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Color(white: 0.08))
        .onChange(of: library.notes.map(\.id)) { _, ids in tabs.keep(only: Set(ids)) }
        .onChange(of: tabs.selected) { choosing = nil }
        // File › Close Tab (⇧⌘W): the note in use.
        .focusedSceneValue(\.closeNote, tabs.focused.map { id in CloseNoteAction { tabs.close(id) } })
    }

    /// The split button, the way a browser does it: with one open note, pick
    /// any note from the library; with two, they go side by side; with more,
    /// pick one of the open notes (or any note). On a split tab it ends the split.
    private func startSplit() {
        if choosing != nil { return withAnimation { choosing = nil } }
        if tabs.right != nil { return withAnimation { tabs.unsplit() } }
        let others = tabs.notes.filter { $0 != tabs.left }
        withAnimation {
            switch others.count {
            case 0: choosing = .library
            case 1: tabs.split(with: others[0])
            default: choosing = .openNotes
            }
        }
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
                let split = right != nil || choosing != nil
                let gap: CGFloat = split ? 14 : 0
                let inset: CGFloat = split ? 6 : 0
                // While the handle is dragged the panes keep their size (relaying out two
                // editors every frame is slow); a guide shows where the split will be.
                let ratio = tabs.current?.ratio ?? 0.5
                let available = geometry.size.width - gap - 2 * inset
                HStack(spacing: 0) {
                    pane(left, side: split ? .left : .only)
                        .frame(width: split ? available * ratio : geometry.size.width)
                    if split {
                        SplitHandle { x in
                            let value = Double((x - gap / 2) / max(available, 1))
                            liveRatio = min(max(value, OpenTabs.minimumRatio), 1 - OpenTabs.minimumRatio)
                        } onEnd: {
                            if let liveRatio { tabs.setRatio(liveRatio) }
                            liveRatio = nil
                        }
                        .frame(width: gap)
                        if let right {
                            pane(right, side: .right)
                        } else if let mode = choosing {
                            SplitPicker(mode: mode, library: library, openNotes: tabs.notes.filter { $0 != left },
                                        busy: library.openNotes.subtracting(tabs.notes).union([left]),
                                        onMode: { choosing = $0 },
                                        onPick: { id in
                                            withAnimation {
                                                choosing = nil
                                                tabs.split(with: id)
                                            }
                                        },
                                        onCancel: { withAnimation { choosing = nil } })
                                .clipShape(.rect(cornerRadius: 12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(Color.accentColor, lineWidth: 2)
                                        .allowsHitTesting(false)
                                }
                        }
                    }
                }
                .coordinateSpace(name: "split")
                .overlay(alignment: .topLeading) {
                    if let liveRatio {
                        ZStack(alignment: .topLeading) {
                            Color.black.opacity(0.35)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.accentColor)
                                .frame(width: 4)
                                .offset(x: available * liveRatio + gap / 2 - 2)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .padding(inset)
            }
        }
    }

    private enum Side { case only, left, right }

    private func pane(_ id: UUID, side: Side) -> some View {
        let split = side != .only
        // While choosing the other note, the chooser is the pane in use.
        let focused = split && tabs.right != nil && tabs.focused == id
        return NavigationStack {
            NoteEditorView(id: id, library: library, onMissing: { tabs.close(id) }, isActive: tabs.focused == id)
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
    var onEnd: () -> Void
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
                    #if DEBUG
                    if !dragging { FrameMeter.shared.start() }
                    FrameMeter.shared.updates += 1
                    #endif
                    dragging = true
                    onDrag(value.location.x)
                }
                .onEnded { _ in
                    dragging = false
                    onEnd()
                    #if DEBUG
                    FrameMeter.shared.stop("split handle")
                    #endif
                }
        )
        .accessibilityLabel("나란히 보기 너비")
    }
}

private struct TabStrip: View {
    @Binding var tabs: OpenTabs
    let library: Library
    var onLibrary: () -> Void
    var onNewWindow: (UUID) -> Void
    var onSplit: () -> Void
    /// The split button is choosing a note.
    var choosing: Bool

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
            Button(action: onSplit) {
                Image(systemName: tabs.right == nil && !choosing ? "rectangle.split.2x1" : "rectangle")
                    .frame(width: 36, height: 32)
            }
            .accessibilityLabel(tabs.right == nil && !choosing ? "나란히 보기" : "나란히 보기 해제")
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
        .draggableExceptOnMac(tab.notes[0].uuidString)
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

/// The right pane while choosing what goes beside the current note: the
/// other open notes, or the library's folders and notes.
struct SplitPicker: View {
    enum Mode { case openNotes, library }

    let mode: Mode
    let library: Library
    /// Open notes other than the current one, in tab order.
    let openNotes: [UUID]
    /// Notes open in other windows, which can't be opened here too.
    let busy: Set<UUID>
    var onMode: (Mode) -> Void
    var onPick: (UUID) -> Void
    var onCancel: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 18)]

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .openNotes: openList
                case .library: FolderPicker(folder: nil, library: library, busy: busy, onPick: onPick)
                }
            }
            .navigationTitle(mode == .openNotes ? String(localized: "옆에 열 탭 선택") : String(localized: "옆에 열 노트 선택"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", action: onCancel)
                }
                if mode == .library, openNotes.count >= 2 {
                    ToolbarItem(placement: .navigation) {
                        Button { onMode(.openNotes) } label: {
                            Label("열린 탭", systemImage: "chevron.backward")
                        }
                    }
                }
            }
        }
    }

    private var openList: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(openNotes, id: \.self) { id in
                    if let note = library.notes.first(where: { $0.id == id }) {
                        Button { onPick(id) } label: {
                            NoteCard(note: note, thumbnailURL: library.store.thumbnailURL(for: id))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
            Button { onMode(.library) } label: {
                Label("탭에 없는 노트 찾기", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }
}

/// One folder's subfolders and notes; a subfolder opens the next level.
private struct FolderPicker: View {
    let folder: Folder?
    let library: Library
    let busy: Set<UUID>
    var onPick: (UUID) -> Void
    @State private var search = ""

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 18)]

    private var subfolders: [Folder] {
        library.folders.filter { $0.parentID == folder?.id }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var notes: [NoteMetadata] {
        if !search.isEmpty { return library.notes(for: .all, search: search) }
        if let folder { return library.notes(for: .folder(folder.id)) }
        return library.notes(for: .all).filter { $0.folderID == nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if search.isEmpty, !subfolders.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(subfolders) { sub in
                            NavigationLink {
                                FolderPicker(folder: sub, library: library, busy: busy, onPick: onPick)
                            } label: {
                                HStack {
                                    FolderLabel(sub)
                                    Spacer()
                                    Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 12)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                    ForEach(notes) { note in
                        Button { onPick(note.id) } label: {
                            NoteCard(note: note, thumbnailURL: library.store.thumbnailURL(for: note.id))
                        }
                        .buttonStyle(.plain)
                        .disabled(busy.contains(note.id))
                        .opacity(busy.contains(note.id) ? 0.4 : 1)
                    }
                }
                if notes.isEmpty && subfolders.isEmpty {
                    ContentUnavailableView("노트가 없습니다", systemImage: "doc")
                }
            }
            .padding(20)
        }
        .searchable(text: $search, prompt: "노트 검색")
        .navigationTitle(folder?.name ?? String(localized: "옆에 열 노트 선택"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
/// Frame intervals while something is dragged, logged as `[OpenInk] frames …`.
@MainActor
final class FrameMeter: NSObject {
    static let shared = FrameMeter()
    private var link: CADisplayLink?
    private var stamps: [CFTimeInterval] = []
    var updates = 0

    func start() {
        stamps = []
        updates = 0
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) { stamps.append(link.timestamp) }

    func stop(_ name: String) {
        link?.invalidate()
        link = nil
        let gaps = zip(stamps, stamps.dropFirst()).map { ($1 - $0) * 1000 }.sorted()
        guard gaps.count > 2, let first = stamps.first, let last = stamps.last else { return }
        let fps = Double(gaps.count) / (last - first)
        let p95 = gaps[Int(Double(gaps.count - 1) * 0.95)]
        let slow = gaps.filter { $0 > 12 }.count
        print(String(format: "[OpenInk] frames %@: %.0f fps over %.2fs, median %.1f ms, p95 %.1f ms, max %.1f ms, %d of %d frames over 12 ms, %d drag updates",
                     name, fps, last - first, gaps[gaps.count / 2], p95, gaps.last ?? 0, slow, gaps.count, updates))
    }
}
#endif
