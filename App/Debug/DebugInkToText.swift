#if DEBUG
import CoreText
import OpenInkCore
import PencilKit
import SwiftUI
import UIKit

/// `-debugUI inkToText` and `inkToTextSheet` (with `-sampleLibrary`): writes
/// known words as pen strokes (glyph outlines) below the note's ink, lassoes
/// them and reads them with Vision in Korean + English, Japanese and German.
extension LassoController {
    func debugInkToText(openSheet: Bool) {
        guard DebugLaunch.sampleLibrary else {
            return print("[OpenInk] ink to text FAIL: needs -sampleLibrary (it writes sample ink into the open note)")
        }
        guard let canvas else { return }
        let resolution = InkTextRecognizer.resolution(choice: "")
        print("[OpenInk] ink to text languages: Vision supports \(InkTextRecognizer.supportedLanguages); preferred \(Locale.preferredLanguages) → automatic \(resolution.languages), unsupported \(resolution.unsupported)")

        let before = canvas.drawing
        let x = before.strokes.isEmpty ? 200 : before.bounds.minX
        let y = (before.strokes.isEmpty ? 200 : before.bounds.maxY) + 200
        // Block A: three written lines, the first two words apart and drifting down.
        let blockA = Self.glyphStrokes("Hello", at: CGPoint(x: x, y: y))
            + Self.glyphStrokes("world", at: CGPoint(x: x + 230, y: y + 8))
            + Self.glyphStrokes("안녕하세요 노트", at: CGPoint(x: x, y: y + 90))
            + Self.glyphStrokes("Buy milk 2026", at: CGPoint(x: x, y: y + 180))
        let blockB = Self.glyphStrokes("こんにちは世界", at: CGPoint(x: x, y: y + 420))
        let blockC = Self.glyphStrokes("Grüße aus München", at: CGPoint(x: x, y: y + 620))
        var after = before
        after.strokes += blockA + blockB + blockC
        commit(after, before)
        func area(_ strokes: [PKStroke]) -> CGRect {
            strokes.map(\.renderBounds).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -20, dy: -20)
        }
        // Show the words.
        let zoom = canvas.zoomScale
        canvas.setContentOffset(CGPoint(x: (x - 80) * zoom, y: (y - 120) * zoom), animated: false)

        let cases: [(name: String, area: CGRect, languages: [String], expected: [String])] = [
            ("ko+en", area(blockA), ["ko-KR", "en-US"], ["Hello world", "안녕하세요 노트", "Buy milk 2026"]),
            ("ja", area(blockB), ["ja-JP", "en-US"], ["こんにちは世界"]),
            ("de", area(blockC), ["de-DE", "en-US"], ["Grüße aus München"]),
            // Many preferred languages at once, as automatic can pass them.
            ("mixed", area(blockA), ["ko-KR", "ja-JP", "zh-Hans", "de-DE", "en-US"], ["Hello world", "안녕하세요 노트", "Buy milk 2026"]),
            ("mixed ja", area(blockB), ["ko-KR", "ja-JP", "zh-Hans", "de-DE", "en-US"], ["こんにちは世界"]),
        ]
        Task { @MainActor in
            var allPass = true
            for item in cases {
                let drawing = PKDrawing(strokes: debugSelect(item.area))
                let languages = item.languages
                let started = CACurrentMediaTime()
                let result = await Task.detached(priority: .userInitiated) {
                    InkTextRecognizer.recognize(drawing, languages: languages)
                }.value
                let ms = Int((CACurrentMediaTime() - started) * 1000)
                let lines = result.text.split(separator: "\n").map(String.init)
                let scores = zip(lines, item.expected).map { Self.similarity($0, $1) }
                let ok = lines.count == item.expected.count && scores.allSatisfy { $0 >= 0.8 }
                allPass = allPass && ok
                print("[OpenInk] ink to text \(ok ? "PASS" : "FAIL") \(item.name): \(lines.count)/\(item.expected.count) lines \(lines) expected \(item.expected), similarity \(scores.map { String(format: "%.2f", $0) }), confidence \(String(format: "%.2f", result.confidence)), \(drawing.strokes.count) strokes, \(ms) ms")
            }
            print("[OpenInk] ink to text \(allPass ? "PASS" : "FAIL"): all cases")
            guard let view else { return }
            if !openSheet { return await debugCancel(blockA, from: view) }
            _ = debugSelect(area(blockA))
            let strings = [String(localized: "텍스트로 변환"), String(localized: "복사"), String(localized: "공유"),
                           String(localized: "인식 언어: \(InkTextRecognizer.name(of: "ko-KR"))")]
            print("[OpenInk] ink to text strings: \(strings)")
            guard let model = showText(from: CGRect(x: view.bounds.midX, y: 140, width: 1, height: 1)) else {
                return print("[OpenInk] ink to text sheet FAIL: not shown")
            }
            for _ in 0..<40 where model.isRecognizing { try? await Task.sleep(for: .milliseconds(250)) }
            let shown = view.hostingController is UIHostingController<InkTextSheet>
            let ok = shown && !model.isRecognizing && model.text.contains("\n") && model.progress == 1
            print("[OpenInk] ink to text sheet \(ok ? "PASS" : "FAIL"): shown \(shown), progress \(model.progress), languages \(model.languages), text \(model.text.debugDescription)")
        }
    }

    /// Thirty copies of the block, each its own band, read in a popover that
    /// is dismissed (as by a tap outside) once reading has started: Vision
    /// must stop. Logs `ink to text cancel PASS/FAIL`.
    private func debugCancel(_ block: [PKStroke], from view: LassoView) async {
        let strokes = (0..<30).flatMap { row in
            block.map { Self.transformed($0, by: CGAffineTransform(translationX: 0, y: CGFloat(row) * 1400)) }
        }
        let model = InkTextModel(drawing: PKDrawing(strokes: strokes), choice: "")
        let host = UIHostingController(rootView: InkTextSheet(model: model, onDone: {}))
        guard let presenter = view.hostingController else { return print("[OpenInk] ink to text cancel FAIL: no presenter") }
        presenter.present(host, animated: false)
        for _ in 0..<100 where model.progress == 0 { try? await Task.sleep(for: .milliseconds(50)) }
        let started = model.progress
        host.dismiss(animated: false)
        try? await Task.sleep(for: .milliseconds(400))
        let atStop = InkTextRecognizer.debugPasses.load(ordering: .relaxed)
        try? await Task.sleep(for: .seconds(2))
        let later = InkTextRecognizer.debugPasses.load(ordering: .relaxed)
        let ok = started > 0 && started < 1 && later == atStop && model.progress < 1
        print("[OpenInk] ink to text cancel \(ok ? "PASS" : "FAIL"): dismissed at progress \(String(format: "%.2f", started)), Vision passes after stop \(later - atStop), final progress \(String(format: "%.2f", model.progress))")
    }

    /// Strokes tracing the outlines of `text` set in a system font, the
    /// baseline's left end at `origin` (canvas points).
    static func glyphStrokes(_ text: String, at origin: CGPoint, size: CGFloat = 46) -> [PKStroke] {
        let attributed = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .regular)])
        let line = CTLineCreateWithAttributedString(attributed)
        let ink = PKInk(.pen, color: .black)
        var strokes: [PKStroke] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let font = attributes[kCTFontAttributeName] else { continue }
            let ctFont = font as! CTFont   // CoreText always puts a CTFont here.
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                guard let path = CTFontCreatePathForGlyph(ctFont, glyph, nil) else { continue }
                // Glyph space has y up; the canvas has y down.
                for outline in polylines(of: path) where outline.count > 1 {
                    let points = outline.enumerated().map { index, p in
                        PKStrokePoint(location: CGPoint(x: origin.x + position.x + p.x, y: origin.y - p.y),
                                      timeOffset: Double(index) * 0.01, size: CGSize(width: 2.2, height: 2.2),
                                      opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                    }
                    strokes.append(PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: Date())))
                }
            }
        }
        return strokes
    }

    /// A path's subpaths as point lists, curves sampled.
    private static func polylines(of path: CGPath) -> [[CGPoint]] {
        var result: [[CGPoint]] = []
        var current: [CGPoint] = []
        path.applyWithBlock { element in
            let e = element.pointee
            let last = current.last ?? .zero
            switch e.type {
            case .moveToPoint:
                if current.count > 1 { result.append(current) }
                current = [e.points[0]]
            case .addLineToPoint:
                current.append(e.points[0])
            case .addQuadCurveToPoint:
                let c = e.points[0], end = e.points[1]
                for step in 1...6 {
                    let t = CGFloat(step) / 6, u = 1 - t
                    current.append(CGPoint(x: u * u * last.x + 2 * u * t * c.x + t * t * end.x,
                                           y: u * u * last.y + 2 * u * t * c.y + t * t * end.y))
                }
            case .addCurveToPoint:
                let c1 = e.points[0], c2 = e.points[1], end = e.points[2]
                for step in 1...8 {
                    let t = CGFloat(step) / 8, u = 1 - t
                    current.append(CGPoint(x: u * u * u * last.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * end.x,
                                           y: u * u * u * last.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * end.y))
                }
            case .closeSubpath:
                if let first = current.first { current.append(first) }
                if current.count > 1 { result.append(current) }
                current = []
            @unknown default:
                break
            }
        }
        if current.count > 1 { result.append(current) }
        return result
    }

    /// 1 − edit distance / length, ignoring case and spaces.
    private static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a.lowercased().filter { !$0.isWhitespace }), y = Array(b.lowercased().filter { !$0.isWhitespace })
        guard !x.isEmpty || !y.isEmpty else { return 1 }
        var row = Array(0...y.count)
        for i in 1...max(x.count, 1) where !x.isEmpty {
            var previous = row[0]
            row[0] = i
            for j in stride(from: 1, through: y.count, by: 1) {
                let old = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (x[i - 1] == y[j - 1] ? 0 : 1))
                previous = old
            }
        }
        let distance = x.isEmpty ? y.count : row[y.count]
        return 1 - Double(distance) / Double(max(x.count, y.count))
    }
}
#endif
