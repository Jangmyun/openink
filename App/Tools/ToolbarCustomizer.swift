import SwiftUI

/// Opened by touching and holding the tool bar: choose which items it shows
/// and drag them into order. Favorite pens can be removed here too.
struct ToolbarCustomizer: View {
    @Bindable var tools: ToolController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(tools.layout.order) { kind in
                        row(kind)
                    }
                    .onMove { from, to in tools.layout.order.move(fromOffsets: from, toOffset: to) }
                } header: {
                    Text("툴바 항목")
                } footer: {
                    Text("체크한 항목이 이 순서대로 툴바에 보입니다. 오른쪽 손잡이를 끌어 순서를 바꾸세요. 펜은 숨길 수 없습니다.")
                }

                if !tools.settings.favorites.isEmpty {
                    Section("즐겨찾기 펜") {
                        ForEach(tools.settings.favorites) { favorite in
                            HStack(spacing: 12) {
                                FavoriteChip(favorite: favorite, color: Color(uiColor: UIColor(hexRGBA: favorite.color) ?? .black))
                                Text(favorite.tool == .highlighter ? ToolKind.highlighter.label : favorite.inkType.penLabel)
                            }
                        }
                        .onDelete { offsets in
                            for id in offsets.map({ tools.settings.favorites[$0].id }) { tools.removeFavorite(id) }
                        }
                        .onMove { from, to in tools.moveFavorites(fromOffsets: from, toOffset: to) }
                    }
                }

                Section {
                    Button("기본값으로 되돌리기") {
                        tools.layout.order = ToolbarItemKind.allCases
                        tools.layout.hidden = []
                    }
                    .disabled(tools.layout.order == ToolbarItemKind.allCases && tools.layout.hidden.isEmpty)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("툴바 편집")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
    }

    private func row(_ kind: ToolbarItemKind) -> some View {
        let shown = !tools.layout.hidden.contains(kind) || !kind.canHide
        return Button {
            guard kind.canHide else { return }
            if shown { tools.layout.hidden.insert(kind) } else { tools.layout.hidden.remove(kind) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: shown ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(shown ? (kind.canHide ? Color.accentColor : Color.secondary) : Color.secondary)
                Image(systemName: kind.symbol)
                    .frame(width: 24)
                Text(kind.label)
                    .foregroundStyle(.primary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(shown ? .isSelected : [])
        .accessibilityHint(kind.canHide ? String(localized: "툴바에 보일지 고릅니다") : String(localized: "펜은 숨길 수 없습니다"))
    }
}
