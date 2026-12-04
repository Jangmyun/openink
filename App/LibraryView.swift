import OpenInkCore
import SwiftUI

/// Home screen: a grid of notes, newest first.
struct LibraryView: View {
    @State var library: Library
    @State private var path: [UUID] = []
    @State private var renaming: NoteMetadata?
    @State private var renameText = ""
    @State private var deleting: NoteMetadata?

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 28)]

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if library.notes.isEmpty {
                    emptyState
                } else {
                    grid
                }
            }
            .navigationTitle("노트")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { newNoteMenu }
            }
            .navigationDestination(for: UUID.self) { id in
                NoteEditorView(id: id, library: library)
            }
        }
        .task {
            if DebugLaunch.openFirstNote, path.isEmpty, let first = library.notes.first {
                path = [first.id]
            }
        }
        .alert("이름 변경", isPresented: isPresent($renaming)) {
            TextField("제목", text: $renameText)
            Button("취소", role: .cancel) {}
            Button("변경") {
                if let note = renaming { library.rename(note.id, to: renameText) }
            }
        }
        .confirmationDialog(
            "'\(deleting?.title ?? "")'을(를) 삭제할까요?",
            isPresented: isPresent($deleting),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let note = deleting { library.delete(note.id) }
            }
        } message: {
            Text("삭제한 노트는 되돌릴 수 없습니다.")
        }
        .alert("오류", isPresented: isPresent($library.errorMessage)) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 32) {
                ForEach(library.notes) { note in
                    NavigationLink(value: note.id) {
                        NoteCard(note: note, thumbnailURL: library.store.thumbnailURL(for: note.id))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            renameText = note.title
                            renaming = note
                        } label: {
                            Label("이름 변경", systemImage: "pencil")
                        }
                        Button {
                            library.duplicate(note.id)
                        } label: {
                            Label("복제", systemImage: "plus.square.on.square")
                        }
                        Divider()
                        Button(role: .destructive) {
                            deleting = note
                        } label: {
                            Label("삭제", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(32)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("노트가 없습니다", systemImage: "scribble.variable")
        } description: {
            Text("새 노트를 만들어 필기를 시작하세요.")
        } actions: {
            Button("무한 노트 만들기") { create(.infinite) }
                .buttonStyle(.borderedProminent)
        }
    }

    private var newNoteMenu: some View {
        Menu {
            Button {
                create(.infinite)
            } label: {
                Label("무한 노트", systemImage: "square.dashed")
            }
            Button {} label: {
                Label("페이지 노트 (준비 중)", systemImage: "doc")
            }
            .disabled(true)
        } label: {
            Label("새 노트", systemImage: "plus")
        }
    }

    private func create(_ kind: NoteKind) {
        if let id = library.create(kind) {
            path.append(id)
        }
    }

    private func isPresent<T>(_ binding: Binding<T?>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } })
    }
}
