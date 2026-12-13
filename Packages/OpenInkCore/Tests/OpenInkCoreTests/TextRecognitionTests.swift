import Testing
@testable import OpenInkCore

@Suite struct TextRecognitionTests {
    private func word(_ text: String, x: Double, y: Double, width: Double = 80, height: Double = 30) -> TextFragment {
        TextFragment(text: text, minX: x, minY: y, maxX: x + width, maxY: y + height)
    }

    @Test func wordsGroupIntoLinesTopToBottomLeftToRight() {
        let fragments = [
            word("world", x: 200, y: 108),        // drifts down a little
            word("second", x: 20, y: 160),
            word("Hello", x: 20, y: 100),
            word("line", x: 120, y: 155),
        ]
        #expect(TextLayout.text(fragments) == "Hello world\nsecond line")
        #expect(TextLayout.lines(fragments).map { $0.map(\.text) } == [["Hello", "world"], ["second", "line"]])
    }

    @Test func aBigGapBecomesAnEmptyLine() {
        let fragments = [word("one", x: 0, y: 0), word("two", x: 0, y: 40), word("three", x: 0, y: 200)]
        #expect(TextLayout.text(fragments) == "one\ntwo\n\nthree")
    }

    @Test func aTallWordDoesNotPullInTheNextLine() {
        // A tall capital-heavy word overlapping the next line only a little.
        let fragments = [word("Big", x: 0, y: 0, height: 60), word("next", x: 100, y: 50), word("under", x: 0, y: 62)]
        let lines = TextLayout.lines(fragments).map { $0.map(\.text) }
        #expect(lines == [["Big"], ["under", "next"]])
    }

    @Test func cjkWordsJoinWithoutSpacesHangulWithSpaces() {
        #expect(TextLayout.join(["こんにちは", "世界"]) == "こんにちは世界")
        #expect(TextLayout.join(["안녕하세요", "노트"]) == "안녕하세요 노트")
        #expect(TextLayout.join(["東京", "Tower"]) == "東京 Tower")
        #expect(TextLayout.text([]) == "")
        #expect(TextLayout.text([word("  ", x: 0, y: 0)]) == "")
    }

    @Test func bandsCutOnlyBetweenRowsOfInk() {
        let spans: [(minY: Double, maxY: Double)] = [(0, 40), (30, 60), (100, 140), (400, 450), (460, 2000)]
        let bands = TextLayout.bands(spans, maxHeight: 300)
        #expect(bands.map(\.minY) == [0, 400, 460])
        #expect(bands.map(\.maxY) == [140, 450, 2000])   // the last row is taller than the limit but stays whole
    }

    private let vision = ["en-US", "fr-FR", "it-IT", "de-DE", "es-ES", "pt-BR", "zh-Hans", "zh-Hant", "yue-Hans",
                          "yue-Hant", "ko-KR", "ja-JP", "ru-RU", "uk-UA", "th-TH", "vi-VT"]

    @Test func automaticFollowsPreferredLanguagesThenEnglish() {
        let korean = RecognitionLanguages.resolve(preferred: ["ko-KR"], supported: vision)
        #expect(korean.languages == ["ko-KR", "en-US"])
        #expect(korean.unsupported.isEmpty)

        let mixed = RecognitionLanguages.resolve(preferred: ["de-AT", "ja-JP", "en-GB", "pt-PT"], supported: vision)
        #expect(mixed.languages == ["de-DE", "ja-JP", "en-US", "pt-BR"])

        let chinese = RecognitionLanguages.resolve(preferred: ["zh-Hant-TW", "zh-CN", "zh-HK"], supported: vision)
        #expect(chinese.languages == ["zh-Hant", "zh-Hans", "en-US"])
    }

    @Test func unreadableLanguagesAreReported() {
        let hindi = RecognitionLanguages.resolve(preferred: ["hi-IN", "ko-KR", "he-IL"], supported: vision)
        #expect(hindi.languages == ["ko-KR", "en-US"])
        #expect(hindi.unsupported == ["hi-IN", "he-IL"])

        let none = RecognitionLanguages.resolve(preferred: ["hi-IN"], supported: ["fr-FR"])
        #expect(none.languages == ["fr-FR"])
        #expect(none.unsupported == ["hi-IN"])
    }

    @Test func retriesLeadWithEachOtherLanguageButNotEnglish() {
        #expect(RecognitionLanguages.attempts(["ko-KR", "ja-JP", "en-US", "de-DE"]) == [
            ["ko-KR", "ja-JP", "en-US", "de-DE"],
            ["ja-JP", "ko-KR", "en-US", "de-DE"],
            ["de-DE", "ko-KR", "ja-JP", "en-US"],
        ])
        #expect(RecognitionLanguages.attempts(["ko-KR", "en-US"]) == [["ko-KR", "en-US"]])
        #expect(RecognitionLanguages.attempts([]) == [[]])
    }

    @Test func aChosenLanguageComesFirstWithEnglish() {
        #expect(RecognitionLanguages.resolve(preferred: ["ko-KR"], supported: vision, choice: "ja-JP").languages == ["ja-JP", "en-US"])
        #expect(RecognitionLanguages.resolve(preferred: ["ko-KR"], supported: vision, choice: "en-US").languages == ["en-US"])
        // A choice the recognizer no longer supports falls back to automatic.
        #expect(RecognitionLanguages.resolve(preferred: ["ko-KR"], supported: vision, choice: "xx-XX").languages == ["ko-KR", "en-US"])
    }
}
