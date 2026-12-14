import SwiftUI

@main
struct OpenInkApp: App {
    /// Opened in the background at launch (see `Library.load`); nil until then.
    @State private var library: Library?

    init() {
        // Tips left unfinished are finished as soon as the app starts (0034).
        TipJar.finishTransactions()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let library {
                    LibraryView(library: library)
                        // Recording parts no editor will pick up (0031).
                        .task { PendingRecovery.sweepOnce(library) }
                        #if DEBUG
                        .task { DebugSelfTest.runIfRequested(library: library) }
                        #endif
                } else {
                    LaunchView()
                        .task { await open() }
                }
            }
            .modifier(DebugWindowSize())
        }

        // A note in its own window, e.g. side by side with another.
        WindowGroup("노트", id: "note", for: UUID.self) { $id in
            if let library, let id {
                NoteWindow(id: id, library: library)
            } else {
                LaunchView()
                    .task { await open() }
            }
        }
    }

    /// Opens the library once, however many windows are waiting for it.
    @MainActor private func open() async {
        guard library == nil else { return }
        if let pending = Self.opening { library = await pending.value; return }
        let task = Task { await Library.load() }
        Self.opening = task
        library = await task.value
    }

    @MainActor private static var opening: Task<Library, Never>?
}

/// Shown while the library opens: the plain background the library appears
/// on, and a spinner only if opening takes a moment (iCloud on a new device).
private struct LaunchView: View {
    @State private var slow = false

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            if slow { ProgressView() }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            slow = true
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

/// `-debugWindowSize WxH` (debug builds): the app laid out in a smaller
/// window at the top-left, as on a smaller iPad.
private struct DebugWindowSize: ViewModifier {
    func body(content: Content) -> some View {
        if let size = DebugLaunch.windowSize {
            content
                .frame(width: size.width, height: size.height)
                .clipped()
                .border(Color.red, width: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            content
        }
    }
}
