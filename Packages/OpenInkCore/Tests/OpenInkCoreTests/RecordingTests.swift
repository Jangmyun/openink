import Foundation
import Testing
@testable import OpenInkCore

@Suite struct RecordingTests {
    private let start = Date(timeIntervalSinceReferenceDate: 787_300_000.125)

    private func stroke(at date: Date?, x: Double = 0) -> InkStroke {
        InkStroke(tool: .pen, color: "#000000FF", width: 2,
                  points: [InkPoint(location: Point(x: x, y: 0)), InkPoint(location: Point(x: x + 10, y: 5), timeOffset: 0.25)],
                  createdAt: date)
    }

    @Test func notesWithoutRecordingsKeepTheirJSONAndFormat() throws {
        var note = Note(title: "plain", kind: .infinite)
        try note.setCanvasInk([stroke(at: start)])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(note), as: UTF8.self)
        #expect(!json.contains("recordings"))
        #expect(!json.contains("transcriptText"))
        #expect(note.formatVersion == 2)
        // Emptying the list removes the field again.
        note.recordings = [Recording(file: "a.m4a", start: start, duration: 1)]
        note.recordings = []
        #expect(!String(decoding: try encoder.encode(note), as: UTF8.self).contains("recordings"))
        // A note written without the fields reads back the same.
        let decoded = try JSONDecoder().decode(Note.self, from: encoder.encode(note))
        #expect(decoded == note)
        #expect(decoded.recordings.isEmpty)
    }

    @Test func olderMetadataDecodesWithoutTranscript() throws {
        let metaJSON = #"{"formatVersion":7,"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"old","kind":"page","createdAt":0,"updatedAt":0}"#
        let meta = try JSONDecoder().decode(NoteMetadata.self, from: Data(metaJSON.utf8))
        #expect(meta.transcriptText == nil)
        let recordingJSON = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","file":"a.m4a","start":10}"#
        let recording = try JSONDecoder().decode(Recording.self, from: Data(recordingJSON.utf8))
        #expect(recording.duration == 0)
        #expect(recording.transcriptFile == nil)
    }

    @Test func recordingsRoundTripWithStrokeDatesAndNeedFormatEight() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "rec-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try NoteStore(directory: directory)
        var note = Note(title: "lecture", kind: .infinite)
        let dates = [start.addingTimeInterval(1.5), start.addingTimeInterval(4.0625), start.addingTimeInterval(9.3)]
        try note.setCanvasInk(dates.enumerated().map { stroke(at: $1, x: Double($0) * 40) })
        let names = Recording.fileNames(for: UUID())
        note.recordings = [Recording(file: names.audio, start: start, duration: 12.5, transcriptFile: names.transcript)]
        note.transcriptText = "선형대수 첫 시간"
        #expect(note.formatVersion == 8)
        #expect(note.metadata.formatVersion == 8)
        #expect(NoteMetadata.currentFormatVersion >= 8)
        try store.attach(Data([1, 2, 3]), as: names.audio, to: note.id)
        try store.attach(Data("{}".utf8), as: names.transcript, to: note.id)
        try store.save(note)

        let loaded = try store.load(note.id)
        #expect(loaded.recordings == note.recordings)
        #expect(loaded.transcriptText == "선형대수 첫 시간")
        // Stroke dates survive at full precision (they anchor audio sync).
        let loadedDates = loaded.canvasInk().compactMap(\.createdAt).sorted()
        #expect(loadedDates == dates)
        #expect(try store.list().first?.transcriptText == "선형대수 첫 시간")

        // Duplicating copies the audio and transcript.
        let copy = try store.duplicate(note.id, title: "copy")
        #expect(try store.load(copy.id).recordings == note.recordings)
        #expect(FileManager.default.fileExists(atPath: store.attachmentURL(names.audio, of: copy.id).path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: store.attachmentURL(names.transcript, of: copy.id).path(percentEncoded: false)))
    }

    @Test func phasesFollowThePlayhead() {
        let recording = Recording(file: "a.m4a", start: start, duration: 20)
        let dates: [Date?] = [nil, start.addingTimeInterval(-5), start.addingTimeInterval(2), start.addingTimeInterval(8),
                              start.addingTimeInterval(9.5), start.addingTimeInterval(15), start.addingTimeInterval(30)]
        let phases = AudioSync.phases(of: dates, in: recording, at: 10)
        #expect(phases == [.unrelated, .unrelated, .written, .recent, .recent, .upcoming, .unrelated])
        #expect(AudioSync.phases(of: dates, in: recording, at: 0)[2] == .upcoming)
        #expect(AudioSync.strokes(of: dates, during: recording) == [2, 3, 4, 5])
    }

    @Test func timelineMatchesPhases() {
        let recording = Recording(file: "a.m4a", start: start, duration: 60)
        var generator = SystemRandomNumberGenerator()
        let dates: [Date?] = (0..<500).map { i in
            i % 17 == 0 ? nil : start.addingTimeInterval(Double.random(in: -10...70, using: &generator))
        }
        let timeline = AudioSync.Timeline(dates: dates, recording: recording)
        #expect(timeline.order == AudioSync.strokes(of: dates, during: recording))
        for time in stride(from: -1.0, through: 62, by: 0.37) {
            let phases = AudioSync.phases(of: dates, in: recording, at: time)
            let split = timeline.split(at: time)
            var expected = [AudioSync.Phase](repeating: .unrelated, count: dates.count)
            for (position, index) in timeline.order.enumerated() {
                expected[index] = position < split.recent ? .written : position < split.upcoming ? .recent : .upcoming
            }
            #expect(phases == expected)
        }
    }

    @Test func seekingFromAStrokeFindsItsRecording() {
        let first = Recording(file: "a.m4a", start: start, duration: 60)
        let second = Recording(file: "b.m4a", start: start.addingTimeInterval(100), duration: 30)
        let target = AudioSync.seekTarget(for: start.addingTimeInterval(110), in: [first, second])
        #expect(target?.recording == second.id)
        #expect(abs((target?.time ?? -1) - 9) < 1e-6)
        // Near the start: clamped to 0.
        #expect(AudioSync.seekTarget(for: start.addingTimeInterval(0.4), in: [first, second])?.time == 0)
        // Between recordings: nothing to play.
        #expect(AudioSync.seekTarget(for: start.addingTimeInterval(80), in: [first, second]) == nil)
    }

    @Test func transcriptSegmentsAndSearch() throws {
        let words: [(text: String, start: Double, duration: Double)] = [
            ("오늘은", 0.2, 0.4), ("행렬식을", 0.7, 0.5), ("배웁니다", 1.3, 0.5),
            ("Determinant", 4.0, 0.6), ("of", 4.7, 0.1), ("a", 4.9, 0.1), ("matrix", 5.1, 0.4),
        ]
        let segments = Transcript.grouping(words: words)
        #expect(segments.count == 2)
        #expect(segments[0].text == "오늘은 행렬식을 배웁니다")
        #expect(segments[1].start == 4.0)
        let transcript = Transcript(locale: "ko-KR", segments: segments)
        #expect(transcript.text == "오늘은 행렬식을 배웁니다 Determinant of a matrix")
        #expect(transcript.segment(at: 0.3) == 0)
        #expect(transcript.segment(at: 4.5) == 1)
        #expect(transcript.segment(at: 0.1) == nil)
        #expect(transcript.segments(matching: "MATRIX") == [1])
        #expect(transcript.segments(matching: "행렬") == [0])
        #expect(transcript.segments(matching: "  ").isEmpty)
        let decoded = try JSONDecoder().decode(Transcript.self, from: JSONEncoder().encode(transcript))
        #expect(decoded == transcript)
        #expect(try JSONDecoder().decode(Transcript.self, from: Data("{}".utf8)).segments.isEmpty)
    }

    @Test func mergeKeepsBothSidesTranscriptText() {
        var base = Note(title: "n", kind: .infinite)
        base.transcriptText = "첫 시간"
        var local = base, remote = base
        local.recordings = [Recording(file: "a.m4a", start: start, duration: 5)]
        local.transcriptText = "첫 시간\n행렬식"
        remote.recordings = [Recording(file: "b.m4a", start: start.addingTimeInterval(9), duration: 5)]
        remote.transcriptText = "첫 시간\nmatrix"
        let merged = NoteMerge.merge(base: base, local: local, remote: remote).note
        #expect(merged.transcriptText == "첫 시간\n행렬식\nmatrix")
        #expect(merged.recordings.count == 2)
    }

    @Test func duplicateSkipsRecordingsWhoseAudioIsMissing() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "rec-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try NoteStore(directory: directory)
        var note = Note(title: "n", kind: .infinite)
        let present = Recording(file: "rec-a.m4a", start: start, duration: 5, transcriptFile: "rec-a.transcript.json")
        let missing = Recording(file: "rec-b.m4a", start: start.addingTimeInterval(9), duration: 5)
        note.recordings = [present, missing]
        try store.attach(Data([1]), as: present.file, to: note.id)
        try store.save(note)
        let copy = try store.load(store.duplicate(note.id, title: "copy").id)
        #expect(copy.recordings.map(\.id) == [present.id])
        #expect(copy.recordings.first?.transcriptFile == nil)
    }

    @Test func mergeKeepsRecordingsByIDAndHonorsDeletes() {
        var base = Note(title: "n", kind: .infinite)
        let kept = Recording(file: "a.m4a", start: start, duration: 5)
        let deleted = Recording(file: "b.m4a", start: start.addingTimeInterval(10), duration: 5)
        base.recordings = [kept, deleted]
        var local = base
        local.recordings = [kept]                  // deleted here
        let added = Recording(file: "c.m4a", start: start.addingTimeInterval(20), duration: 5)
        var remote = base
        var transcribed = kept
        transcribed.transcriptFile = "a.transcript.json"
        remote.recordings = [transcribed, deleted, added]
        let merged = NoteMerge.merge(base: base, local: local, remote: remote).note
        #expect(merged.recordings.map(\.id) == [kept.id, added.id])
        #expect(merged.recordings.first?.transcriptFile == "a.transcript.json")
    }
}
