import OpenInkCore
import SwiftUI

/// Loads a note from disk and shows its editor.
struct NoteEditorView: View {
    let id: UUID
    let library: Library

    @State private var document: NoteDocument?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let document {
                NoteEditorContent(document: document, library: library)
            } else if let loadError {
                ContentUnavailableView("노트를 열 수 없습니다", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .task(id: id) {
            guard document == nil else { return }
            do {
                let note = try library.store.load(id)
                document = NoteDocument(note: note, store: library.store) { [library] meta in
                    library.didSave(meta)
                }
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}

private struct NoteEditorContent: View {
    @Bindable var document: NoteDocument
    @Bindable var library: Library
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsPaperSettings = false

    var body: some View {
        InfiniteCanvasView(initialDrawing: document.initialDrawing, paper: document.paper) { drawing in
            document.drawingChanged(drawing)
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle($document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsPaperSettings = true
                } label: {
                    Label("종이 설정", systemImage: "square.grid.3x3.topleft.filled")
                }
                .popover(isPresented: $showsPaperSettings) {
                    PaperSettingsView(
                        paper: $document.paper,
                        isDefault: library.defaultPaper == document.paper,
                        makeDefault: { library.defaultPaper = document.paper }
                    )
                }
            }
        }
        .onDisappear { document.saveNow() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { document.saveNow() }
        }
    }
}
