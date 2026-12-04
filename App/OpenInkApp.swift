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
    }
}
