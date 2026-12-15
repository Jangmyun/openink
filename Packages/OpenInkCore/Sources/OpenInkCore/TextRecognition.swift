import Foundation

/// A piece of recognized text and where it was written, in one coordinate
/// space with y pointing down (canvas points).
public struct TextFragment: Sendable, Equatable {
    public var text: String
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double
    /// The recognizer's confidence, 0…1.
    public var confidence: Double

    public init(text: String, minX: Double, minY: Double, maxX: Double, maxY: Double, confidence: Double = 1) {
        self.text = text
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
        self.confidence = confidence
    }

    var height: Double { max(maxY - minY, 0) }
    var midY: Double { (minY + maxY) / 2 }
}

/// Puts recognized pieces of handwriting back into written lines.
public enum TextLayout {
    /// Groups fragments into lines (top to bottom), each left to right. A
    /// fragment joins the line it overlaps vertically by at least half the
    /// smaller height, so words that drift a little stay on their line.
    public static func lines(_ fragments: [TextFragment]) -> [[TextFragment]] {
        let words = fragments.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var lines: [(minY: Double, maxY: Double, items: [TextFragment])] = []
        for fragment in words.sorted(by: { $0.midY < $1.midY }) {
            var best: (index: Int, overlap: Double)?
            for (index, line) in lines.enumerated() {
                let overlap = min(line.maxY, fragment.maxY) - max(line.minY, fragment.minY)
                let lineHeight = line.maxY - line.minY
                // Measured against the smaller height, but not a sliver of a tall line.
                let needed = 0.5 * max(min(lineHeight, fragment.height), 1)
                if overlap >= needed, overlap > best?.overlap ?? -.infinity {
                    best = (index, overlap)
                }
            }
            if let best {
                // The line's band follows its words' middles, so a long tilted
                // line doesn't swallow the next one.
                lines[best.index].items.append(fragment)
                let items = lines[best.index].items
                let mid = items.map(\.midY).reduce(0, +) / Double(items.count)
                let half = items.map(\.height).reduce(0, +) / Double(items.count) / 2
                lines[best.index].minY = mid - half
                lines[best.index].maxY = mid + half
            } else {
                lines.append((fragment.minY, fragment.maxY, [fragment]))
            }
        }
        return lines
            .sorted { ($0.minY + $0.maxY) < ($1.minY + $1.maxY) }
            .map { $0.items.sorted { $0.minX < $1.minX } }
    }

    /// The fragments as text: one line per written line, words joined with a
    /// space (none between CJK characters), and an empty line where a gap
    /// between lines is much taller than the lines themselves.
    public static func text(_ fragments: [TextFragment]) -> String {
        let lines = lines(fragments)
        guard !lines.isEmpty else { return "" }
        let heights = lines.map { line in line.map(\.height).max() ?? 0 }.sorted()
        let typical = heights[heights.count / 2]
        var result: [String] = []
        var previousBottom: Double?
        for line in lines {
            let top = line.map(\.minY).min() ?? 0
            if let previousBottom, typical > 0, top - previousBottom > 1.5 * typical {
                result.append("")
            }
            result.append(join(line.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }))
            previousBottom = line.map(\.maxY).max() ?? top
        }
        return result.joined(separator: "\n")
    }

    /// Words of one line, with a space unless both sides are CJK characters.
    static func join(_ words: [String]) -> String {
        var text = ""
        for word in words where !word.isEmpty {
            if let last = text.unicodeScalars.last, let first = word.unicodeScalars.first,
               !(isCJK(last) && isCJK(first)) {
                text += " "
            }
            text += word
        }
        return text
    }

    /// Chinese and Japanese characters, written without spaces (Hangul uses spaces).
    static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x3000...0x303F, 0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }

    /// Splits ink into horizontal bands no taller than `maxHeight`, cutting
    /// only where no ink crosses, so no written line is cut in two. `spans`
    /// are the strokes' vertical extents (minY, maxY); a band taller than
    /// `maxHeight` stays whole when its ink overlaps all the way through.
    public static func bands(_ spans: [(minY: Double, maxY: Double)], maxHeight: Double) -> [(minY: Double, maxY: Double)] {
        // Rows of ink: overlapping spans merged.
        var rows: [(minY: Double, maxY: Double)] = []
        for span in spans.sorted(by: { $0.minY < $1.minY }) {
            if let last = rows.last, span.minY <= last.maxY {
                rows[rows.count - 1].maxY = max(last.maxY, span.maxY)
            } else {
                rows.append(span)
            }
        }
        // Consecutive rows packed into bands.
        var bands: [(minY: Double, maxY: Double)] = []
        for row in rows {
            if let last = bands.last, row.maxY - last.minY <= maxHeight {
                bands[bands.count - 1].maxY = row.maxY
            } else {
                bands.append(row)
            }
        }
        return bands
    }
}

/// Which languages each note's handwriting search text was read in: most
/// notes in `base`, the rest listed. A note is stale when it was read in
/// other languages than the current ones, so switching languages and back
/// leaves only the notes actually re-read in between to read again.
public struct IndexLanguages: Codable, Equatable, Sendable {
    public var base: [String]
    public var exceptions: [UUID: [String]]

    /// An index from before the language setting was read in Korean and English.
    public init(base: [String] = RecognitionLanguages.legacyIndexLanguages, exceptions: [UUID: [String]] = [:]) {
        self.base = base
        self.exceptions = exceptions
    }

    public func languages(of id: UUID) -> [String] { exceptions[id] ?? base }

    public func isStale(_ id: UUID, for current: [String]) -> Bool { languages(of: id) != current }

    /// The note's text was just read in `languages`.
    public mutating func indexed(_ id: UUID, in languages: [String]) {
        exceptions[id] = languages == base ? nil : languages
    }

    /// Forgets deleted notes and, once every indexed note is in `current`,
    /// makes it the base.
    public mutating func compact(indexed: [UUID], current: [String]) {
        let ids = Set(indexed)
        exceptions = exceptions.filter { ids.contains($0.key) }
        if indexed.allSatisfy({ !isStale($0, for: current) }) {
            base = current
            exceptions = [:]
        }
    }
}

/// Which languages to recognize handwriting in.
public enum RecognitionLanguages {
    public struct Resolution: Sendable, Equatable {
        /// Recognizer language identifiers, most likely first.
        public var languages: [String]
        /// Preferred languages the recognizer can't read (as given).
        public var unsupported: [String]
    }

    /// The languages to use: `choice` (a supported identifier) with English
    /// after it, or — automatically — every preferred language the recognizer
    /// supports, in order, then English. Preferred languages it can't read
    /// are listed so the app can say so.
    public static func resolve(preferred: [String], supported: [String], choice: String? = nil) -> Resolution {
        let english = supported.first { language(of: $0) == "en" }
        if let choice, !choice.isEmpty, supported.contains(choice) {
            var languages = [choice]
            if let english, language(of: choice) != "en" { languages.append(english) }
            return Resolution(languages: languages, unsupported: [])
        }
        var languages: [String] = []
        var unsupported: [String] = []
        for identifier in preferred {
            if let match = match(identifier, in: supported) {
                if !languages.contains(match) { languages.append(match) }
            } else if !unsupported.contains(identifier) {
                unsupported.append(identifier)
            }
        }
        if let english, !languages.contains(english) { languages.append(english) }
        if languages.isEmpty, let first = supported.first { languages = [first] }
        return Resolution(languages: languages, unsupported: unsupported)
    }

    /// Orders to try `languages` in, best guess first. The recognizer reads
    /// mostly in its first language (with several Chinese, Japanese or Korean
    /// languages, only the first finds anything), so when a pass reads little
    /// the app tries again with each other language moved to the front.
    /// English stays as a fallback and never leads a retry.
    public static func attempts(_ languages: [String]) -> [[String]] {
        var result = [languages]
        for language in languages.dropFirst() where Self.language(of: language) != "en" {
            result.append([language] + languages.filter { $0 != language })
        }
        return result
    }

    /// For search: the lines of several readings of the same ink (one per
    /// language order), the first reading's lines first, then lines the
    /// others read differently. Vision reads mixed scripts well only in its
    /// first language, so keeping each reading lets search find every script.
    public static func mergeReadings(_ readings: [[String]]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in readings.joined() where !line.isEmpty && seen.insert(line).inserted {
            result.append(line)
        }
        return result
    }

    /// What the handwriting search index was read in before language settings
    /// existed.
    public static let legacyIndexLanguages = ["ko-KR", "en-US"]

    /// Whether the search index should read handwriting more than once (see
    /// `mergeReadings`): only with more than one non-English language, where
    /// Vision's first-language bias loses text.
    public static func needsSeveralReadings(_ languages: [String]) -> Bool {
        languages.filter { language(of: $0) != "en" }.count > 1
    }

    /// The supported identifier for a preferred one: same language and
    /// script (Chinese defaults to Traditional in Taiwan, Hong Kong and
    /// Macau), the same region if there's a choice.
    public static func match(_ identifier: String, in supported: [String]) -> String? {
        let wanted = parts(of: identifier)
        let candidates = supported.filter { candidate in
            let have = parts(of: candidate)
            guard have.language == wanted.language else { return false }
            if let script = have.script { return script == wanted.script }
            return wanted.script == nil || have.script == nil
        }
        return candidates.first { parts(of: $0).region == wanted.region } ?? candidates.first
    }

    static func language(of identifier: String) -> String { parts(of: identifier).language }

    static func parts(of identifier: String) -> (language: String, script: String?, region: String?) {
        let pieces = identifier.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
        let language = pieces.first?.lowercased() ?? ""
        var script: String?
        var region: String?
        for piece in pieces.dropFirst() {
            if piece.count == 4, piece.allSatisfy(\.isLetter) {
                script = piece.capitalized
            } else if region == nil, piece.count == 2 || piece.count == 3 {
                region = piece.uppercased()
            }
        }
        if script == nil, language == "zh" || language == "yue" {
            script = ["TW", "HK", "MO"].contains(region ?? "") || (language == "yue" && region == nil) ? "Hant" : "Hans"
        }
        return (language, script, region)
    }
}
