import OpenInkCore
import SwiftUI

/// Open notes: a tab strip, and one note or two side by side. Each pane has
/// its own navigation bar, so each editor keeps its own title and buttons.
struct NoteWorkspaceView: View {
    @Binding var tabs: OpenTabs
    let library: Library
    /// Back to the library (the tabs stay open).
    var onLibrary: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(tabs: $tabs, library: library, onLibrary: onLibrary)
            HStack(spacing: 0) {
                if let left = tabs.left {
                    pane(left, main: true)
                }
                if let right = tabs.right {
                    Divider()
                    pane(right, main: false)
                }
            }
        }
        .onChange(of: library.notes.map(\.id)) { _, ids in tabs.keep(only: Set(ids)) }
    }

    private func pane(_ id: UUID, main: Bool) -> some View {
        NavigationStack {
            NoteEditorView(id: id, library: library) { tabs.close(id) }
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        if main {
                            Button(action: onLibrary) {
                                Label("라이브러리", systemImage: "chevron.backward")
                            }
                        } else {
                            Button { tabs.closeSplit() } label: {
                                Label("나란히 보기 닫기", systemImage: "xmark")
                            }
                        }
                    }
                }
        }
        // A new editor for another note: its document and canvas belong to one note.
        .id(id)
        .frame(maxWidth: .infinity)
    }
}

private struct TabStrip: View {
    @Binding var tabs: OpenTabs
    let library: Library
    var onLibrary: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tabs.tabs, id: \.self) { id in
                            tab(id).id(id)
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .onChange(of: tabs.left) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id) } }
                }
            }
            Button { tabs.toggleSplit() } label: {
                Image(systemName: tabs.right == nil ? "rectangle.split.2x1" : "rectangle")
                    .frame(width: 34, height: 30)
            }
            .disabled(tabs.right == nil && tabs.tabs.count < 2)
            .accessibilityLabel(tabs.right == nil ? "나란히 보기" : "나란히 보기 닫기")
            Button(action: onLibrary) {
                Image(systemName: "plus")
                    .frame(width: 34, height: 30)
            }
            .accessibilityLabel("다른 노트 열기")
            .padding(.trailing, 8)
        }
        .frame(height: 40)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func title(_ id: UUID) -> String {
        library.notes.first { $0.id == id }?.title ?? String(localized: "노트")
    }

    private func tab(_ id: UUID) -> some View {
        let isLeft = tabs.left == id, isRight = tabs.right == id
        let shown = isLeft || isRight
        return HStack(spacing: 4) {
            if isRight {
                Image(systemName: "rectangle.righthalf.filled")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(title(id))
                .font(.subheadline.weight(shown ? .semibold : .regular))
                .lineLimit(1)
                .frame(maxWidth: 180)
            Button { tabs.close(id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("탭 닫기")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 30)
        .background(shown ? Color.accentColor.opacity(isLeft ? 0.18 : 0.1) : Color.secondary.opacity(0.08),
                    in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onTapGesture { tabs.open(id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLeft ? [.isButton, .isSelected] : .isButton)
        .contextMenu {
            if !isLeft {
                Button { tabs.showBeside(id) } label: {
                    Label("오른쪽에 나란히 열기", systemImage: "rectangle.righthalf.inset.filled")
                }
            }
            Button { tabs.close(id) } label: {
                Label("탭 닫기", systemImage: "xmark")
            }
            if tabs.tabs.count > 1 {
                Button { tabs.closeOthers(than: id) } label: {
                    Label("다른 탭 모두 닫기", systemImage: "xmark.square")
                }
            }
        }
    }
}
