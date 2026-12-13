import OpenInkCore
import SwiftUI

/// The notes and folders picked in the library grid's selection mode.
struct GridSelection: Equatable {
    var isActive = false
    var notes: Set<UUID> = []
    var folders: Set<UUID> = []

    var count: Int { notes.count + folders.count }
    var isEmpty: Bool { notes.isEmpty && folders.isEmpty }

    /// Selection mode, starting with one note or folder picked.
    static func starting(note: UUID? = nil, folder: UUID? = nil) -> GridSelection {
        GridSelection(isActive: true, notes: note.map { [$0] } ?? [], folders: folder.map { [$0] } ?? [])
    }

    mutating func toggle(note id: UUID) {
        if notes.remove(id) == nil { notes.insert(id) }
    }

    mutating func toggle(folder id: UUID) {
        if folders.remove(id) == nil { folders.insert(id) }
    }

    /// Whether any of these ids is picked.
    func containsAny(notes noteIDs: [UUID], folders folderIDs: [UUID]) -> Bool {
        noteIDs.contains(where: notes.contains) || folderIDs.contains(where: folders.contains)
    }

    /// "3 notes", "1 folder", "3 notes, 1 folder".
    static func summary(notes: Int, folders: Int) -> String {
        switch (notes, folders) {
        case (_, 0): String(localized: "노트 \(notes)개")
        case (0, _): String(localized: "폴더 \(folders)개")
        default: String(localized: "노트 \(notes)개, 폴더 \(folders)개")
        }
    }
}

/// Notes and folders waiting for the folder picker to say where they go.
struct MoveRequest: Identifiable {
    let id = UUID()
    var notes: [UUID] = []
    var folders: [UUID] = []
    /// Came from selection mode, which ends once they've moved.
    var fromSelection = false
}

/// A checkmark circle on a card in selection mode, like Photos and Files.
struct SelectionMark: View {
    let isSelected: Bool

    var body: some View {
        Group {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.white, Color.accentColor)
            } else {
                Image(systemName: "circle")
                    .foregroundStyle(.white)
                    .background(.black.opacity(0.15), in: .circle)
            }
        }
        .font(.system(size: 24, weight: .semibold))
        .shadow(color: .black.opacity(0.25), radius: 2)
        .padding(8)
        .accessibilityLabel(isSelected ? Text("선택됨") : Text("선택 안 됨"))
    }
}

/// Where notes and folders go: the top level or any folder, in an indented
/// tree. A moving folder and everything inside it can't be picked.
/// "New Folder…" makes a folder at the picked place and moves into it.
struct MoveDestinationPicker: View {
    let library: Library
    let request: MoveRequest
    let onMove: (UUID?) -> Void
    let onCreateFolder: (String, UUID?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var target: Target?
    @State private var naming = false
    @State private var name = ""

    enum Target: Hashable {
        case top
        case folder(UUID)

        var folderID: UUID? {
            if case .folder(let id) = self { id } else { nil }
        }
    }

    var body: some View {
        let allowed = library.folders.moveTargets(forMoving: request.folders)
        let here = currentLocation
        NavigationStack {
            List(selection: $target) {
                Section {
                    row(String(localized: "모든 노트"), systemImage: "tray", depth: 0, isHere: here == .some(nil))
                        .tag(Target.top)
                } header: {
                    Text(GridSelection.summary(notes: request.notes.count, folders: request.folders.count))
                }
                if !library.folders.isEmpty {
                    Section("폴더") {
                        ForEach(library.folderTree(), id: \.folder.id) { item in
                            let ok = allowed.contains(item.folder.id)
                            row(item.folder.name, systemImage: "folder", depth: item.depth, isHere: here == .some(item.folder.id))
                                .foregroundStyle(ok ? .primary : .tertiary)
                                .tag(Target.folder(item.folder.id))
                                .selectionDisabled(!ok)
                        }
                    }
                }
            }
            .navigationTitle("폴더로 이동")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("이동") {
                        guard let target else { return }
                        onMove(target.folderID)
                        dismiss()
                    }
                    .disabled(target.map { plan(to: $0.folderID).isEmpty } ?? true)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        name = ""
                        naming = true
                    } label: {
                        Label("새 폴더…", systemImage: "folder.badge.plus")
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
            .alert("새 폴더", isPresented: $naming) {
                TextField("폴더 이름", text: $name)
                Button("취소", role: .cancel) {}
                Button("만들고 이동") {
                    onCreateFolder(name, target?.folderID)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: {
                Text("선택한 위치에 새 폴더를 만들고 그 안으로 옮깁니다.")
            }
        }
    }

    private func row(_ title: String, systemImage: String, depth: Int, isHere: Bool) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if isHere {
                Text("현재 위치")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, CGFloat(depth) * 18)
    }

    private func plan(to destination: UUID?) -> LibraryMove {
        LibraryMove(notes: library.notes, folders: library.folders, movingNotes: request.notes,
                    movingFolders: request.folders, to: destination)
    }

    /// The folder (or top level, `.some(nil)`) everything is in now, when
    /// it's all in one place.
    private var currentLocation: UUID?? {
        let places = request.notes.compactMap { id in library.notes.first { $0.id == id }.map(\.folderID) }
            + request.folders.compactMap { library.folder($0).map(\.parentID) }
        guard let first = places.first, places.allSatisfy({ $0 == first }) else { return nil }
        return .some(first)
    }
}
