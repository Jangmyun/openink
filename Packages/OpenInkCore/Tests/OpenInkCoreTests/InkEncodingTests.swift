import Foundation
import Testing
@testable import OpenInkCore

@Suite struct InkEncodingTests {
    private func stroke(points: Int, seed: Double = 0) -> InkStroke {
        InkStroke(tool: .pen, color: "#000000FF", width: 2, points: (0..<points).map { i in
            let t = Double(i) + seed
            return InkPoint(location: Point(x: 1000.1 + t * 3.7, y: -52.3 + t * 1.9), timeOffset: t * 0.011,
                            size: Size(width: 2.3, height: 2.4), opacity: 0.93, pressure: 0.41,
                            azimuth: 1.2, altitude: 0.8)
        }, createdAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func packedPointsRoundTripAtFloat32Precision() throws {
        let original = stroke(points: 30)
        let decoded = try JSONDecoder().decode(InkStroke.self, from: JSONEncoder().encode(original))
        #expect(decoded.points.count == 30)
        for (a, b) in zip(original.points, decoded.points) {
            #expect(abs(a.location.x - b.location.x) < 0.001)
            #expect(abs(a.location.y - b.location.y) < 0.001)
            #expect(abs(a.timeOffset - b.timeOffset) < 0.0001)
            #expect(abs(a.size.width - b.size.width) < 0.0001)
            #expect(abs(a.opacity - b.opacity) < 0.0001)
            #expect(abs(a.pressure - b.pressure) < 0.0001)
            #expect(abs(a.azimuth - b.azimuth) < 0.0001)
            #expect(abs(a.altitude - b.altitude) < 0.0001)
        }
        #expect(decoded.tool == original.tool && decoded.color == original.color && decoded.width == original.width)
        #expect(decoded.createdAt == original.createdAt)
        // A second save changes nothing: values are already Float32.
        let again = try JSONDecoder().decode(InkStroke.self, from: JSONEncoder().encode(decoded))
        #expect(again == decoded)
    }

    @Test func writesPackedPoints() throws {
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(stroke(points: 3))) as? [String: Any])
        #expect(json["points"] == nil)
        let packed = try #require(json["packedPoints"] as? String)
        #expect(Data(base64Encoded: packed)?.count == 3 * 9 * 4)
    }

    @Test func readsFormatVersion1Points() throws {
        let old = ##"""
        {"tool":"marker","color":"#FF0000FF","width":4,"createdAt":0,
         "points":[{"location":{"x":1.5,"y":2},"timeOffset":0.25,"size":{"width":4,"height":4},
                    "opacity":0.5,"pressure":1,"azimuth":0,"altitude":1.5}]}
        """##
        let decoded = try JSONDecoder().decode(InkStroke.self, from: Data(old.utf8))
        #expect(decoded.tool == .marker)
        #expect(decoded.points == [InkPoint(location: Point(x: 1.5, y: 2), timeOffset: 0.25, size: Size(width: 4, height: 4),
                                            opacity: 0.5, pressure: 1, azimuth: 0, altitude: 1.5)])
    }

    @Test func rejectsTruncatedPackedPoints() {
        let bad = ##"{"tool":"pen","color":"#000000FF","width":1,"packedPoints":"AAAA"}"##
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(InkStroke.self, from: Data(bad.utf8)) }
    }

    @Test func emptyStrokeRoundTrips() throws {
        let empty = InkStroke(tool: .pen, color: "#000000FF", width: 1, points: [])
        #expect(try JSONDecoder().decode(InkStroke.self, from: JSONEncoder().encode(empty)) == empty)
    }

    @Test func newerFormatIsRefused() throws {
        let store = try NoteStore(directory: FileManager.default.temporaryDirectory.appending(path: "OpenInkTests-\(UUID().uuidString)"))
        let note = Note(title: "Future", kind: .infinite)
        try store.save(note)
        let metaURL = store.folder(for: note.id).appending(path: "meta.json")
        var meta = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: metaURL)) as? [String: Any])
        meta["formatVersion"] = NoteMetadata.currentFormatVersion + 1
        try JSONSerialization.data(withJSONObject: meta).write(to: metaURL)
        #expect(throws: NoteError.newerFormat(NoteMetadata.currentFormatVersion + 1)) { try store.load(note.id) }
    }

    /// 20 000 strokes × 24 points decoded well under the old 2.1 s (debug builds are slower; loose bound).
    @Test func decodingIsFast() throws {
        let content = InkContent(strokes: (0..<20_000).map { stroke(points: 24, seed: Double($0)) })
        let data = try JSONEncoder().encode(content)
        let start = Date()
        let decoded = try JSONDecoder().decode(InkContent.self, from: data)
        let elapsed = Date().timeIntervalSince(start)
        #expect(decoded.strokes.count == 20_000)
        #expect(elapsed < 2.0, "decode took \(elapsed) s")
        print("[bench] 20k strokes: \(data.count / 1_000_000) MB, decode \(Int(elapsed * 1000)) ms")
    }

    /// A tilted pencil's shading width, texture threshold and jitter, and the
    /// texture seed, survive saving; strokes without them stay without.
    @Test func pencilTextureRoundTrips() throws {
        let points = (0..<5).map { i in
            InkPoint(location: Point(x: Double(i) * 10, y: 0), size: Size(width: 2, height: 2), opacity: 0.5,
                     secondaryScale: 3.5 + Double(i), threshold: 0.25, lateralJitter: 0.125)
        }
        let pencil = InkStroke(tool: .pencil, color: "#000000FF", width: 2, points: points, randomSeed: 123_456)
        let decoded = try JSONDecoder().decode(InkStroke.self, from: JSONEncoder().encode(pencil))
        #expect(decoded == pencil)
        #expect(decoded.atStoredPrecision == pencil)

        let plain = stroke(points: 3)
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        #expect(json["packedTexture"] == nil && json["randomSeed"] == nil)
        #expect(try JSONDecoder().decode(InkStroke.self, from: JSONEncoder().encode(plain)).points.allSatisfy { $0.secondaryScale == nil })
    }

    /// A version that doesn't know the texture field still reads the stroke.
    @Test func textureFieldIsOptionalForOlderReaders() throws {
        let points = [InkPoint(location: Point(x: 0, y: 0), secondaryScale: 4), InkPoint(location: Point(x: 5, y: 5), secondaryScale: 4)]
        let data = try JSONEncoder().encode(InkStroke(tool: .pencil, color: "#000000FF", width: 2, points: points))
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["packedTexture"] = nil
        let old = try JSONDecoder().decode(InkStroke.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.points.count == 2 && old.points[0].secondaryScale == nil)
    }
}
