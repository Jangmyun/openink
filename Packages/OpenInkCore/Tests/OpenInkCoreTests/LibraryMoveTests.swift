import Foundation
import Testing
@testable import OpenInkCore

@Suite struct LibraryMoveTests {
    // 수업 ─ 수학 ─ 선형대수
    //      └ 물리
    // 아이디어
    let classes = Folder(name: "수업")
    let ideas = Folder(name: "아이디어")
    let math: Folder
    let physics: Folder
    let algebra: Folder
    var folders: [Folder] { [ideas, algebra, physics, math, classes] }

    init() {
        math = Folder(name: "수학", parentID: classes.id)
        physics = Folder(name: "물리", parentID: classes.id)
        algebra = Folder(name: "선형대수", parentID: math.id)
    }

    private func note(_ title: String, in folder: Folder?) -> NoteMetadata {
        Note(title: title, kind: .infinite, paper: .default, folderID: folder?.id).metadata
    }

    @Test func treeIsInOutlineOrderAndHidesCollapsedContents() {
        let tree = folders.tree()
        #expect(tree.map(\.folder.name) == ["수업", "물리", "수학", "선형대수", "아이디어"])
        #expect(tree.map(\.depth) == [0, 1, 1, 2, 0])
        let collapsed = folders.tree(collapsed: [math.id])
        #expect(collapsed.map(\.folder.name) == ["수업", "물리", "수학", "아이디어"])
        #expect(folders.tree(collapsed: [classes.id]).map(\.folder.name) == ["수업", "아이디어"])
        #expect(folders.hasChildren(math.id) && !folders.hasChildren(physics.id))
    }

    @Test func folderWithMissingParentShowsAtTheTop() {
        let orphan = Folder(name: "가", parentID: UUID())
        #expect((folders + [orphan]).tree().first?.folder == orphan)
    }

    @Test func moveTargetsLeaveOutTheMovingSubtree() {
        let targets = folders.moveTargets(forMoving: [math.id])
        #expect(targets == [classes.id, physics.id, ideas.id])
        #expect(folders.moveTargets(forMoving: [classes.id, ideas.id]).isEmpty)
        #expect(folders.moveTargets(forMoving: [UUID]()).count == 5)
    }

    @Test func outermostDropsFoldersInsideOtherMovingFolders() {
        #expect(folders.outermost([algebra.id, classes.id, ideas.id, classes.id]) == [classes.id, ideas.id])
        #expect(folders.outermost([algebra.id, physics.id]) == [algebra.id, physics.id])
    }

    @Test func notesMoveUnlessAlreadyThere() {
        let a = note("a", in: nil), b = note("b", in: math), c = note("c", in: ideas)
        let plan = LibraryMove(notes: [a, b, c], folders: folders, movingNotes: [a.id, b.id, c.id, a.id, UUID()],
                               movingFolders: [UUID](), to: ideas.id)
        #expect(plan.notes == [a.id, b.id])
        #expect(plan.folders.isEmpty && plan.refused.isEmpty)
        let top = LibraryMove(notes: [a, b, c], folders: folders, movingNotes: [a.id, b.id], movingFolders: [UUID](), to: nil)
        #expect(top.notes == [b.id])
    }

    @Test func foldersCannotMoveIntoThemselves() {
        let plan = LibraryMove(notes: [], folders: folders, movingNotes: [UUID](),
                               movingFolders: [classes.id, ideas.id], to: algebra.id)
        #expect(plan.refused == [classes.id])
        #expect(plan.folders == [ideas.id])
        let onto = LibraryMove(notes: [], folders: folders, movingNotes: [UUID](), movingFolders: [math.id], to: math.id)
        #expect(onto.isEmpty && onto.refused == [math.id])
    }

    @Test func applyReparentsOnlyTheMovedFolders() {
        let plan = LibraryMove(notes: [], folders: folders, movingNotes: [UUID](),
                               movingFolders: [math.id, algebra.id, physics.id], to: ideas.id)
        #expect(plan.folders == [math.id, physics.id])
        let moved = plan.apply(to: folders)
        #expect(moved.first { $0.id == math.id }?.parentID == ideas.id)
        #expect(moved.first { $0.id == physics.id }?.parentID == ideas.id)
        #expect(moved.first { $0.id == algebra.id }?.parentID == math.id)
        #expect(moved.first { $0.id == classes.id }?.parentID == nil)
        #expect(moved.map(\.name) == folders.map(\.name))
        // Back to the top level; a folder already there is left alone.
        let up = LibraryMove(notes: [], folders: moved, movingNotes: [UUID](), movingFolders: [math.id, classes.id], to: nil)
        #expect(up.folders == [math.id])
    }

    @Test func missingDestinationMovesNothing() {
        let a = note("a", in: nil)
        let plan = LibraryMove(notes: [a], folders: folders, movingNotes: [a.id], movingFolders: [math.id], to: UUID())
        #expect(plan.isEmpty && plan.refused.isEmpty)
    }

    @Test func dragPayloadKeepsNotesAndFoldersApart() {
        let n1 = UUID(), n2 = UUID(), f1 = UUID()
        let text = LibraryDrag.payload(notes: [n1, n2], folders: [f1])
        let parsed = LibraryDrag.parse([text])
        #expect(parsed.notes == [n1, n2] && parsed.folders == [f1])
        // A bare id, as older builds dragged, is a note; junk is ignored.
        let old = LibraryDrag.parse([n1.uuidString, "hello", "openink-folder:nope", n1.uuidString])
        #expect(old.notes == [n1] && old.folders.isEmpty)
        #expect(LibraryDrag.parse([LibraryDrag.payload(notes: [UUID](), folders: [f1])]).notes.isEmpty)
    }
}
