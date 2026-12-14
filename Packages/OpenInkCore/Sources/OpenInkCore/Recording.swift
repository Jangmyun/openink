import Foundation

/// An audio recording kept in the note's folder (decision 0031). Ink drawn
/// while it was recording is found by the strokes' `createdAt` dates.
public struct Recording: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    /// File name of the audio (AAC, `.m4a`) in the note's folder.
    public var file: String
    /// When recording began.
    public var start: Date
    /// Length of the audio in seconds.
    public var duration: Double
    /// File name of the transcript sidecar (`Transcript` as JSON), once dictation ran.
    public var transcriptFile: String?

    public init(id: UUID = UUID(), file: String, start: Date, duration: Double, transcriptFile: String? = nil) {
        self.id = id
        self.file = file
        self.start = start
        self.duration = duration
        self.transcriptFile = transcriptFile
    }

    /// Names for a new recording's files.
    public static func fileNames(for id: UUID) -> (audio: String, transcript: String) {
        ("rec-\(id.uuidString).m4a", "rec-\(id.uuidString).transcript.json")
    }

    public var end: Date { start.addingTimeInterval(duration) }

    /// Whether `date` falls within this recording.
    public func contains(_ date: Date) -> Bool { date >= start && date <= end }

    private enum CodingKeys: String, CodingKey {
        case id, file, start, duration, transcriptFile
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        file = try c.decode(String.self, forKey: .file)
        start = try c.decode(Date.self, forKey: .start)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        transcriptFile = try c.decodeIfPresent(String.self, forKey: .transcriptFile)
    }
}

/// A stretch of recognized speech, in seconds into its recording.
public struct TranscriptSegment: Codable, Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

/// What dictation heard in a recording; stored as a JSON sidecar next to the audio.
public struct Transcript: Codable, Hashable, Sendable {
    /// The recognizer's locale, e.g. "ko-KR".
    public var locale: String?
    public var segments: [TranscriptSegment]

    public init(locale: String? = nil, segments: [TranscriptSegment] = []) {
        self.locale = locale
        self.segments = segments
    }

    private enum CodingKeys: String, CodingKey { case locale, segments }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        locale = try c.decodeIfPresent(String.self, forKey: .locale)
        segments = try c.decodeIfPresent([TranscriptSegment].self, forKey: .segments) ?? []
    }

    /// The whole transcript as plain text, for search.
    public var text: String {
        segments.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The segment playing at `time`: the last one that started at or before it.
    public func segment(at time: Double) -> Int? {
        segments.lastIndex { $0.start <= time + 0.001 }
    }

    /// Segments whose text contains `query` (ignoring case and width), in order.
    public func segments(matching query: String) -> [Int] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return segments.indices.filter { segments[$0].text.localizedStandardContains(query) }
    }

    /// Groups recognized words (each with its start and length) into
    /// segments: a new segment starts after a pause of `gap` seconds or
    /// once a segment has run for `maxLength` seconds.
    public static func grouping(words: [(text: String, start: Double, duration: Double)],
                                gap: Double = 1.0, maxLength: Double = 12) -> [TranscriptSegment] {
        var result: [TranscriptSegment] = []
        for word in words.sorted(by: { $0.start < $1.start }) {
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let end = word.start + max(word.duration, 0)
            if var last = result.last, word.start - last.end < gap, end - last.start <= maxLength {
                last.text += " " + text
                last.end = max(last.end, end)
                result[result.count - 1] = last
            } else {
                result.append(TranscriptSegment(start: word.start, end: end, text: text))
            }
        }
        return result
    }
}

/// Maps between playback time and ink (decision 0031).
public enum AudioSync {
    /// How a stroke shows at a moment of playback.
    public enum Phase: Hashable, Sendable {
        /// Not drawn during this recording (or has no date): shown normally.
        case unrelated
        /// Drawn before the playhead.
        case written
        /// Drawn in the last few seconds before the playhead: highlighted.
        case recent
        /// Drawn after the playhead: faded.
        case upcoming
    }

    /// Seconds before the playhead that count as "just written".
    public static let recentWindow: Double = 3

    /// How a stroke drawn at `date` shows at `time` seconds into `recording`.
    public static func phase(of date: Date?, in recording: Recording, at time: Double,
                             recent: Double = recentWindow) -> Phase {
        guard let date, recording.contains(date) else { return .unrelated }
        let offset = date.timeIntervalSince(recording.start)
        if offset > time { return .upcoming }
        if offset > time - recent { return .recent }
        return .written
    }

    /// Phases for many strokes at once.
    public static func phases(of dates: [Date?], in recording: Recording, at time: Double,
                              recent: Double = recentWindow) -> [Phase] {
        dates.map { phase(of: $0, in: recording, at: time, recent: recent) }
    }

    /// Where to play from for a stroke drawn at `date`: the recording it was
    /// drawn during (the latest, if several overlap) and a moment `lead`
    /// seconds before it, so the sentence it belongs to is heard.
    public static func seekTarget(for date: Date, in recordings: [Recording], lead: Double = 1) -> (recording: UUID, time: Double)? {
        guard let recording = recordings.filter({ $0.contains(date) }).max(by: { $0.start < $1.start }) else { return nil }
        let offset = date.timeIntervalSince(recording.start)
        return (recording.id, min(max(offset - lead, 0), recording.duration))
    }

    /// Indices of the strokes drawn during `recording`, in drawing order.
    public static func strokes(of dates: [Date?], during recording: Recording) -> [Int] {
        dates.indices
            .filter { dates[$0].map(recording.contains) ?? false }
            .sorted { dates[$0]! < dates[$1]! }
    }
}

extension AudioSync {
    /// The strokes of one recording sorted by when they were drawn, made once
    /// per drawing change, so following the playhead is two binary searches
    /// instead of a pass over every stroke.
    public struct Timeline: Sendable {
        /// Indices of the strokes drawn during the recording, earliest first.
        public let order: [Int]
        /// Seconds into the recording each of `order` was drawn.
        public let offsets: [Double]

        public init(dates: [Date?], recording: Recording) {
            var pairs: [(index: Int, offset: Double)] = []
            for (index, date) in dates.enumerated() {
                if let date, recording.contains(date) { pairs.append((index, date.timeIntervalSince(recording.start))) }
            }
            pairs.sort { $0.offset < $1.offset }
            order = pairs.map(\.index)
            offsets = pairs.map(\.offset)
        }

        /// Positions in `order`: `[..<recent]` written, `[recent..<upcoming]`
        /// drawn in the last `recent` seconds, `[upcoming...]` not yet drawn.
        /// Matches `AudioSync.phase` stroke by stroke.
        public func split(at time: Double, recent window: Double = AudioSync.recentWindow) -> (recent: Int, upcoming: Int) {
            (firstIndex(after: time - window), firstIndex(after: time))
        }

        /// The first position whose offset is greater than `value`.
        private func firstIndex(after value: Double) -> Int {
            var low = 0, high = offsets.count
            while low < high {
                let mid = (low + high) / 2
                if offsets[mid] > value { high = mid } else { low = mid + 1 }
            }
            return low
        }
    }
}

extension Note {
    /// Files of every recording and its transcript.
    public var recordingFiles: [String] {
        recordings.flatMap { [$0.file] + ($0.transcriptFile.map { [$0] } ?? []) }
    }
}
