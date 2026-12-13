import SwiftUI

/// Differences for the Mac (Mac Catalyst, decision 0032). The iPad is unchanged.
extension View {
    /// `.draggable` on iPad. On the Mac a drag interaction on a button
    /// swallows its clicks (a click on a note card didn't open the note), so
    /// cards and tab chips aren't draggable there; moving notes and folders
    /// goes through their context menus and selection mode.
    @ViewBuilder
    func draggableExceptOnMac<T: Transferable, Preview: View>(
        _ payload: @autoclosure @escaping () -> T,
        @ViewBuilder preview: () -> Preview
    ) -> some View {
        #if targetEnvironment(macCatalyst)
        self
        #else
        draggable(payload(), preview: preview)
        #endif
    }

    /// `.draggable` with the system preview on iPad; nothing on the Mac (see above).
    @ViewBuilder
    func draggableExceptOnMac<T: Transferable>(_ payload: @autoclosure @escaping () -> T) -> some View {
        #if targetEnvironment(macCatalyst)
        self
        #else
        draggable(payload())
        #endif
    }
}
