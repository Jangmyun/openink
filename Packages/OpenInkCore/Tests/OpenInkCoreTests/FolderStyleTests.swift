import Foundation
import Testing
@testable import OpenInkCore

@Suite struct FolderStyleTests {
    /// The folder as apps before 0029 stored it.
    private struct OldFolder: Codable {
        let id: UUID
        var name: String
        var parentID: UUID?
        var createdAt: Date
    }

    /// The encoder `NoteStore.saveFolders` uses.
    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    @Test func oldFoldersFileReadsAndReencodesByteForByte() throws {
        let top = OldFolder(id: UUID(), name: "수업", parentID: nil, createdAt: Date(timeIntervalSinceReferenceDate: 786_000_123.456))
        let inner = OldFolder(id: UUID(), name: "수학/미적분", parentID: top.id, createdAt: Date())
        let old = try encode([top, inner])
        let folders = try JSONDecoder().decode([Folder].self, from: old)
        #expect(folders.map(\.name) == ["수업", "수학/미적분"])
        #expect(folders[1].parentID == top.id)
        #expect(folders.allSatisfy { $0.color == nil && $0.icon == nil })
        #expect(try encode(folders) == old)
    }

    @Test func styledFoldersRoundTrip() throws {
        let folders = [
            Folder(name: "A", color: "#3E7BFAFF", icon: .symbol("book.closed")),
            Folder(name: "B", color: "#12A594FF", icon: .emoji("👩‍💻")),
            Folder(name: "C", icon: .emoji("🇰🇷")),
            Folder(name: "D", color: "#E5484DFF"),
            Folder(name: "E"),
        ]
        let data = try encode(folders)
        #expect(try JSONDecoder().decode([Folder].self, from: data) == folders)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""icon":{"symbol":"book.closed"}"#))
        #expect(text.contains(##""color":"#3E7BFAFF""##))
    }

    @Test func plainFolderHasNoStyleKeys() throws {
        let text = String(decoding: try encode(Folder(name: "A")), as: UTF8.self)
        #expect(!text.contains("color") && !text.contains("icon"))
    }

    @Test func iconsEncodeAsOneKeyObjects() throws {
        #expect(String(decoding: try encode(LibraryIcon.symbol("star")), as: UTF8.self) == #"{"symbol":"star"}"#)
        let emoji = try JSONDecoder().decode(LibraryIcon.self, from: Data(#"{"emoji":"📚"}"#.utf8))
        #expect(emoji == .emoji("📚"))
    }

    @Test func unknownIconFromANewerAppIsDroppedNotFatal() throws {
        let id = UUID()
        let json = #"[{"createdAt":0,"icon":{"image":"cover.png"},"color":12,"id":"\#(id.uuidString)","name":"A"}]"#
        let folders = try JSONDecoder().decode([Folder].self, from: Data(json.utf8))
        #expect(folders.count == 1 && folders[0].id == id && folders[0].icon == nil && folders[0].color == nil)
    }

    @Test func emojiFieldKeepsTheLastEmoji() {
        #expect(LibraryIcon.emoji(in: "📚") == "📚")
        #expect(LibraryIcon.emoji(in: "📚✏️") == "✏️")
        #expect(LibraryIcon.emoji(in: "👩‍💻") == "👩‍💻")
        #expect(LibraryIcon.emoji(in: "🇰🇷") == "🇰🇷")
        #expect(LibraryIcon.emoji(in: "1️⃣") == "1️⃣")
        #expect(LibraryIcon.emoji(in: "a") == nil)
        #expect(LibraryIcon.emoji(in: "1") == nil)
        #expect(LibraryIcon.emoji(in: "가") == nil)
        #expect(LibraryIcon.emoji(in: "") == nil)
        #expect(LibraryIcon.emoji(in: "©") == nil)
    }

    @Test func catalogHasUniqueSymbolsInEveryCategory() {
        let symbols = LibraryIconCatalog.all.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
        #expect((80...150).contains(symbols.count))
        #expect(LibraryIconCatalog.entries.map(\.category) == LibraryIconCatalog.Category.allCases)
        #expect(LibraryIconCatalog.entries.allSatisfy { !$0.items.isEmpty })
    }

    @Test func catalogSearchesKoreanAndEnglishWords() {
        func found(_ query: String) -> [String] { LibraryIconCatalog.search(query).flatMap(\.items).map(\.symbol) }
        #expect(found("수학").contains("function"))
        #expect(found("MATH").contains("function"))
        #expect(found("여행").contains("airplane"))
        #expect(found("book").contains("book.closed"))
        #expect(found("zzzz-nothing").isEmpty)
        #expect(found("  ").count == LibraryIconCatalog.all.count)
        #expect(LibraryIconCatalog.search("커피").map(\.category) == [.home])
    }
}
