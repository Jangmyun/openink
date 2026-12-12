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
        .onChange(of: selection) { search = "" }
        .onChange(of: library.trash.isEmpty) { _, isEmpty in
            if isEmpty && selection == .trash { selection = .all }
        }
        .alert(prompt?.title ?? "", isPresented: isPresent($prompt)) {
            TextField(prompt?.placeholder ?? "", text: $promptText)
            Button("취소", role: .cancel) {}
            Button(prompt?.confirm ?? String(localized: "확인")) { commitPrompt() }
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
                onNewFolder: { parent in ask(.newFolder(parent: parent)) },
                onRenameFolder: { folder in ask(.renameFolder(folder), text: folder.name) },
                onDeleteFolder: { deletingFolder = $0 }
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
                onOpen: open,
                onOpenBeside: beside,
                onCreate: create,
                onImportPDF: { importsPDF = true },
                onNewPageNote: { showsNewPageNote = true },
                onSelectFolder: { selection = .folder($0) },
                onRename: { note in ask(.renameNote(note), text: note.title) },
                onEditTags: { note in ask(.tags(note), text: note.tags.joined(separator: ", ")) },
                onDelete: { deletingNote = $0 }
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
        case let name? where name.hasPrefix("#"): selection = .tag(String(name.dropFirst()))
        case "trash": selection = .trash
        case let name?: if let folder = library.folders.first(where: { $0.name == name }) { selection = .folder(folder.id) }
        case nil: break
        }
        if let text = DebugLaunch.search { search = text }
        if DebugLaunch.ui == "settings" { showsSettings = true }
        if DebugLaunch.ui == "newPageNote" { showsNewPageNote = true }
        #if DEBUG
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
        case newFolder(parent: UUID?)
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

    private func commitPrompt() {
        switch prompt {
        case .newFolder(let parent):
            if let folder = library.createFolder(named: promptText, in: parent) {
                selection = .folder(folder.id)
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
    let onDeleteFolder: (Folder) -> Void

    var body: some View {
        List(selection: $selection) {
            Section {
                row(String(localized: "모든 노트"), systemImage: "note.text", count: library.notes.count)
                    .tag(LibrarySelection.all)
                    .dropDestination(for: String.self) { ids, _ in _ = drop(ids, into: nil) }
                row(String(localized: "즐겨찾기"), systemImage: "star", count: library.notes.count(where: \.isFavorite))
                    .tag(LibrarySelection.favorites)
            }

            Section("폴더") {
                ForEach(library.folderTree(), id: \.folder.id) { item in
                    row(item.folder.name, systemImage: "folder", count: library.noteCount(in: item.folder.id))
                        .padding(.leading, CGFloat(item.depth) * 18)
                        .tag(LibrarySelection.folder(item.folder.id))
                        .dropDestination(for: String.self) { ids, _ in _ = drop(ids, into: item.folder.id) }
                        .contextMenu {
                            Button { onNewFolder(item.folder.id) } label: {
                                Label("하위 폴더 만들기", systemImage: "folder.badge.plus")
                            }
                            Button { onRenameFolder(item.folder) } label: {
                                Label("이름 변경", systemImage: "pencil")
                            }
                            Divider()
                            Button(role: .destructive) { onDeleteFolder(item.folder) } label: {
                                Label("폴더 삭제", systemImage: "trash")
                            }
                        }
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
    }

    private func row(_ title: String, systemImage: String, count: Int) -> some View {
        Label(title, systemImage: systemImage)
            .badge(count)
    }

    /// Notes dragged from the grid carry their id as a string.
    private func drop(_ ids: [String], into folder: UUID?) -> Bool {
        let notes = ids.compactMap(UUID.init(uuidString:))
        for id in notes { library.move(id, to: folder) }
        return !notes.isEmpty
    }
}

// MARK: - Grid

private struct NoteGrid: View {
    let library: Library
    let selection: LibrarySelection
    @Binding var search: String
    let onOpen: (UUID) -> Void
    /// Opens the note beside the note already open; nil when no note is open.
    var onOpenBeside: ((UUID) -> Void)? = nil
    let onCreate: (NoteKind) -> Void
    let onImportPDF: () -> Void
    let onNewPageNote: () -> Void
    let onSelectFolder: (UUID) -> Void
    let onRename: (NoteMetadata) -> Void
    let onEditTags: (NoteMetadata) -> Void
    let onDelete: (NoteMetadata) -> Void

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 28)]
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some View {
        let notes = library.notes(for: selection, search: search)
        let subfolders = search.isEmpty ? folderChildren : []
        Group {
            if notes.isEmpty && subfolders.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                        ForEach(subfolders) { folder in
                            Button { onSelectFolder(folder.id) } label: {
                                FolderCard(folder: folder, count: library.noteCount(in: folder.id))
                            }
                            .buttonStyle(.plain)
                            .dropDestination(for: String.self) { ids, _ in
                                let moved = ids.compactMap(UUID.init(uuidString:))
                                moved.forEach { library.move($0, to: folder.id) }
                                return !moved.isEmpty
                            }
                        }
                        ForEach(notes) { note in
                            if selection == .trash {
                                trashCard(note)
                            } else {
                            Button { onOpen(note.id) } label: {
                                NoteCard(note: note, thumbnailURL: library.store.thumbnailURL(for: note.id),
                                         match: handwritingMatch(in: note))
                            }
                            .buttonStyle(.plain)
                            .draggable(note.id.uuidString) {
                                NoteCard(note: note, thumbnailURL: library.store.thumbnailURL(for: note.id))
                                    .frame(width: 180)
                            }
                            .contextMenu { menu(for: note) }
                            }
                        }
                    }
                    .padding(32)
                }
            }
        }
        .navigationTitle(title)
        .searchable(text: $search, placement: .toolbar, prompt: "제목·손글씨·PDF 검색")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                sortMenu
                newNoteMenu
            }
        }
    }

    /// The handwriting or PDF line that matched the search, when the title didn't.
    private func handwritingMatch(in note: NoteMetadata) -> NoteCard.Match? {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, !note.title.localizedStandardContains(query) else { return nil }
        let sources: [(String?, String)] = [(note.recognizedText, "scribble"), (note.pdfText, "doc.text")]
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
        case .favorites: String(localized: "즐겨찾기")
        case .folder(let id): library.folder(id)?.name ?? String(localized: "폴더")
        case .tag(let tag): "#\(tag)"
        case .trash: String(localized: "최근 삭제됨")
        }
    }

    private var folderChildren: [Folder] {
        if case .folder(let id) = selection { library.subfolders(of: id) } else { [] }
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
                    Label(
                        String(repeating: "    ", count: item.depth) + item.folder.name,
                        systemImage: note.folderID == item.folder.id ? "checkmark" : "folder"
                    )
                }
                .disabled(note.folderID == item.folder.id)
            }
        } label: {
            Label("폴더로 이동", systemImage: "folder")
        }
        .disabled(library.folders.isEmpty && note.folderID == nil)
        Button { library.duplicate(note.id) } label: {
            Label("복제", systemImage: "plus.square.on.square")
        }
        Divider()
        Button(role: .destructive) { onDelete(note) } label: {
            Label("삭제", systemImage: "trash")
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("정렬", selection: Binding(get: { library.sort }, set: { library.sort = $0 })) {
                ForEach(NoteSort.allCases) { sort in
                    Text(sort.label).tag(sort)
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
            Divider()
            Button { onImportPDF() } label: {
                Label("가져오기 (PDF·이미지·문서)", systemImage: "square.and.arrow.down")
            }
        } label: {
            Label("새 노트", systemImage: "plus")
        }
    }
}

private struct FolderCard: View {
    let folder: Folder
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "folder.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .aspectRatio(4 / 3, contentMode: .fit)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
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
