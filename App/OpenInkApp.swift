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
                NavigationStack {
                    NoteEditorView(id: id, library: library)
                }
            }
        }
    }
}
