import OpenInkCore
import SwiftUI

/// All pages of a page note as thumbnails: tap to go to a page; drag a page
/// onto another to move it there; insert or delete from a page's menu.
struct PageOverviewView: View {
    @Bindable var document: NoteDocument
    @Environment(\.dismiss) private var dismiss
    @State private var images: [Int: UIImage] = [:]
    @State private var deleting: Int?
    @State private var dropTarget: Int?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 24) {
                    ForEach(0..<document.pageCount, id: \.self) { index in
                        Button {
                            document.jump(toPage: index)
                            dismiss()
                        } label: {
                            cell(index)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(for: index) }
                        .modifier(PageDragging(enabled: true, index: index, target: $dropTarget) { from in
                            move(from, to: index)
                        })
                    }
                }
                .padding(24)
            }
            .navigationTitle("페이지 \(document.pageCount)개")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
            .confirmationDialog("\((deleting ?? 0) + 1)페이지를 삭제할까요?", isPresented: isPresent($deleting), titleVisibility: .visible) {
                Button("페이지 삭제", role: .destructive) {
                    if let deleting { document.deletePage(deleting) }
                }
            }
            // Re-render when pages change.
            .task(id: document.pageCount) { await renderAll() }
        }
    }

    private func cell(_ index: Int) -> some View {
        let isCurrent = index == document.visiblePage
        return VStack(spacing: 8) {
            Group {
                if let image = images[index] {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Rectangle().fill(.quaternary)
                        .aspectRatio(CGFloat(document.pageLayout?.pageSize.width ?? 1) / CGFloat(document.pageLayout?.pageSize.height ?? 1.4),
                                     contentMode: .fit)
                }
            }
            .clipShape(.rect(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isCurrent ? Color.accentColor : Color(uiColor: .separator),
                                                                   lineWidth: isCurrent ? 3 : 0.5))
            .overlay(alignment: .topTrailing) {
                if document.bookmarks.contains(index) {
                    Image(systemName: "bookmark.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                        .padding(.trailing, 8)
                        .offset(y: -3)
                        .accessibilityLabel("북마크")
                }
            }
            .overlay(alignment: .leading) {
                // Where a dragged page will land.
                if dropTarget == index {
                    Capsule().fill(Color.accentColor).frame(width: 4).padding(.vertical, -4).offset(x: -12)
                }
            }
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            Text("\(index + 1)")
                .font(.footnote.monospacedDigit().weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func menu(for index: Int) -> some View {
        do {
            Button { document.toggleBookmark(index) } label: {
                document.bookmarks.contains(index)
                    ? Label("북마크 해제", systemImage: "bookmark.slash")
                    : Label("북마크", systemImage: "bookmark")
            }
            Button { move(index, to: index - 1) } label: {
                Label("앞으로 이동", systemImage: "arrow.left")
            }
            .disabled(index == 0)
            Button { move(index, to: index + 1) } label: {
                Label("뒤로 이동", systemImage: "arrow.right")
            }
            .disabled(index == document.pageCount - 1)
            Button { document.insertPage(after: index) } label: {
                Label("뒤에 빈 페이지 추가", systemImage: "doc.badge.plus")
            }
            Divider()
            Button(role: .destructive) { deleting = index } label: {
                Label("페이지 삭제", systemImage: "trash")
            }
            .disabled(document.pageCount <= 1)
        }
    }

    private func move(_ index: Int, to target: Int) {
        guard index != target else { return }
        document.movePage(index, to: target)
        Task { await renderAll() }
    }

    private func renderAll() async {
        let snapshot = document.snapshot
        for index in 0..<document.pageCount {
            let image = await Task.detached(priority: .userInitiated) { snapshot.pageImage(index, width: 300) }.value
            images[index] = image
        }
    }
}

/// Drag a page thumbnail onto another page to move it to that position.
private struct PageDragging: ViewModifier {
    let enabled: Bool
    let index: Int
    @Binding var target: Int?
    let onDrop: (Int) -> Void

    private static let prefix = "openink-page:"

    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable(Self.prefix + String(index))
                .dropDestination(for: String.self) { items, _ in
                    target = nil
                    guard let item = items.first, item.hasPrefix(Self.prefix),
                          let from = Int(item.dropFirst(Self.prefix.count)) else { return false }
                    onDrop(from)
                    return true
                } isTargeted: { targeted in
                    if targeted { target = index } else if target == index { target = nil }
                }
        } else {
            content
        }
    }
}
