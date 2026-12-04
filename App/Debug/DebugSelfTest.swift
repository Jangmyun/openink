#if DEBUG
import Foundation
import OpenInkCore
import PencilKit

/// `-debugSelfTest`: saves and reloads a synthetic drawing through
/// `NoteDocument` in a temporary store and logs the result. Never touches
/// the user's notes.
@MainActor
enum DebugSelfTest {
    static func runIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-debugSelfTest") else { return }
        Task { await run() }
    }

    private static func run() async {
        let dir = URL.temporaryDirectory.appending(path: "selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let store = try NoteStore(directory: dir)
            let note = Note(title: "self test", kind: .infinite, paper: .default)
            try store.save(note)

            var saved: [NoteMetadata] = []
            let document = NoteDocument(note: note, store: store) { saved.append($0) }
            let strokeCount = 2000
            let drawing = PKDrawing(strokes: (0..<strokeCount).map { i in
                let y = CGFloat(i) * 4
                let points = (0..<40).map { j in
                    PKStrokePoint(location: CGPoint(x: CGFloat(j) * 3, y: y), timeOffset: Double(j) * 0.01,
                                  size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }
                return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
            })

            let clock = ContinuousClock()
            let changeTime = clock.measure { document.drawingChanged(drawing) }
            let saveCallTime = clock.measure { document.saveNow() }
            // Wait for the background write.
            for _ in 0..<100 where saved.isEmpty { try await Task.sleep(for: .milliseconds(50)) }

            let loaded = try store.load(note.id)
            let inkStrokes = loaded.blocks.values.reduce(0) { total, block in
                if case .ink(let content) = block.content { return total + content.strokes.count }
                return total
            }
            let thumbnail = FileManager.default.fileExists(atPath: store.thumbnailURL(for: note.id).path())
            let ok = inkStrokes == strokeCount && !saved.isEmpty && thumbnail
            print("[OpenInk] selftest \(ok ? "PASS" : "FAIL"): strokes \(inkStrokes)/\(strokeCount), thumbnail \(thumbnail), drawingChanged \(changeTime), saveNow \(saveCallTime)")
        } catch {
            print("[OpenInk] selftest FAIL: \(error)")
        }
    }
}
#endif
