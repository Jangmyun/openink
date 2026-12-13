import SwiftUI

/// What the menu bar (Mac) and the ⌘ shortcut list (iPad with a keyboard) can
/// do in the active window. Each window publishes its own with
/// `focusedSceneValue`, so the commands act on the window in front and are
/// disabled when it has nothing to act on.
struct LibraryCommands {
    var newInfiniteNote: @MainActor () -> Void
    var newPageNote: @MainActor () -> Void
    var importFiles: @MainActor () -> Void
    var showSettings: @MainActor () -> Void
}

/// The note being worked in (the outlined pane in a split).
struct NoteCommands {
    var zoom: @MainActor (CGFloat) -> Void
    var actualSize: @MainActor () -> Void
    var fitInk: @MainActor () -> Void
    /// Infinite notes only.
    var toggleMinimap: (@MainActor () -> Void)?
    var showsMinimap: Bool
    /// Page notes only.
    var showPages: (@MainActor () -> Void)?
    var exportPDF: @MainActor () -> Void
    var selectTool: @MainActor (ToolKind) -> Void
}

/// Closes the note in front: its tab, or a note window's note (back to the library).
struct CloseNoteAction {
    var close: @MainActor () -> Void
}

extension FocusedValues {
    @Entry var libraryCommands: LibraryCommands?
    @Entry var noteCommands: NoteCommands?
    @Entry var closeNote: CloseNoteAction?
}

struct OpenInkCommands: Commands {
    @FocusedValue(\.libraryCommands) private var library
    @FocusedValue(\.noteCommands) private var note
    @FocusedValue(\.closeNote) private var closeNote

    /// The tools with ⌘1–4, in tool bar order.
    private static let shortcutTools: [ToolKind] = [.pen, .highlighter, .eraser, .lasso]

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("설정…") { library?.showSettings() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(library == nil)
        }
        // The system's File › New Window keeps ⌘N and Close keeps ⌘W (on the Mac and
        // in the iPad menu bar): a second item with ⌘N stops the app at launch, one
        // with ⌘W is dropped, and moving the system items in `buildMenu` left the
        // moved keys unhandled on the Mac. So: ⌥⌘N new note, ⇧⌘W close tab.
        CommandGroup(after: .newItem) {
            Button("새 무한 노트") { library?.newInfiniteNote() }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(library == nil)
            Button("새 페이지 노트…") { library?.newPageNote() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(library == nil)
            Divider()
            Button("가져오기…") { library?.importFiles() }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(library == nil)
            Button("PDF로 내보내기…") { note?.exportPDF() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(note == nil)
            Divider()
            Button("탭 닫기") { closeNote?.close() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(closeNote == nil)
        }
        CommandGroup(after: .toolbar) {
            Divider()
            Button("확대") { note?.zoom(1.25) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(note == nil)
            Button("축소") { note?.zoom(0.8) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(note == nil)
            Button("실제 크기 (100%)") { note?.actualSize() }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(note == nil)
            Button("필기 전체 보기") { note?.fitInk() }
                .keyboardShortcut("0", modifiers: [.command, .option])
                .disabled(note == nil)
            Divider()
            Toggle("미니맵", isOn: Binding(get: { note?.showsMinimap ?? false }, set: { _ in note?.toggleMinimap?() }))
                .disabled(note?.toggleMinimap == nil)
            Button("페이지 보기") { note?.showPages?() }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(note?.showPages == nil)
        }
        CommandMenu("도구") {
            ForEach(Array(Self.shortcutTools.enumerated()), id: \.element) { index, tool in
                Button(tool.label) { note?.selectTool(tool) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(note == nil)
            }
        }
    }
}
