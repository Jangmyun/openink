import OpenInkCore
import SwiftUI
import UniformTypeIdentifiers

/// Home screen: a sidebar (all notes, favorites, folders) and a grid of the
/// selected notes. Opening a note hides the sidebar.
struct LibraryView: View {
    @State var library: Library
    @Environment(\.openWindow) private var openWindow
    @State private var selection: LibrarySelection? = .all
    /// Notes open as tabs, one or two on screen.
    @State private var tabs = OpenTabs()
    /// The open notes are on screen (rather than the library).
    @State private var showsNotes = false
    /// The open note, so the app comes back to it after the system ends it.
    /// (Cleared by iOS when the user quits the app from the switcher.)
    @SceneStorage("openNote") private var restoredNote: String?
    /// The open tabs and the notes on screen, restored with the note.
    @SceneStorage("openTabs") private var restoredTabs: String?
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var search = ""
    @State private var prompt: NamePrompt?
    @State private var promptText = ""
    @State private var deletingNote: NoteMetadata?
    @State private var deletingFolder: Folder?
    @State private var importsPDF = false
    @State private var showsSettings = false
    @State private var showsNewPageNote = false
    /// Selection mode in the grid: the picked notes and folders.
    @State private var picking = GridSelection()
    /// Notes and folders the folder picker is open for.
    @State private var moving: MoveRequest?
    @State private var deletingSelection = false
    /// The folder the Customize sheet is open for.
    @State private var styling: Folder?

    var body: some View {
        Group {
            // Open notes take the whole window, outside the split view: each pane
            // then has its own navigation bar, and no sidebar can slide in.
            if showsNotes, !tabs.isEmpty {
                NoteWorkspaceView(tabs: $tabs, library: library) { withAnimation { showsNotes = false } }
            } else {
                librarySplit
            }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(library: library)
        }
        .sheet(isPresented: $showsNewPageNote) {
            NewPageNoteView { size, paper in
                if let id = library.createPageNote(size: size, paper: paper, in: currentFolder) {
                    if selection == .favorites { selection = .all }
                    open(id)
                }
            }
        }
        .fileImporter(isPresented: $importsPDF, allowedContentTypes: FileImport.allTypes,
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task {
                if let id = await library.importFiles(urls, in: currentFolder) {
                    if selection == .favorites { selection = .all }
                    open(id)
                }
            }
        }
        .onChange(of: showsNotes) { _, shows in
            restoredNote = shows ? tabs.left?.uuidString : nil
        }
        // Closing the last tab goes back to the library.
        .onChange(of: tabs.isEmpty) { _, isEmpty in if isEmpty { showsNotes = false } }
        // Compared as values on each update; encoded only when the tabs changed.
        .onChange(of: tabs) { _, tabs in
            restoredTabs = tabs.stored
            if showsNotes { restoredNote = tabs.left?.uuidString }
        }
        .onChange(of: selection) {
            search = ""
            picking = GridSelection()
        }
        .sheet(item: $moving) { request in
            MoveDestinationPicker(library: library, request: request) { destination in
                moveItems(request, to: destination)
            } onCreateFolder: { name, parent in
                if let folder = library.createFolder(named: name, in: parent) { moveItems(request, to: folder.id) }
            }
        }
        .sheet(item: $styling) { folder in
            FolderStyleEditor(folder: folder) { color, icon in
                library.setFolderStyle(folder.id, color: color, icon: icon)
            }
        }
        .confirmationDialog(
            "노트 \(picking.notes.count)개를 삭제할까요?",
            isPresented: $deletingSelection,
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                library.delete(picking.notes)
                withAnimation { picking = GridSelection() }
            }
        } message: {
            Text("최근 삭제됨에 \(Library.trashDays)일 동안 보관된 뒤 영구 삭제됩니다.")
        }
        .onChange(of: library.trash.isEmpty) { _, isEmpty in
            if isEmpty && selection == .trash { selection = .all }
        }
        .alert(prompt?.title ?? "", isPresented: isPresent($prompt)) {
            TextField(prompt?.placeholder ?? "", text: $promptText)
            Button("취소", role: .cancel) {}
            Button(prompt?.confirm ?? String(localized: "확인")) { commitPrompt() }
            if case .newFolder = prompt {
                Button("만들고 꾸미기…") { commitPrompt(customize: true) }
            }
        }
        .confirmationDialog(
            "'\(deletingNote?.title ?? "")'을(를) 삭제할까요?",
            isPresented: isPresent($deletingNote),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let note = deletingNote { library.delete(note.id) }
            }
        } message: {
            Text("최근 삭제됨에 \(Library.trashDays)일 동안 보관된 뒤 영구 삭제됩니다.")
        }
        .confirmationDialog(
            "'\(deletingFolder?.name ?? "")' 폴더를 삭제할까요?",
            isPresented: isPresent($deletingFolder),
            titleVisibility: .visible
        ) {
            Button("폴더 삭제", role: .destructive) {
                if let folder = deletingFolder {
                    if selection == .folder(folder.id) {
                        selection = folder.parentID.map { .folder($0) } ?? .all
                    }
                    library.deleteFolder(folder.id)
                }
            }
        } message: {
            Text("폴더 안의 노트와 하위 폴더는 삭제되지 않고 상위 폴더로 옮겨집니다.")
        }
        .alert("오류", isPresented: isPresent($library.errorMessage)) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(library.errorMessage ?? "")
        }
        .task { await start() }
    }

    /// The library: sidebar and the grid of notes.
    private var librarySplit: some View {
        NavigationSplitView(columnVisibility: $columns) {
            LibrarySidebar(
                library: library,
                selection: $selection,
                onNewFolder: { parent in ask(.newFolder(parent: parent, opens: true)) },
                onRenameFolder: { folder in ask(.renameFolder(folder), text: folder.name) },
                onMoveFolder: { moving = MoveRequest(folders: [$0.id]) },
                onStyleFolder: { styling = $0 },
                onDeleteFolder: { deletingFolder = $0 },
                onDrop: drop
            )
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button { showsSettings = true } label: {
                        Label("설정", systemImage: "gearshape")
                    }
                }
            }
        } detail: {
            libraryGrid
        }
    }

    /// The notes of the selected folder, tag or list.
    private var libraryGrid: some View {
        let beside: ((UUID) -> Void)? = tabs.left == nil ? nil : { openBeside($0) }
        return NavigationStack {
            NoteGrid(
                library: library,
                selection: selection ?? .all,
                search: $search,
                picking: $picking,
                onOpen: open,
                onOpenBeside: beside,
                onCreate: create,
                onImportPDF: { importsPDF = true },
                onNewPageNote: { showsNewPageNote = true },
                onSelectFolder: { selection = $0.map { .folder($0) } ?? .all },
                onRename: { note in ask(.renameNote(note), text: note.title) },
                onEditTags: { note in ask(.tags(note), text: note.tags.joined(separator: ", ")) },
                onDelete: { deletingNote = $0 },
                onMove: { moving = $0 },
                onMoveSelection: { moving = selectionMoveRequest() },
                onNewFolder: { parent, items in ask(.newFolder(parent: parent, moving: items)) },
                onRenameFolder: { folder in ask(.renameFolder(folder), text: folder.name) },
                onStyleFolder: { styling = $0 },
                onDeleteFolder: { deletingFolder = $0 },
                onDeleteSelection: {
                    picking.notes.formIntersection(library.notes.map(\.id))
                    if !picking.notes.isEmpty { deletingSelection = true }
                },
                onDrop: drop,
                onDropOnCard: { dropOnCard($0, target: $1, zone: $2) }
            )
        }
    }

    /// First appearance: index handwriting, run debug launch arguments, reopen the last note.
    private func start() async {
        library.indexHandwriting()
        await runDebugLaunch()
        if DebugLaunch.ui == "newWindow", let title = DebugLaunch.openTitle,
           let note = library.notes.first(where: { $0.title == title }) {
            try? await Task.sleep(for: .milliseconds(800))
            openWindow(id: "note", value: note.id)
        } else if DebugLaunch.fuzzDocument != nil, DebugLaunch.sampleLibrary {
            #if DEBUG
            try? await Task.sleep(for: .milliseconds(800))
            await DebugFuzzDocument.run()
            #endif
        } else if DebugLaunch.ui == "textDocument", DebugLaunch.sampleLibrary {
            // A new text document (0033 spike); the editor runs the check.
            try? await Task.sleep(for: .milliseconds(800))
            create(.document)
        } else if ["@page", "@darkPage", "@marginPage", "@darkMarginPage"].contains(DebugLaunch.openTitle) {
            // A new blank A4 page note (debug, sample library), light or dark paper; ruled with a margin line.
            let dark = DebugLaunch.openTitle?.hasPrefix("@dark") == true
            let margin: Bool? = DebugLaunch.openTitle?.lowercased().contains("margin") == true ? true : nil
            let paper = margin == true
                ? PaperStyle(color: dark ? .slate : .white, pattern: .lines, spacing: .medium, marginLine: true)
                : dark ? PaperStyle(color: .slate, pattern: .grid, spacing: .medium) : PaperStyle(color: .white, pattern: .lines, spacing: .medium)
            if let id = library.createPageNote(size: PageLayout.a4, paper: paper, in: nil) {
                try? await Task.sleep(for: .milliseconds(800))
                open(id)
            }
        } else if let title = DebugLaunch.openTitle, let note = library.notes.first(where: { $0.title == title }) {
            try? await Task.sleep(for: .milliseconds(800))
            open(note.id)
            if DebugLaunch.ui == "tabs" || DebugLaunch.ui == "split" {
                // Two more notes as tabs; split puts the first of them beside this one.
                let others = library.notes.filter { $0.id != note.id }.prefix(2).map(\.id)
                for id in others { tabs.open(id) }
                tabs.open(note.id)
                if DebugLaunch.ui == "split", let other = others.first { tabs.split(with: other) }
            }
        } else if DebugLaunch.openFirstNote, !showsNotes, let first = library.notes.first {
            try? await Task.sleep(for: .milliseconds(800))
            open(first.id)
        } else if !showsNotes, let restoredNote, let id = UUID(uuidString: restoredNote),
                  library.notes.contains(where: { $0.id == id }), !library.openNotes.contains(id) {
            // Notes open in other windows aren't brought back as tabs here.
            let existing = Set(library.notes.map(\.id)).subtracting(library.openNotes)
            if let restoredTabs { tabs = OpenTabs.restored(restoredTabs, existing: existing) }
            tabs.open(id)
            showsNotes = true
        } else if let restoredTabs {
            // Back to the library with tabs still open.
            tabs = OpenTabs.restored(restoredTabs, existing: Set(library.notes.map(\.id)).subtracting(library.openNotes))
        }
    }

    // Split out of `start()`: one long closure is too much for some compilers' type checker.
    private func runDebugLaunch() async {
        switch DebugLaunch.select {
        case "favorites": selection = .favorites
        case "recents": selection = .recents
        case let name? where name.hasPrefix("#"): selection = .tag(String(name.dropFirst()))
        case "trash": selection = .trash
        case let name?: if let folder = library.folders.first(where: { $0.name == name }) { selection = .folder(folder.id) }
        case nil: break
        }
        if let text = DebugLaunch.search { search = text }
        if DebugLaunch.ui == "settings" || DebugLaunch.ui == "tips" { showsSettings = true }
        if DebugLaunch.ui == "newPageNote" { showsNewPageNote = true }
        #if DEBUG
        await runLibraryDebugUI()
        if DebugLaunch.fuzzAudio != nil {
            DebugFuzzAudio.openNote = { open($0) }
            DebugFuzzAudio.closeNotes = { showsNotes = false }
            Task { await DebugFuzzAudio.run(library) }
        }
        if DebugLaunch.ui == "importImages" {
            // Three generated images, imported as one note.
            let urls = DebugImport.sampleImages()
            try? await Task.sleep(for: .milliseconds(500))
            if let id = await library.importFiles(urls, in: nil) { open(id) }
        }
        #endif
        if DebugLaunch.ui == "importDocs" {
            // Documents copied into the app's tmp/DebugImportDocs (devicectl device copy to).
            let folder = URL.temporaryDirectory.appending(path: "DebugImportDocs")
            let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let started = ContinuousClock.now
                let id = await library.importFiles([url], in: nil)
                let pages = id.flatMap { try? library.store.load($0) }?.pages.count ?? 0
                print("[OpenInk] import \(url.lastPathComponent): \(id == nil ? "FAIL \(library.errorMessage ?? "")" : "\(pages) pages") in \(ContinuousClock.now - started)")
            }
        }
    }

    // MARK: Moving

    /// What selection mode has picked, for the folder picker.
    private func selectionMoveRequest() -> MoveRequest {
        MoveRequest(notes: Array(picking.notes), folders: Array(picking.folders), fromSelection: true)
    }

    /// Moves what the folder picker (or a new folder made for it) was opened for.
    private func moveItems(_ request: MoveRequest, to destination: UUID?) {
        let plan = library.move(notes: request.notes, folders: request.folders, to: destination)
        if !plan.refused.isEmpty {
            library.errorMessage = String(localized: "폴더를 그 폴더 자신이나 안에 있는 폴더로 옮길 수 없습니다.")
        }
        if request.fromSelection { withAnimation { picking = GridSelection() } }
    }

    /// Notes and folders dropped on a folder (nil: All Notes, the top level).
    /// Dragging picked items ends selection mode once they've moved.
    private func drop(_ strings: [String], into destination: UUID?) -> Bool {
        let items = LibraryDrag.parse(strings)
        let plan = library.move(notes: items.notes, folders: items.folders, to: destination)
        if !plan.isEmpty, picking.isActive, picking.containsAny(notes: items.notes, folders: items.folders) {
            withAnimation { picking = GridSelection() }
        }
        return !plan.isEmpty
    }

    /// Notes and folders dropped on a grid card: into a folder (the middle
    /// of a folder card), or just before or after the card in the open
    /// place's manual order (its edges; decision 0030).
    @discardableResult
    private func dropOnCard(_ strings: [String], target: LibraryEntry.ID, zone: LibraryDropZone) -> Bool {
        switch zone {
        case .into:
            guard case .folder(let id) = target else { return false }
            return drop(strings, into: id)
        case .before, .after:
            let items = LibraryDrag.parse(strings)
            let (arranged, refused) = withAnimation(.snappy) {
                library.arrange(notes: items.notes, folders: items.folders, in: currentFolder,
                                beside: target, after: zone == .after)
            }
            if !refused.isEmpty {
                library.errorMessage = String(localized: "폴더를 그 폴더 자신이나 안에 있는 폴더로 옮길 수 없습니다.")
            }
            if arranged, picking.isActive, picking.containsAny(notes: items.notes, folders: items.folders) {
                withAnimation { picking = GridSelection() }
            }
            return arranged
        }
    }

    private var currentFolder: UUID? {
        if case .folder(let id) = selection { id } else { nil }
    }

    /// The editor gets the whole screen; the note gets a tab (or its tab is selected).
    private func open(_ id: UUID) {
        tabs.open(id)
        withAnimation { showsNotes = true }
    }

    /// The note beside the one already open, side by side.
    private func openBeside(_ id: UUID) {
        guard let left = tabs.left, left != id else { return open(id) }
        tabs.split(with: id)
        withAnimation { showsNotes = true }
    }

    private func create(_ kind: NoteKind) {
        if let id = library.create(kind, in: currentFolder) {
            if selection == .favorites { selection = .all }
            open(id)
        }
    }

    // MARK: Name prompts

    enum NamePrompt {
        /// `opens`: show the new folder; `moving`: move these into it.
        case newFolder(parent: UUID?, moving: MoveRequest? = nil, opens: Bool = false)
        case renameFolder(Folder)
        case renameNote(NoteMetadata)
        case tags(NoteMetadata)

        var title: String {
            switch self {
            case .newFolder: String(localized: "새 폴더")
            case .renameFolder: String(localized: "폴더 이름 변경")
            case .renameNote: String(localized: "이름 변경")
            case .tags: String(localized: "태그")
            }
        }

        var placeholder: String {
            switch self {
            case .newFolder, .renameFolder: String(localized: "폴더 이름")
            case .renameNote: String(localized: "제목")
            case .tags: String(localized: "수업, 중요")
            }
        }

        var confirm: String {
            switch self {
            case .newFolder: String(localized: "만들기")
            case .renameFolder, .renameNote: String(localized: "변경")
            case .tags: String(localized: "저장")
            }
        }
    }

    private func ask(_ new: NamePrompt, text: String = "") {
        promptText = text
        prompt = new
    }

    /// `customize`: open the Customize sheet for a new folder.
    private func commitPrompt(customize: Bool = false) {
        switch prompt {
        case .newFolder(let parent, let items, let opens):
            if let folder = library.createFolder(named: promptText, in: parent) {
                if let items { moveItems(items, to: folder.id) } else if opens { selection = .folder(folder.id) }
                if customize { styling = folder }
            }
        case .renameFolder(let folder):
            library.renameFolder(folder.id, to: promptText)
        case .renameNote(let note):
            library.rename(note.id, to: promptText)
        case .tags(let note):
            library.setTags(note.id, to: Tags.parse(promptText))
        case nil:
            break
        }
    }
}

func isPresent<T>(_ binding: Binding<T?>) -> Binding<Bool> {
    binding.isPresent
}

private extension Optional {
    /// Present or not; setting false clears it. Lets a binding to an optional
    /// drive `isPresented:` through a key path instead of capturing closures.
    var isPresent: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}

// MARK: - Sidebar

private struct LibrarySidebar: View {
    let library: Library
    @Binding var selection: LibrarySelection?
    let onNewFolder: (UUID?) -> Void
    let onRenameFolder: (Folder) -> Void
    let onMoveFolder: (Folder) -> Void
    let onStyleFolder: (Folder) -> Void
    let onDeleteFolder: (Folder) -> Void
    /// Dragged notes or folders dropped on a folder (nil: All Notes).
    let onDrop: ([String], UUID?) -> Bool
    /// Folders whose subfolders are hidden in this window, "id,id,…". A
    /// view setting only; nothing in the notes changes.
    @SceneStorage("collapsedFolders") private var collapsedText = ""

    var body: some View {
        List(selection: $selection) {
            Section {
                row(String(localized: "모든 노트"), systemImage: "note.text", count: library.notes.count)
                    .tag(LibrarySelection.all)
                    .dropDestination(for: String.self) { strings, _ in _ = onDrop(strings, nil) }
                // Every note in one list, last edited first: the old All Notes view.
                Label("최근", systemImage: "clock")
                    .tag(LibrarySelection.recents)
                row(String(localized: "즐겨찾기"), systemImage: "star", count: library.notes.count(where: \.isFavorite))
                    .tag(LibrarySelection.favorites)
            }

            Section("폴더") {
                ForEach(library.folderTree(collapsed: collapsed), id: \.folder.id) { item in
                    folderRow(item.folder, depth: item.depth)
                }
                Button { onNewFolder(nil) } label: {
                    Label("새 폴더", systemImage: "folder.badge.plus")
                        .foregroundStyle(.tint)
                }
            }

            if !library.trash.isEmpty {
                Section {
                    row(String(localized: "최근 삭제됨"), systemImage: "trash", count: library.trash.count)
                        .tag(LibrarySelection.trash)
                }
            }

            let tags = library.tagCounts
            if !tags.isEmpty {
                Section("태그") {
                    ForEach(tags, id: \.tag) { item in
                        row(item.tag, systemImage: "number", count: item.count)
                            .tag(LibrarySelection.tag(item.tag))
                    }
                }
            }
        }
        .navigationTitle("OpenInk")
        // A folder opened from the grid or a breadcrumb shows in the sidebar.
        .onChange(of: selection) { _, selection in
            guard case .folder(let id) = selection else { return }
            let ancestors = Set(library.folders.path(to: id).dropLast().map(\.id))
            if !collapsed.isDisjoint(with: ancestors) { collapsed = collapsed.subtracting(ancestors) }
        }
    }

    private var collapsed: Set<UUID> {
        get { Set(collapsedText.split(separator: ",").compactMap { UUID(uuidString: String($0)) }) }
        nonmutating set { collapsedText = newValue.map(\.uuidString).sorted().joined(separator: ",") }
    }

    private func row(_ title: String, systemImage: String, count: Int) -> some View {
        Label(title, systemImage: systemImage)
            .badge(count)
    }

    private func folderRow(_ folder: Folder, depth: Int) -> some View {
        let isOpen = !collapsed.contains(folder.id)
        return HStack(spacing: 2) {
            if library.folders.hasChildren(folder.id) {
                Button {
                    withAnimation { collapsed = isOpen ? collapsed.union([folder.id]) : collapsed.subtracting([folder.id]) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 22, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel(isOpen ? Text("접기") : Text("펼치기"))
            } else {
                Color.clear.frame(width: 22, height: 1)
            }
            FolderLabel(folder)
        }
        .badge(library.noteCount(in: folder.id))
        .padding(.leading, CGFloat(depth) * 18)
        .tag(LibrarySelection.folder(folder.id))
        .draggable(LibraryDrag.payload(notes: [UUID](), folders: [folder.id])) {
            FolderLabel(folder)
                .padding(10)
                .background(.regularMaterial, in: .rect(cornerRadius: 10))
        }
        .dropDestination(for: String.self) { strings, _ in _ = onDrop(strings, folder.id) }
        .contextMenu {
            Button { onNewFolder(folder.id) } label: {
                Label("하위 폴더 만들기", systemImage: "folder.badge.plus")
            }
            Button { onRenameFolder(folder) } label: {
                Label("이름 변경", systemImage: "pencil")
            }
            Button { onStyleFolder(folder) } label: {
                Label("꾸미기…", systemImage: "paintpalette")
            }
            Button { onMoveFolder(folder) } label: {
                Label("폴더로 이동…", systemImage: "folder")
            }
            Divider()
            Button(role: .destructive) { onDeleteFolder(folder) } label: {
                Label("폴더 삭제", systemImage: "trash")
            }
        }
    }
}

// MARK: - Grid

private struct NoteGrid: View {
    let library: Library
    let selection: LibrarySelection
    @Binding var search: String
    /// Selection mode: tapping cards picks them instead of opening them.
    @Binding var picking: GridSelection
    let onOpen: (UUID) -> Void
    /// Opens the note beside the note already open; nil when no note is open.
    var onOpenBeside: ((UUID) -> Void)? = nil
    let onCreate: (NoteKind) -> Void
    let onImportPDF: () -> Void
    let onNewPageNote: () -> Void
    /// Shows a folder (nil: All Notes).
    let onSelectFolder: (UUID?) -> Void
    let onRename: (NoteMetadata) -> Void
    let onEditTags: (NoteMetadata) -> Void
    let onDelete: (NoteMetadata) -> Void
    /// Opens the folder picker for these notes or folders.
    let onMove: (MoveRequest) -> Void
    /// Opens the folder picker for what's picked.
    let onMoveSelection: () -> Void
    /// Asks for a name and makes a folder in the first one (nil: top level),
    /// moving the second's items into it when given.
    let onNewFolder: (UUID?, MoveRequest?) -> Void
    let onRenameFolder: (Folder) -> Void
    let onStyleFolder: (Folder) -> Void
    let onDeleteFolder: (Folder) -> Void
    let onDeleteSelection: () -> Void
    let onDrop: ([String], UUID?) -> Bool
    /// Dragged items dropped on a card: into it (a folder's middle) or before
    /// or after it in manual order (its edges).
    let onDropOnCard: ([String], LibraryEntry.ID, LibraryDropZone) -> Bool

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 28)]
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some View {
        // All Notes and folders show their folders and notes together
        // (Finder-like); the other lists and searches show notes.
        let items = library.items(for: selection, search: search)
        let arranging = isPlace && search.isEmpty && library.sort == .manual
        Group {
            if items.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            // In manual order: the cards before and after, for Move Earlier/Later.
                            let neighbors = arranging ? Neighbors(earlier: index > 0 ? items[index - 1].id : nil,
                                                                  later: index + 1 < items.count ? items[index + 1].id : nil) : nil
                            switch item {
                            case .folder(let folder):
                                folderCell(folder, arranging: arranging, neighbors: neighbors)
                            case .note(let note):
                                if selection == .trash {
                                    trashCard(note)
                                } else {
                                    noteCell(note, arranging: arranging, neighbors: neighbors)
                                }
                            }
                        }
                    }
                    .padding(32)
                    .animation(.snappy, value: items.map(\.id))
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { breadcrumb }
        .navigationTitle(picking.isActive ? pickingTitle : title)
        .searchable(text: $search, placement: .toolbar, prompt: "제목·손글씨·PDF 검색")
        .toolbar { toolbarContent(items: items) }
    }

    /// All Notes or a folder: a place with folders and notes in it, rather
    /// than a list of notes.
    private var isPlace: Bool {
        switch selection {
        case .all, .folder: true
        default: false
        }
    }

    /// The cards on either side of one in manual order.
    struct Neighbors {
        var earlier: LibraryEntry.ID?
        var later: LibraryEntry.ID?
    }

    /// Move Earlier / Move Later: the same placement as dropping the card on
    /// the edge of its neighbor, for people who can't drag (menu and VoiceOver).
    private func nudge(_ id: LibraryEntry.ID, _ neighbors: Neighbors, earlier: Bool) {
        guard let target = earlier ? neighbors.earlier : neighbors.later else { return }
        let payload = switch id {
        case .note(let note): LibraryDrag.payload(notes: [note])
        case .folder(let folder): LibraryDrag.payload(notes: [UUID](), folders: [folder])
        }
        _ = onDropOnCard([payload], target, earlier ? .before : .after)
    }

    @ViewBuilder
    private func reorderButtons(_ id: LibraryEntry.ID, _ neighbors: Neighbors?) -> some View {
        if let neighbors {
            Button { nudge(id, neighbors, earlier: true) } label: {
                Label("앞으로 이동", systemImage: "arrow.backward")
            }
            .disabled(neighbors.earlier == nil)
            Button { nudge(id, neighbors, earlier: false) } label: {
                Label("뒤로 이동", systemImage: "arrow.forward")
            }
            .disabled(neighbors.later == nil)
            Divider()
        }
    }

    /// VoiceOver: what the card is, whether it's picked, and Move
    /// Earlier/Later in manual order.
    private func cardAccessibility(_ view: some View, id: LibraryEntry.ID, label: String, value: [String],
                                   picked: Bool?, neighbors: Neighbors?) -> some View {
        let state = picked.map { $0 ? String(localized: "선택됨") : String(localized: "선택 안 됨") }
        return view
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(Text(verbatim: (value + [state].compactMap { $0 }).joined(separator: ", ")))
            .accessibilityAddTraits(picked == true ? .isSelected : [])
            .accessibilityActions {
                if let neighbors {
                    if neighbors.earlier != nil {
                        Button("앞으로 이동") { nudge(id, neighbors, earlier: true) }
                    }
                    if neighbors.later != nil {
                        Button("뒤로 이동") { nudge(id, neighbors, earlier: false) }
                    }
                }
            }
    }

    private func noteCell(_ note: NoteMetadata, arranging: Bool, neighbors: Neighbors?) -> some View {
        let picked = picking.isActive ? picking.notes.contains(note.id) : nil
        let value = [note.updatedAt.formatted(date: .abbreviated, time: .shortened)]
            + (note.isFavorite ? [String(localized: "즐겨찾기")] : [])
        return cardAccessibility(noteButton(note, arranging: arranging, neighbors: neighbors), id: .note(note.id),
                                 label: note.title, value: value, picked: picked, neighbors: neighbors)
    }

    private func noteButton(_ note: NoteMetadata, arranging: Bool, neighbors: Neighbors?) -> some View {
        Button {
            if picking.isActive { picking.toggle(note: note.id) } else { onOpen(note.id) }
        } label: {
            NoteCard(note: note, thumbnailURL: library.store.thumbnailURL(for: note.id),
                     match: handwritingMatch(in: note),
                     selected: picking.isActive ? picking.notes.contains(note.id) : nil)
        }
        .buttonStyle(.plain)
        .draggable(dragPayload(note: note.id)) {
            NoteCard(note: note, thumbnailURL: library.store.thumbnailURL(for: note.id))
                .frame(width: 180)
                .overlay(alignment: .topLeading) { dragCount(for: note.id, isFolder: false) }
        }
        .modifier(CardDrop(isFolder: false, arranging: arranging) { onDropOnCard($0, .note(note.id), $1) })
        .contextMenu {
            reorderButtons(.note(note.id), neighbors)
            menu(for: note)
        }
    }

    private func folderCell(_ folder: Folder, arranging: Bool, neighbors: Neighbors?) -> some View {
        let picked = picking.isActive ? picking.folders.contains(folder.id) : nil
        let count = library.noteCount(in: folder.id)
        return cardAccessibility(folderButton(folder, arranging: arranging, neighbors: neighbors), id: .folder(folder.id),
                                 label: String(localized: "폴더") + ", " + folder.name,
                                 value: [String(localized: "노트 \(count)개")], picked: picked, neighbors: neighbors)
    }

    private func folderButton(_ folder: Folder, arranging: Bool, neighbors: Neighbors?) -> some View {
        Button {
            if picking.isActive { picking.toggle(folder: folder.id) } else { onSelectFolder(folder.id) }
        } label: {
            FolderCard(folder: folder, count: library.noteCount(in: folder.id),
                       selected: picking.isActive ? picking.folders.contains(folder.id) : nil)
        }
        .buttonStyle(.plain)
        .draggable(dragPayload(folder: folder.id)) {
            FolderCard(folder: folder, count: library.noteCount(in: folder.id))
                .frame(width: 160)
                .overlay(alignment: .topLeading) { dragCount(for: folder.id, isFolder: true) }
        }
        .modifier(CardDrop(isFolder: true, arranging: arranging) { onDropOnCard($0, .folder(folder.id), $1) })
        .contextMenu {
            reorderButtons(.folder(folder.id), neighbors)
            folderMenu(for: folder)
        }
    }

    /// A picked card drags everything picked; any other card drags itself.
    private func dragPayload(note: UUID? = nil, folder: UUID? = nil) -> String {
        if picking.isActive, note.map(picking.notes.contains) ?? folder.map(picking.folders.contains) ?? false {
            return LibraryDrag.payload(notes: picking.notes, folders: picking.folders)
        }
        return LibraryDrag.payload(notes: note.map { [$0] } ?? [], folders: folder.map { [$0] } ?? [])
    }

    @ViewBuilder
    private func dragCount(for id: UUID, isFolder: Bool) -> some View {
        let picked = isFolder ? picking.folders.contains(id) : picking.notes.contains(id)
        if picking.isActive, picked, picking.count > 1 {
            Text("\(picking.count)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.accentColor, in: .capsule)
                .padding(6)
        }
    }

    /// Where the open folder is: All Notes › … › this folder. Each step
    /// opens that folder and takes drops.
    @ViewBuilder
    private var breadcrumb: some View {
        if case .folder(let id) = selection, search.isEmpty {
            let path = library.folders.path(to: id)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    crumb(String(localized: "모든 노트"), folder: nil)
                    ForEach(path.dropLast()) { folder in
                        crumbSeparator
                        crumb(folder)
                    }
                    crumbSeparator
                    if let last = path.last {
                        crumbTitle(last)
                            .fontWeight(.semibold)
                    }
                }
                .font(.subheadline)
                .padding(.horizontal, 32)
                .padding(.vertical, 6)
            }
            .background(.background)
        }
    }

    private var crumbSeparator: some View {
        Image(systemName: "chevron.right")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tertiary)
    }

    private func crumb(_ title: String, folder: UUID?) -> some View {
        Button(title) { onSelectFolder(folder) }
            .buttonStyle(.borderless)
            .dropDestination(for: String.self) { strings, _ in _ = onDrop(strings, folder) }
    }

    private func crumb(_ folder: Folder) -> some View {
        Button { onSelectFolder(folder.id) } label: { crumbTitle(folder) }
            .buttonStyle(.borderless)
            .dropDestination(for: String.self) { strings, _ in _ = onDrop(strings, folder.id) }
    }

    /// A folder's name in the path; a folder with a color or icon shows it too.
    @ViewBuilder
    private func crumbTitle(_ folder: Folder) -> some View {
        let appearance = FolderAppearance(folder)
        if appearance.isPlain {
            Text(folder.name)
        } else {
            HStack(spacing: 4) {
                FolderIcon(appearance: appearance)
                Text(folder.name)
            }
        }
    }

    @ToolbarContentBuilder
    private func toolbarContent(items: [LibraryEntry]) -> some ToolbarContent {
        if picking.isActive {
            ToolbarItem(placement: .topBarLeading) {
                let notes = items.compactMap { if case .note(let note) = $0 { note } else { nil } }
                let subfolders = items.compactMap { if case .folder(let folder) = $0 { folder } else { nil } }
                let allPicked = picking.notes.isSuperset(of: notes.map(\.id))
                    && picking.folders.isSuperset(of: subfolders.map(\.id)) && !picking.isEmpty
                Button(allPicked ? String(localized: "선택 해제") : String(localized: "모두 선택")) {
                    if allPicked {
                        picking.notes = []
                        picking.folders = []
                    } else {
                        picking.notes = Set(notes.map(\.id))
                        picking.folders = Set(subfolders.map(\.id))
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("완료") { withAnimation { picking = GridSelection() } }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { onMoveSelection() } label: {
                    Label("폴더로 이동", systemImage: "folder")
                }
                .disabled(picking.isEmpty)
                Spacer()
                favoriteSelectionButton
                Spacer()
                Button(role: .destructive) { onDeleteSelection() } label: {
                    Label("삭제", systemImage: "trash")
                }
                // Deleting a folder moves its contents up; that stays a
                // one-folder action in its menu.
                .disabled(picking.notes.isEmpty || !picking.folders.isEmpty)
            }
        } else {
            ToolbarItemGroup(placement: .primaryAction) {
                if selection != .trash {
                    Button("선택") { withAnimation { picking = .starting() } }
                }
                // Recents is always last edited first.
                if selection != .recents { sortMenu }
                newNoteMenu
            }
        }
    }

    /// Favorites every picked note, or unfavorites them when all already are.
    private var favoriteSelectionButton: some View {
        let picked = library.notes.filter { picking.notes.contains($0.id) }
        let allFavorite = !picked.isEmpty && picked.allSatisfy(\.isFavorite)
        return Button { library.setFavorite(picking.notes, to: !allFavorite) } label: {
            if allFavorite {
                Label("즐겨찾기 해제", systemImage: "star.slash")
            } else {
                Label("즐겨찾기", systemImage: "star")
            }
        }
        .disabled(picked.isEmpty)
    }

    private var pickingTitle: String {
        picking.isEmpty ? String(localized: "항목 선택") : String(localized: "\(picking.count)개 선택됨")
    }

    /// The handwriting or PDF line that matched the search, when the title didn't.
    private func handwritingMatch(in note: NoteMetadata) -> NoteCard.Match? {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, !note.title.localizedStandardContains(query) else { return nil }
        let sources: [(String?, String)] = [(note.recognizedText, "scribble"), (note.pdfText, "doc.text"), (note.transcriptText, "waveform")]
        for (text, symbol) in sources {
            if let line = text?.split(separator: "\n").first(where: { $0.localizedStandardContains(query) }) {
                return NoteCard.Match(text: line.trimmingCharacters(in: .whitespaces), symbol: symbol)
            }
        }
        return nil
    }

    private var title: String {
        switch selection {
        case .all: String(localized: "모든 노트")
        case .recents: String(localized: "최근")
        case .favorites: String(localized: "즐겨찾기")
        case .folder(let id): library.folder(id)?.name ?? String(localized: "폴더")
        case .tag(let tag): "#\(tag)"
        case .trash: String(localized: "최근 삭제됨")
        }
    }

    private var currentFolder: UUID? {
        if case .folder(let id) = selection { id } else { nil }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if selection == .trash {
            ContentUnavailableView("최근 삭제된 노트가 없습니다", systemImage: "trash")
        } else if selection == .favorites {
            ContentUnavailableView(
                "즐겨찾기한 노트가 없습니다",
                systemImage: "star",
                description: Text("노트를 길게 눌러 즐겨찾기에 추가하세요.")
            )
        } else if currentFolder != nil {
            ContentUnavailableView {
                Label("이 폴더는 비어 있습니다", systemImage: "folder")
            } description: {
                Text("새 노트를 만들거나 노트와 폴더를 여기로 끌어 오세요.")
            } actions: {
                Button("무한 노트 만들기") { onCreate(.infinite) }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView {
                Label("노트가 없습니다", systemImage: "scribble.variable")
            } description: {
                Text("새 노트를 만들어 필기를 시작하세요.")
            } actions: {
                Button("무한 노트 만들기") { onCreate(.infinite) }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    /// A deleted note: restore or delete for good, no opening.
    private func trashCard(_ note: NoteMetadata) -> some View {
        let deletedAt = library.trash.first { $0.note.id == note.id }?.deletedAt ?? .now
        let daysLeft = max(Library.trashDays - (Calendar.current.dateComponents([.day], from: deletedAt, to: .now).day ?? 0), 0)
        return Menu {
            Button { library.restoreFromTrash(note.id) } label: {
                Label("복원", systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive) { library.deleteForever(note.id) } label: {
                Label("영구 삭제", systemImage: "trash")
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                NoteCard(note: note, thumbnailURL: library.store.trashedThumbnailURL(for: note.id))
                    .opacity(0.75)
                Text("\(daysLeft)일 후 영구 삭제")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func menu(for note: NoteMetadata) -> some View {
        if !picking.isActive {
            Button { withAnimation { picking = .starting(note: note.id) } } label: {
                Label("선택", systemImage: "checkmark.circle")
            }
        }
        Button { library.toggleFavorite(note.id) } label: {
            if note.isFavorite {
                Label("즐겨찾기 해제", systemImage: "star.slash")
            } else {
                Label("즐겨찾기", systemImage: "star")
            }
        }
        Button { onRename(note) } label: {
            Label("이름 변경", systemImage: "pencil")
        }
        Button { onEditTags(note) } label: {
            Label("태그…", systemImage: "number")
        }
        if let onOpenBeside {
            Button { onOpenBeside(note.id) } label: {
                Label("열린 노트 옆에 열기", systemImage: "rectangle.righthalf.inset.filled")
            }
        }
        if supportsMultipleWindows {
            Button { openWindow(id: "note", value: note.id) } label: {
                Label("새 창에서 열기", systemImage: "rectangle.split.2x1")
            }
            .disabled(library.openNotes.contains(note.id))
        }
        Menu {
            Button { library.move(note.id, to: nil) } label: {
                Label("폴더 밖으로", systemImage: note.folderID == nil ? "checkmark" : "tray")
            }
            .disabled(note.folderID == nil)
            ForEach(library.folderTree(), id: \.folder.id) { item in
                Button { library.move(note.id, to: item.folder.id) } label: {
                    let title = String(repeating: "    ", count: item.depth) + item.folder.name
                    if note.folderID != item.folder.id, let image = FolderAppearance(item.folder).menuImage {
                        Label { Text(title) } icon: { Image(uiImage: image) }
                    } else {
                        Label(title, systemImage: note.folderID == item.folder.id ? "checkmark" : "folder")
                    }
                }
                .disabled(note.folderID == item.folder.id)
            }
            Divider()
            // A new folder beside the note, with the note in it.
            Button { onNewFolder(note.folderID, MoveRequest(notes: [note.id])) } label: {
                Label("새 폴더…", systemImage: "folder.badge.plus")
            }
        } label: {
            Label("폴더로 이동", systemImage: "folder")
        }
        Button { library.duplicate(note.id) } label: {
            Label("복제", systemImage: "plus.square.on.square")
        }
        Divider()
        Button(role: .destructive) { onDelete(note) } label: {
            Label("삭제", systemImage: "trash")
        }
    }

    @ViewBuilder
    private func folderMenu(for folder: Folder) -> some View {
        if !picking.isActive {
            Button { withAnimation { picking = .starting(folder: folder.id) } } label: {
                Label("선택", systemImage: "checkmark.circle")
            }
        }
        Button { onNewFolder(folder.id, nil) } label: {
            Label("하위 폴더 만들기", systemImage: "folder.badge.plus")
        }
        Button { onRenameFolder(folder) } label: {
            Label("이름 변경", systemImage: "pencil")
        }
        Button { onStyleFolder(folder) } label: {
            Label("꾸미기…", systemImage: "paintpalette")
        }
        Button { onMove(MoveRequest(folders: [folder.id])) } label: {
            Label("폴더로 이동…", systemImage: "folder")
        }
        Divider()
        Button(role: .destructive) { onDeleteFolder(folder) } label: {
            Label("폴더 삭제", systemImage: "trash")
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("정렬", selection: Binding(get: { library.sort }, set: { library.sort = $0 })) {
                ForEach(LibrarySort.allCases) { sort in
                    Text(sort.label).tag(sort)
                }
            }
            if isPlace {
                if library.sort == .manual {
                    // Manual order mixes folders and notes freely.
                    Text("카드를 다른 카드의 가장자리로 끌어 순서를 바꾸세요.")
                } else {
                    Toggle("폴더 먼저 표시", isOn: Binding(get: { library.foldersFirst }, set: { library.foldersFirst = $0 }))
                }
            }
        } label: {
            Label("정렬", systemImage: "arrow.up.arrow.down")
        }
    }

    private var newNoteMenu: some View {
        Menu {
            Button { onCreate(.infinite) } label: {
                Label("무한 노트", systemImage: "square.dashed")
            }
            .keyboardShortcut("n", modifiers: .command)
            Button { onNewPageNote() } label: {
                Label("페이지 노트…", systemImage: "doc")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            Button { onCreate(.document) } label: {
                Label("새 문서", systemImage: "doc.richtext")
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button { onImportPDF() } label: {
                Label("가져오기 (PDF·이미지·문서)", systemImage: "square.and.arrow.down")
            }
            if selection == .all || currentFolder != nil {
                Divider()
                // Inside the open folder; at the top level from All Notes.
                Button { onNewFolder(currentFolder, nil) } label: {
                    Label("새 폴더", systemImage: "folder.badge.plus")
                }
            }
        } label: {
            Label("새 노트", systemImage: "plus")
        }
    }
}

private struct FolderCard: View {
    let folder: Folder
    let count: Int
    /// In selection mode: whether the card is picked (nil outside it).
    var selected: Bool? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FolderTile(appearance: FolderAppearance(folder))
                .overlay {
                    if selected == true {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let selected { SelectionMark(isSelected: selected) }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(.headline)
                    .lineLimit(1)
                Text("노트 \(count)개")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }
}

/// Takes notes and folders dropped on a grid card and shows where they'll
/// go while they hover: a bar in the gap before or after the card (manual
/// order), or an outline around a folder they'll go into
/// (`LibraryDropZone`, decision 0030). Cards that take no drop (a note
/// outside manual order) are left alone.
private struct CardDrop: ViewModifier {
    let isFolder: Bool
    let arranging: Bool
    let perform: ([String], LibraryDropZone) -> Bool
    @State private var width: CGFloat = 0
    @State private var zone: LibraryDropZone?

    func body(content: Content) -> some View {
        if isFolder || arranging {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .overlay { indicator }
                .onDrop(of: [.plainText], delegate: Delegate(width: width, isFolder: isFolder, arranging: arranging,
                                                             zone: $zone, perform: perform))
        } else {
            content
        }
    }

    @ViewBuilder
    private var indicator: some View {
        switch zone {
        case .into:
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.accentColor, lineWidth: 3)
                .background(Color.accentColor.opacity(0.08), in: .rect(cornerRadius: 14))
                .padding(-6)
                .allowsHitTesting(false)
        case .before, .after:
            // In the middle of the 28 pt gap between columns.
            Capsule()
                .fill(Color.accentColor)
                .frame(width: 4)
                .padding(.vertical, -4)
                .offset(x: zone == .before ? -16 : 16)
                .frame(maxWidth: .infinity, alignment: zone == .before ? .leading : .trailing)
                .allowsHitTesting(false)
        case nil:
            EmptyView()
        }
    }

    struct Delegate: DropDelegate {
        let width: CGFloat
        let isFolder: Bool
        let arranging: Bool
        @Binding var zone: LibraryDropZone?
        let perform: ([String], LibraryDropZone) -> Bool

        private func zone(at info: DropInfo) -> LibraryDropZone? {
            LibraryDropZone.zone(x: info.location.x, width: width, isFolder: isFolder, arranging: arranging)
        }

        func validateDrop(info: DropInfo) -> Bool {
            info.hasItemsConforming(to: [.plainText])
        }

        func dropEntered(info: DropInfo) {
            zone = zone(at: info)
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            let next = zone(at: info)
            if next != zone { withAnimation(.easeOut(duration: 0.12)) { zone = next } }
            return DropProposal(operation: next == nil ? .forbidden : .move)
        }

        func dropExited(info: DropInfo) {
            zone = nil
        }

        func performDrop(info: DropInfo) -> Bool {
            let landing = zone(at: info)
            zone = nil
            guard let landing else { return false }
            let providers = info.itemProviders(for: [.plainText])
            let perform = perform
            Task { @MainActor in
                let strings = await Self.strings(from: providers)
                if !strings.isEmpty { _ = perform(strings, landing) }
            }
            return true
        }

        /// The text each dragged item carries (`LibraryDrag`).
        @MainActor
        private static func strings(from providers: [NSItemProvider]) async -> [String] {
            var strings: [String] = []
            for provider in providers {
                let text: String? = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                        continuation.resume(returning: (object as? NSString).map { String($0) })
                    }
                }
                if let text { strings.append(text) }
            }
            return strings
        }
    }
}

// MARK: - Debug

#if DEBUG
extension LibraryView {
    /// `-debugUI librarySelecting` / `folderPicker`: the 수업 folder in
    /// selection mode with a subfolder and two notes picked (and the folder
    /// picker open for them). `librarySelect`: checks selecting and moving.
    /// `folderStyle`: checks folder colors and icons; `folderStyleEditor`:
    /// the Customize sheet for 수업. `libraryOrder`: checks the Finder-like
    /// grid, sorting and manual order.
    func runLibraryDebugUI() async {
        guard ["librarySelect", "librarySelecting", "folderPicker", "folderStyle", "folderStyleEditor", "libraryOrder"].contains(DebugLaunch.ui) else { return }
        guard DebugLaunch.sampleLibrary else {
            print("[OpenInk] library FAIL: needs -sampleLibrary (the real library is never changed)")
            return
        }
        try? await Task.sleep(for: .milliseconds(600))
        if DebugLaunch.ui == "librarySelect" { return checkLibrarySelect() }
        if DebugLaunch.ui == "libraryOrder" { return checkLibraryOrder() }
        if DebugLaunch.ui == "folderStyle" { return checkFolderStyle() }
        if DebugLaunch.ui == "folderStyleEditor" {
            guard let classes = library.folders.first(where: { $0.name == "수업" }) else { return }
            library.setFolderStyle(classes.id, color: FolderColorPreset.blue.hex, icon: .symbol("graduationcap"))
            selection = .folder(classes.id)
            try? await Task.sleep(for: .milliseconds(300))
            styling = library.folder(classes.id)
            print("[OpenInk] folder style editor open for \(classes.name)")
            return
        }
        guard let classes = library.folders.first(where: { $0.name == "수업" }) else { return }
        selection = .folder(classes.id)
        try? await Task.sleep(for: .milliseconds(300))
        picking = .starting()
        library.subfolders(of: classes.id).prefix(1).forEach { picking.toggle(folder: $0.id) }
        library.notes(for: .folder(classes.id)).prefix(2).forEach { picking.toggle(note: $0.id) }
        if DebugLaunch.ui == "folderPicker" {
            try? await Task.sleep(for: .milliseconds(300))
            moving = selectionMoveRequest()
        }
        print("[OpenInk] library UI \(DebugLaunch.ui ?? ""): \(picking.notes.count) notes, \(picking.folders.count) folders picked")
        // The new strings in the running language (for -AppleLanguages checks).
        let strings = [String(localized: "\(picking.count)개 선택됨"), GridSelection.summary(notes: picking.notes.count, folders: picking.folders.count),
                       String(localized: "선택"), String(localized: "모두 선택"), String(localized: "선택 해제"), String(localized: "항목 선택"),
                       String(localized: "폴더로 이동…"), String(localized: "새 폴더…"), String(localized: "만들고 이동"), String(localized: "현재 위치"),
                       String(localized: "노트 \(picking.notes.count)개를 삭제할까요?"), String(localized: "접기"), String(localized: "펼치기"),
                       String(localized: "선택됨"), String(localized: "선택 안 됨"), GridSelection.summary(notes: 0, folders: 2),
                       String(localized: "선택한 위치에 새 폴더를 만들고 그 안으로 옮깁니다."),
                       String(localized: "폴더를 그 폴더 자신이나 안에 있는 폴더로 옮길 수 없습니다.")]
        print("[OpenInk] library strings: \(strings.joined(separator: " | "))")
    }

    /// Runs selection mode, the folder picker's move, a new subfolder, a
    /// folder move, a refused move into a folder's own subfolder and a drop,
    /// through the same functions the buttons use; then rereads the library
    /// from disk and checks that exactly the expected folders changed.
    private func checkLibrarySelect() {
        library.reload()
        func folder(_ name: String) -> Folder? { library.folders.first { $0.name == name } }
        func note(_ title: String) -> NoteMetadata? { library.notes.first { $0.title == title } }
        guard let classes = folder("수업"), let math = folder("수학"), let physics = folder("물리"), let ideas = folder("아이디어"),
              let memo = note("회의 메모"), let calculus = note("미적분 정리"), let algebra = note("선형대수 3주차") else {
            print("[OpenInk] library FAIL: sample library is missing folders or notes")
            return
        }
        let notesBefore = library.notes
        let foldersBefore = library.folders
        var expectedNoteFolder = Dictionary(uniqueKeysWithValues: notesBefore.map { ($0.id, $0.folderID) })
        var expectedParent = Dictionary(uniqueKeysWithValues: foldersBefore.map { ($0.id, $0.parentID) })
        var problems: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { problems.append(what) } }

        // 1. Pick two notes (one at the top level, one in 수학) and move them
        //    to 아이디어 as the folder picker's Move button does. Recents
        //    lists both (All Notes shows only the top level).
        selection = .recents
        expect(library.items(for: .recents).contains { $0.id == .note(calculus.id) }
               && !library.items(for: .all).contains { $0.id == .note(calculus.id) }, "recents/home")
        picking = .starting()
        picking.toggle(note: memo.id)
        picking.toggle(note: calculus.id)
        let request = selectionMoveRequest()
        expect(request.notes.count == 2 && request.folders.isEmpty && request.fromSelection, "request \(request.notes.count)")
        moveItems(request, to: ideas.id)
        expectedNoteFolder[memo.id] = ideas.id
        expectedNoteFolder[calculus.id] = ideas.id
        expect(!picking.isActive && picking.isEmpty, "selection mode still on")

        // 2. A folder made inside 수업 from the grid's New Folder (name prompt).
        ask(.newFolder(parent: classes.id))
        promptText = "중간고사"
        commitPrompt()
        let exam = folder("중간고사")
        expect(exam?.parentID == classes.id, "new folder parent \(String(describing: exam?.parentID))")
        expect(selection == .recents, "new folder from the grid changed the selection")
        if let exam { expectedParent[exam.id] = classes.id }

        // 3. Pick the 물리 folder and move it into 아이디어.
        picking = .starting(folder: physics.id)
        moveItems(selectionMoveRequest(), to: ideas.id)
        expectedParent[physics.id] = ideas.id

        // 4. 수업 can't go into 수학, which is inside it: the picker doesn't
        //    offer it and the move is refused.
        let targets = library.folders.moveTargets(forMoving: [classes.id])
        expect(!targets.contains(math.id) && !targets.contains(classes.id) && targets.contains(ideas.id), "picker targets")
        let refused = library.move(notes: [UUID](), folders: [classes.id], to: math.id)
        expect(refused.isEmpty && refused.refused == [classes.id], "into own subtree not refused")

        // 5. Drag a note and the 수학 folder together onto All Notes.
        let dropped = drop([LibraryDrag.payload(notes: [algebra.id], folders: [math.id])], into: nil)
        expect(dropped, "drop returned false")
        expectedNoteFolder[algebra.id] = nil as UUID?
        expectedParent[math.id] = nil as UUID?

        // 6. Read everything back from disk.
        library.reload()
        expect(library.notes.count == notesBefore.count, "note count \(library.notes.count)/\(notesBefore.count)")
        expect(library.folders.count == foldersBefore.count + 1, "folder count \(library.folders.count)")
        for old in notesBefore {
            guard let now = library.notes.first(where: { $0.id == old.id }) else { problems.append("lost \(old.title)"); continue }
            let wanted = expectedNoteFolder[old.id] ?? nil
            expect(now.folderID == wanted, "\(old.title) folder")
            expect(now.title == old.title && now.isFavorite == old.isFavorite && now.tags == old.tags
                   && now.updatedAt == old.updatedAt, "\(old.title) changed")
        }
        for old in library.folders {
            let wanted = expectedParent[old.id] ?? nil
            expect(old.parentID == wanted, "\(old.name) parent")
        }
        expect(foldersBefore.allSatisfy { old in library.folder(old.id)?.name == old.name }, "folder names")
        let moved = "memo/calculus → 아이디어 \(library.notes.filter { $0.folderID == ideas.id }.count) notes, 물리 → \(library.folder(physics.id)?.parentID == ideas.id ? "아이디어" : "?"), 중간고사 in 수업 \(exam?.parentID == classes.id), refused \(refused.refused.count), drop \(dropped)"
        print("[OpenInk] library \(problems.isEmpty ? "PASS" : "FAIL"): \(moved)\(problems.isEmpty ? "" : "; " + problems.joined(separator: ", "))")
        selection = .folder(ideas.id)
    }

    /// Gives 수업 a preset color and a symbol, 수학 a custom color and an
    /// emoji, and styles then clears 아이디어, through `setFolderStyle` as the
    /// Customize sheet does; rereads the library from disk and checks the
    /// values, that nothing else changed, and what the sidebar, cards,
    /// pickers and menus would show.
    private func checkFolderStyle() {
        library.reload()
        func folder(_ name: String) -> Folder? { library.folders.first { $0.name == name } }
        guard let classes = folder("수업"), let math = folder("수학"), let ideas = folder("아이디어"), let physics = folder("물리") else {
            print("[OpenInk] folder style FAIL: sample library is missing folders")
            return
        }
        let notesBefore = library.notes
        let foldersBefore = library.folders
        var problems: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { problems.append(what) } }

        let preset = FolderColorPreset.blue.hex
        let custom = UIColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1).hexRGBA
        library.setFolderStyle(classes.id, color: preset, icon: .symbol("graduationcap"))
        library.setFolderStyle(math.id, color: custom, icon: .emoji("📐"))
        library.setFolderStyle(ideas.id, color: FolderColorPreset.yellow.hex, icon: .symbol("lightbulb"))
        library.setFolderStyle(ideas.id, color: nil, icon: nil)
        library.reload()

        let classesNow = library.folder(classes.id), mathNow = library.folder(math.id), ideasNow = library.folder(ideas.id)
        expect(classesNow?.color == preset && classesNow?.icon == .symbol("graduationcap"), "수업 style \(String(describing: classesNow?.color))")
        expect(mathNow?.color == custom && mathNow?.icon == .emoji("📐"), "수학 style \(String(describing: mathNow?.color))")
        expect(ideasNow?.color == nil && ideasNow?.icon == nil, "아이디어 not cleared")
        expect(library.folder(physics.id) == physics, "물리 changed")
        expect(library.folders.count == foldersBefore.count, "folder count")
        for old in foldersBefore {
            let now = library.folder(old.id)
            expect(now?.name == old.name && now?.parentID == old.parentID && now?.createdAt == old.createdAt, "\(old.name) changed")
        }
        expect(library.notes.count == notesBefore.count, "note count")
        for old in notesBefore {
            expect(library.notes.first { $0.id == old.id } == old, "\(old.title) changed")
        }

        // What the views read: the sidebar and pickers (FolderLabel over the
        // folder tree), cards (FolderTile's appearance) and menus.
        let tree = library.folderTree()
        func label(_ id: UUID) -> FolderAppearance? { tree.first { $0.folder.id == id }.map { FolderLabel($0.folder).appearance } }
        let classesLook = label(classes.id), mathLook = label(math.id), ideasLook = label(ideas.id)
        expect(classesLook?.symbol == "graduationcap" && classesLook?.color == preset && classesLook?.emoji == nil, "수업 appearance")
        expect(mathLook?.emoji == "📐" && mathLook?.color == custom && mathLook?.listSymbol == "folder.fill", "수학 appearance")
        expect(ideasLook?.isPlain == true && ideasLook?.listSymbol == "folder", "아이디어 appearance")
        expect(classesNow.map(FolderAppearance.init) == classesLook, "card and sidebar differ")
        expect(classesLook?.menuImage != nil && mathLook?.menuImage != nil && ideasLook?.menuImage == nil, "menu images")
        expect(FolderAppearance(color: "nonsense", icon: .symbol("no.such.symbol.anywhere")).isPlain, "bad values not plain")

        let missing = LibraryIconCatalog.all.map(\.symbol).filter { UIImage(systemName: $0) == nil }
        expect(missing.isEmpty, "missing symbols \(missing)")
        expect(Set(FolderColorPreset.allCases.map(\.hex)).count == 12 && FolderColorPreset.allCases.allSatisfy { UIColor(hexRGBA: $0.hex) != nil }, "presets")

        let summary = "수업 \(classesNow?.color ?? "-") \(String(describing: classesNow?.icon)), 수학 \(mathNow?.color ?? "-") \(String(describing: mathNow?.icon)), 아이디어 cleared \(ideasNow?.color == nil && ideasNow?.icon == nil), symbols \(LibraryIconCatalog.all.count) (missing \(missing.count))"
        print("[OpenInk] folder style \(problems.isEmpty ? "PASS" : "FAIL"): \(summary)\(problems.isEmpty ? "" : "; " + problems.joined(separator: ", "))")
        // The new strings in the running language (for -AppleLanguages checks).
        let strings = [String(localized: "폴더 꾸미기"), String(localized: "꾸미기…"), String(localized: "만들고 꾸미기…"), String(localized: "아이콘"),
                       String(localized: "기본 아이콘"), String(localized: "이모지"), String(localized: "아이콘 검색"), String(localized: "색 없음"),
                       String(localized: "사용자 지정 색"), String(localized: "일치하는 아이콘이 없습니다"), String(localized: "미리 보기")]
            + LibraryIconCatalog.Category.allCases.map(\.label) + FolderColorPreset.allCases.map(\.label)
        print("[OpenInk] folder style strings: \(strings.joined(separator: " | "))")
        selection = .folder(classes.id)
    }

    /// The Finder-like grid (decision 0030): All Notes shows top-level
    /// folders and loose notes (and a note whose folder is gone), a folder
    /// its subfolders and notes; each criterion orders folders and notes,
    /// with and without folders first; manual reorders made through the
    /// card drop handler survive rereading the library from disk; a drop on
    /// a folder's middle still moves into it; Recents lists every note.
    /// The sort settings are put back afterwards.
    private func checkLibraryOrder() {
        let savedSort = library.sort, savedFoldersFirst = library.foldersFirst
        defer {
            library.sort = savedSort
            library.foldersFirst = savedFoldersFirst
        }
        // A note whose folder was deleted on another device.
        var orphan = Note(title: "길 잃은 노트", kind: .infinite, folderID: UUID())
        orphan.updatedAt = .now.addingTimeInterval(-30 * 86_400)
        try? library.store.save(orphan)
        library.reload()
        func folder(_ name: String) -> Folder? { library.folders.first { $0.name == name } }
        func note(_ title: String) -> NoteMetadata? { library.notes.first { $0.title == title } }
        guard let classes = folder("수업"), let math = folder("수학"), let physics = folder("물리"), let ideas = folder("아이디어"),
              let memo = note("회의 메모"), let notice = note("수업 공지") else {
            print("[OpenInk] library order FAIL: sample library is missing folders or notes")
            return
        }
        var problems: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { problems.append(what) } }
        func ids(_ items: [LibraryEntry]) -> Set<LibraryEntry.ID> { Set(items.map(\.id)) }

        // 1. Places: All Notes and a folder, folders and notes together.
        let home = library.items(for: .all)
        expect(ids(home) == [.folder(classes.id), .folder(ideas.id), .note(memo.id), .note(orphan.id)], "home \(home.map(\.name))")
        let inClasses = library.items(for: .folder(classes.id))
        let classNotes = library.notes.filter { $0.folderID == classes.id }
        expect(ids(inClasses) == Set([LibraryEntry.ID.folder(math.id), .folder(physics.id)] + classNotes.map { .note($0.id) }),
               "수업 \(inClasses.map(\.name))")
        expect(library.items(for: .all, search: "미적분").map(\.name).contains("미적분 정리"), "search below home")

        // 2. Each criterion, with and without folders first.
        let dates = LibraryOrder.folderDates(notes: library.notes, folders: library.folders)
        func edited(_ item: LibraryEntry) -> Date {
            switch item {
            case .folder(let folder):
                let scope = library.folders.subtree(of: folder.id)
                return library.notes.filter { $0.folderID.map(scope.contains) ?? false }.map(\.updatedAt).max() ?? folder.createdAt
            case .note(let note): return note.updatedAt
            }
        }
        func inOrder(_ a: LibraryEntry, _ b: LibraryEntry, _ sort: LibrarySort) -> Bool {
            switch sort {
            case .updated: edited(a) >= edited(b)
            case .created: a.createdAt >= b.createdAt
            case .title: a.name.localizedStandardCompare(b.name) != .orderedDescending
            case .manual: true
            }
        }
        var orders: [String] = []
        for sort in [LibrarySort.updated, .created, .title] {
            for foldersFirst in [true, false] {
                library.sort = sort
                library.foldersFirst = foldersFirst
                for place in [LibrarySelection.all, .folder(classes.id)] {
                    let items = library.items(for: place)
                    let groups = foldersFirst ? [items.filter(\.isFolder), items.filter { !$0.isFolder }] : [items]
                    if foldersFirst { expect(items == groups[0] + groups[1], "\(sort) folders not first") }
                    for group in groups {
                        expect(zip(group, group.dropFirst()).allSatisfy { inOrder($0, $1, sort) }, "\(sort) \(foldersFirst) \(group.map(\.name))")
                    }
                }
                orders.append("\(sort.rawValue)\(foldersFirst ? "+f" : ""): \(library.items(for: .folder(classes.id)).map(\.name).joined(separator: ","))")
            }
        }
        // Mixed when folders aren't first: by name, 물리 sits among the notes of 수업.
        library.sort = .title
        library.foldersFirst = false
        let mixed = library.items(for: .folder(classes.id))
        expect(mixed.filter(\.isFolder) + mixed.filter { !$0.isFolder } != mixed, "folders not mixed \(mixed.map(\.name))")
        expect(dates[classes.id] == edited(.folder(classes)), "folder date")

        // 3. Manual order through the card drop handler: the last item of
        //    수업 before the first, then 물리 after 수업 공지, then two items at once.
        library.sort = .manual
        selection = .folder(classes.id)
        let before = library.items(in: classes.id, by: .manual)
        guard before.count >= 4, let first = before.first, let last = before.last else {
            print("[OpenInk] library order FAIL: 수업 has too few items")
            return
        }
        func payload(_ item: LibraryEntry) -> String {
            switch item {
            case .folder(let folder): LibraryDrag.payload(notes: [UUID](), folders: [folder.id])
            case .note(let note): LibraryDrag.payload(notes: [note.id])
            }
        }
        expect(dropOnCard([payload(last)], target: first.id, zone: .before), "reorder 1 refused")
        var expected = [last] + before.dropLast()
        expect(dropOnCard([payload(.folder(physics))], target: .note(notice.id), zone: .after), "reorder 2 refused")
        expected.removeAll { $0.id == .folder(physics.id) }
        expected.insert(.folder(physics), at: expected.firstIndex { $0.id == .note(notice.id) }! + 1)
        // Two picked items (the 2nd and 4th) dragged together to the end.
        let pair = [expected[1], expected[3]]
        picking = .starting()
        for item in pair {
            switch item {
            case .folder(let folder): picking.toggle(folder: folder.id)
            case .note(let note): picking.toggle(note: note.id)
            }
        }
        let pairPayload = LibraryDrag.payload(notes: picking.notes, folders: picking.folders)
        expect(dropOnCard([pairPayload], target: expected.last!.id, zone: .after), "reorder 3 refused")
        expect(!picking.isActive, "selection mode still on after reorder")
        expected.removeAll { item in pair.contains { $0.id == item.id } }
        expected += pair
        let ranked = library.notes.filter { $0.rank != nil }.count + library.folders.filter { $0.rank != nil }.count
        library.reload()
        let after = library.items(in: classes.id, by: .manual).map(\.id)
        expect(after == expected.map(\.id), "manual order after reload \(library.items(in: classes.id, by: .manual).map(\.name))")
        // Switching criterion and back keeps the arrangement.
        library.sort = .title
        library.sort = .manual
        expect(library.items(for: .folder(classes.id)).map(\.id) == after, "manual order lost")

        // 4. A drop on the middle of a folder card still moves into it, and
        //    a note new to 수업 goes on top of its manual order.
        expect(dropOnCard([LibraryDrag.payload(notes: [memo.id])], target: .folder(math.id), zone: .into), "drop into refused")
        library.reload()
        expect(library.notes.first { $0.id == memo.id }?.folderID == math.id, "회의 메모 not moved into 수학")
        expect(dropOnCard([LibraryDrag.payload(notes: [memo.id])], target: .folder(classes.id), zone: .into), "drop into 수업 refused")
        library.reload()
        expect(library.notes.first { $0.id == memo.id }?.folderID == classes.id, "회의 메모 not moved into 수업")
        expect(library.items(in: classes.id, by: .manual).first?.id == .note(memo.id), "arrival not on top")
        let created = library.create(.infinite, in: classes.id)
        expect(created.map { library.items(in: classes.id, by: .manual).first?.id == .note($0) } ?? false, "new note not on top")

        // 5. Move Earlier / Move Later (menu and VoiceOver): the card goes
        //    to its neighbor's leading or trailing edge, as the grid's nudge does.
        var current = library.items(in: classes.id, by: .manual)
        let nudged = current[2]
        expect(dropOnCard([payload(nudged)], target: current[1].id, zone: .before), "move earlier refused")
        current = library.items(in: classes.id, by: .manual)
        expect(current[1].id == nudged.id, "move earlier")
        expect(dropOnCard([payload(current[1])], target: current[2].id, zone: .after), "move later refused")
        library.reload()
        expect(library.items(in: classes.id, by: .manual)[2].id == nudged.id, "move later")

        // 6. Deleting 수학 (with a subfolder made for it) moves its notes
        //    and subfolder up into 수업, on top of its manual order in their
        //    old order; nothing else changes.
        let drill = library.createFolder(named: "연습", in: math.id)
        let inner = library.items(in: math.id, by: .manual).map(\.id)
        let outerBefore = library.items(in: classes.id, by: .manual).map(\.id).filter { $0 != .folder(math.id) }
        let notesBefore = library.notes, foldersBefore = library.folders
        library.deleteFolder(math.id)
        library.reload()
        let outerAfter = library.items(in: classes.id, by: .manual).map(\.id)
        expect(drill != nil && inner.count >= 3, "수학 contents \(inner.count)")
        expect(outerAfter == inner + outerBefore, "after delete \(library.items(in: classes.id, by: .manual).map(\.name))")
        expect(library.folder(math.id) == nil && library.folders.count == foldersBefore.count - 1, "folder not deleted")
        let movedUp = Set(inner)
        for old in notesBefore {
            guard let now = library.notes.first(where: { $0.id == old.id }) else { problems.append("lost \(old.title)"); continue }
            if movedUp.contains(.note(old.id)) {
                expect(now.folderID == classes.id && now.title == old.title && now.updatedAt == old.updatedAt, "\(old.title) moved up")
            } else {
                // (Recognized text may arrive meanwhile from the background indexer.)
                expect(now.folderID == old.folderID && now.rank == old.rank && now.title == old.title
                       && now.updatedAt == old.updatedAt && now.isFavorite == old.isFavorite && now.tags == old.tags, "\(old.title) changed")
            }
        }
        for old in foldersBefore where old.id != math.id {
            let now = library.folder(old.id)
            if movedUp.contains(.folder(old.id)) {
                expect(now?.parentID == classes.id && now?.name == old.name, "\(old.name) moved up")
            } else {
                expect(now == old, "\(old.name) changed")
            }
        }

        // 7. A refused drop on a card's edge (수업 into 물리, inside it) says
        //    so; a note restored from Recently Deleted goes on top again.
        selection = .folder(physics.id)
        if let mechanics = library.notes.first(where: { $0.folderID == physics.id }) {
            library.errorMessage = nil
            _ = dropOnCard([LibraryDrag.payload(notes: [UUID](), folders: [classes.id])], target: .note(mechanics.id), zone: .before)
            expect(library.errorMessage == String(localized: "폴더를 그 폴더 자신이나 안에 있는 폴더로 옮길 수 없습니다."), "refused drop silent")
            expect(library.folder(classes.id)?.parentID == nil, "수업 moved into 물리")
            library.errorMessage = nil
        } else {
            problems.append("물리 has no note")
        }
        selection = .folder(classes.id)
        let restoring = library.items(in: classes.id, by: .manual)[3]
        if case .note(let restored) = restoring {
            library.delete(restored.id)
            library.restoreFromTrash(restored.id)
            library.reload()
            expect(library.items(in: classes.id, by: .manual).first?.id == restoring.id, "restored note not on top")
        } else {
            problems.append("4th item of 수업 isn't a note")
        }

        // 8. Recents: every note, last edited first.
        let recents = library.notes(for: .recents)
        expect(recents.count == library.notes.count && zip(recents, recents.dropFirst()).allSatisfy { $0.updatedAt >= $1.updatedAt }, "recents")
        expect(library.items(for: .recents).allSatisfy { !$0.isFolder }, "recents shows folders")

        print("[OpenInk] library order \(problems.isEmpty ? "PASS" : "FAIL"): home \(home.count) items, 수업 \(inClasses.count), ranked \(ranked) items, manual \(library.items(in: classes.id, by: .manual).map(\.name).joined(separator: ",")), recents \(recents.count)\(problems.isEmpty ? "" : "; " + problems.joined(separator: ", "))")
        for line in orders { print("[OpenInk] library order \(line)") }
        // The new strings in the running language (for -AppleLanguages checks).
        let strings = LibrarySort.allCases.map(\.label) + [String(localized: "최근"), String(localized: "폴더 먼저 표시"),
                       String(localized: "이 폴더는 비어 있습니다"), String(localized: "새 노트를 만들거나 노트와 폴더를 여기로 끌어 오세요."),
                       String(localized: "카드를 다른 카드의 가장자리로 끌어 순서를 바꾸세요."),
                       String(localized: "앞으로 이동"), String(localized: "뒤로 이동")]
        print("[OpenInk] library order strings: \(strings.joined(separator: " | "))")
        // Counts in the running language, singular and plural.
        for n in [1, 2] {
            let counts = [String(localized: "노트 \(n)개"), String(localized: "폴더 \(n)개"), GridSelection.summary(notes: n, folders: n),
                          String(localized: "노트 \(n)개를 삭제할까요?"), String(localized: "\(n)개 선택됨"),
                          String(localized: "노트 \(n)개를 복원했습니다."), String(localized: "\(n)일 후 영구 삭제"),
                          String(localized: "최근 삭제됨에 \(n)일 동안 보관된 뒤 영구 삭제됩니다.")]
            print("[OpenInk] library order counts \(n): \(counts.joined(separator: " | "))")
        }
    }
}
#endif
