import Foundation
import Testing
@testable import OpenInkCore

@Suite struct MathTests {
    @Test func mathBlocksRoundTripAndBumpTheFormat() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "math-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try NoteStore(directory: dir)
        var note = Note(title: "math", kind: .infinite)
        #expect(note.formatVersion == 2)
        let content = MathContent(latex: #"x = \frac{-b \pm \sqrt{b^2-4ac}}{2a}"#, fontSize: 32, color: "#1E5AD6FF")
        let block = Block(placement: .canvas(origin: Point(x: 100, y: 200)), content: .math(content))
        try note.insert(block)
        #expect(note.formatVersion == 4)
        try note.insert(Block(placement: .canvas(origin: .zero), content: .table(.empty(rows: 1, columns: 1))))
        #expect(note.formatVersion == 4)
        try store.save(note)
        #expect(note.metadata.formatVersion == 4)
        let loaded = try store.load(note.id)
        #expect(loaded.blocks[block.id]?.content == .math(content))
    }

    @Test func missingFieldsDefault() throws {
        let json = #"{"latex":"a^2"}"#
        let math = try JSONDecoder().decode(MathContent.self, from: Data(json.utf8))
        #expect(math == MathContent(latex: "a^2", fontSize: 28, color: nil))
    }
}
