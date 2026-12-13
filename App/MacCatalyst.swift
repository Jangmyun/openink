import SwiftUI

/// Differences for the Mac (Mac Catalyst, decision 0032). The iPad is unchanged.
extension View {
    /// On the Mac a sheet takes its content's ideal size, which for forms and
    /// scroll views is a small box (cut-off titles, "C…" for Cancel); there it
    /// gets the size of an iPad form sheet instead. Nothing changes on iPad.
    @ViewBuilder
    func macSheetSize(width: CGFloat = 540, height: CGFloat = 640) -> some View {
        #if targetEnvironment(macCatalyst)
        frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
        #else
        self
        #endif
    }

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

/// A sheet's Cancel button. On the Mac the bar draws a cancel item as a round
/// button sized for an icon, which cut "Cancel" to "C…"; there it shows the
/// xmark symbol (the word stays its accessibility label). Text on iPad.
struct SheetCancelButton: View {
    let action: () -> Void

    var body: some View {
        #if targetEnvironment(macCatalyst)
        Button("취소", systemImage: "xmark", action: action)
            .labelStyle(.iconOnly)
        #else
        Button("취소", action: action)
        #endif
    }
}
