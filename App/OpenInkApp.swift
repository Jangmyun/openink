import SwiftUI

@main
struct OpenInkApp: App {
    @State private var library = Library.live()

    var body: some Scene {
        WindowGroup {
            LibraryView(library: library)
                #if DEBUG
                .task { DebugSelfTest.runIfRequested(library: library) }
                #endif
        }

        // A note in its own window, e.g. side by side with another.
        WindowGroup("노트", id: "note", for: UUID.self) { $id in
            if let id {
                NoteWindow(id: id, library: library)
            }
        }
    }
}

/// A note in its own window. Leaving the note (or a restored window whose
/// note no longer exists) turns the window into a library rather than
/// closing it, which would drop a full-screen app to the Home Screen.
private struct NoteWindow: View {
    let id: UUID
    let library: Library
    @State private var showsLibrary = false

    var body: some View {
        if showsLibrary {
            LibraryView(library: library)
        } else {
            NavigationStack {
                NoteEditorView(id: id, library: library) { showsLibrary = true }
                    .toolbar {
                        ToolbarItem(placement: .navigation) {
                            Button { showsLibrary = true } label: {
                                Label("라이브러리", systemImage: "chevron.backward")
                            }
                        }
                    }
            }
        }
    }
}
