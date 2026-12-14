#if DEBUG
import OpenInkCore
import PencilKit
import UIKit

extension InfiniteCanvasView.Coordinator {
    /// `-debugUI eraserWidth`: the eraser erases with the width chosen in the
    /// tool bar. The pixel eraser is PencilKit's `.fixedWidthBitmap` with each
    /// slot's width. Logs `eraser width PASS/FAIL`.
    func debugEraserWidth() async {
        guard let container else { return print("[OpenInk] eraser width FAIL: no canvas") }
        let canvas = container.canvas
        print("[OpenInk] eraser width ranges: vector \(PKEraserTool.EraserType.vector.validWidthRange) default \(PKEraserTool.EraserType.vector.defaultWidth), "
              + "bitmap \(PKEraserTool.EraserType.bitmap.validWidthRange) default \(PKEraserTool.EraserType.bitmap.defaultWidth), "
              + "fixedWidthBitmap \(PKEraserTool.EraserType.fixedWidthBitmap.validWidthRange) default \(PKEraserTool.EraserType.fixedWidthBitmap.defaultWidth)")
        tools.select(.eraser)
        tools.setEraserMode(.pixel)
        let range = PKEraserTool.EraserType.fixedWidthBitmap.validWidthRange
        var failures: [String] = []
        var widths: [CGFloat] = []
        for index in ToolPalette.eraserWidths(.pixel).indices {
            tools.setWidthIndex(index)
            // The view applies the new tool on its next update.
            try? await Task.sleep(for: .milliseconds(300))
            let eraser = canvas.tool as? PKEraserTool
            let expected = ToolPalette.eraserWidths(.pixel)[index]
            widths.append(eraser?.width ?? -1)
            if eraser?.eraserType != .fixedWidthBitmap || abs((eraser?.width ?? 0) - expected) > 0.01
                || !range.contains(expected) || abs(tools.eraserWidth - expected) > 0.01 {
                failures.append("pixel slot \(index): tool \(eraser.map { "\($0.eraserType) \($0.width)" } ?? "none"), expected \(expected)")
            }
        }
        if Set(widths).count != widths.count { failures.append("pixel slots not distinct \(widths)") }
        if !canvas.drawingGestureRecognizer.isEnabled { failures.append("PencilKit's drawing is off with the pixel eraser") }
        print("[OpenInk] eraser width pixel \(failures.isEmpty ? "PASS" : "FAIL"): widths read back \(widths) in \(range)"
              + (failures.isEmpty ? "" : "; " + failures.joined(separator: "; ")))

        // The stroke eraser: a thin and a thick width on the page (the thin one
        // over a tape too, the thick one with "back to previous tool"), and the
        // thin one in the zoom window when it's open.
        var passes: [(index: Int, zoom: Bool)] = [(0, false), (2, false)]
        if container.zoomWindow != nil { passes.append((0, true)) }
        var ok = true
        for pass in passes {
            ok = await debugStrokeEraserPass(widthIndex: pass.index, inZoomWindow: pass.zoom) && ok
        }
        await debugStrokeEraserBench()
        print("[OpenInk] eraser width \(ok && failures.isEmpty ? "PASS" : "FAIL")")
    }

    /// One stroke eraser pass along a straight path, through the eraser
    /// watcher's callbacks as a touch drives them. Strokes 1.5 points inside
    /// the tip's reach must go as the tip passes, those 1.5 points outside it
    /// stay; one undo brings them back and redo takes them again.
    private func debugStrokeEraserPass(widthIndex: Int, inZoomWindow: Bool) async -> Bool {
        guard let container else { return false }
        let canvas = container.canvas
        let window = inZoomWindow ? container.zoomWindow : nil
        let withTape = widthIndex == 0 && !inZoomWindow
        let returning = widthIndex == 2
        let name = "\(inZoomWindow ? "zoom window" : "page") slot \(widthIndex)"
        tools.select(.pen)
        tools.select(.eraser)
        tools.setEraserMode(.stroke)
        tools.setWidthIndex(widthIndex)
        tools.setEraserReturnsToPrevious(returning)
        defer { tools.setEraserReturnsToPrevious(false) }
        try? await Task.sleep(for: .milliseconds(300))
        var failures: [String] = []
        if canvas.drawingGestureRecognizer.isEnabled { failures.append("PencilKit's drawing is on") }

        let width = tools.eraserWidth
        let reach = width / 2 + 1   // the test strokes are 2 points wide
        let length: CGFloat = inZoomWindow ? 150 : 300
        let area = CGSize(width: length + 2 * reach + 160, height: 2 * reach + 80)
        let corner = debugEmptySpot(area)
        let start = CGPoint(x: corner.x + reach + 80, y: corner.y + area.height / 2)
        let end = CGPoint(x: start.x + length, y: start.y)
        if let window { window.debugMoveBox(to: CGPoint(x: start.x - 60, y: start.y - window.box.height / 2)) }

        // Name, stroke, and whether the tip reaches it.
        let near = reach - 1.5, far = reach + 1.5
        let tests: [(String, PKStroke, Bool)] = [
            ("near above", debugLine(CGPoint(x: start.x + 20, y: start.y - near), CGPoint(x: end.x - 20, y: start.y - near)), true),
            ("near below", debugLine(CGPoint(x: start.x + 20, y: start.y + near), CGPoint(x: end.x - 20, y: start.y + near)), true),
            ("far above", debugLine(CGPoint(x: start.x + 20, y: start.y - far), CGPoint(x: end.x - 20, y: start.y - far)), false),
            ("far below", debugLine(CGPoint(x: start.x + 20, y: start.y + far), CGPoint(x: end.x - 20, y: start.y + far)), false),
            ("crossing", debugLine(CGPoint(x: start.x + length / 2, y: start.y - reach - 30), CGPoint(x: start.x + length / 2, y: start.y + reach + 30)), true),
            ("past the end", debugLine(CGPoint(x: end.x + near, y: start.y), CGPoint(x: end.x + near + 50, y: start.y)), true),
            ("before the start", debugLine(CGPoint(x: start.x - far - 50, y: start.y), CGPoint(x: start.x - far, y: start.y)), false),
        ]
        let bounds = tests.map(\.1.renderBounds)
        let present = { (drawing: PKDrawing) -> [Bool] in
            let all = Set(drawing.strokes.map { "\($0.renderBounds)" })
            return bounds.map { all.contains("\($0)") }
        }
        let before = canvas.drawing
        var withTests = before
        withTests.strokes.append(contentsOf: tests.map(\.1))
        setDrawing(withTests, previous: before, on: canvas)
        var tapeID: BlockID?
        if withTape {
            let x = start.x + length * 0.8
            tapeID = onAddTape?([CGPoint(x: x, y: start.y - 40), CGPoint(x: x, y: start.y + 40)], 20, TapeContent.colors[0])
        }
        // Let the tape reach the canvas, and close this undo group.
        try? await Task.sleep(for: .milliseconds(400))
        let added = canvas.drawing
        let strokeCount = added.strokes.count

        // The path, through the watcher's own conversion: from the page's
        // screen points, or the zoom window's panel.
        let path = stride(from: 0, through: length, by: 6).map { CGPoint(x: start.x + $0, y: start.y) }
        let watcher = window?.eraserWatcher ?? eraserWatcher
        let fed = path.map { point -> CGPoint in
            if let window { return watcher.toCanvas(window.debugPanelPoint(point)) }
            return watcher.toCanvas(CGPoint(x: point.x * canvas.zoomScale - canvas.contentOffset.x,
                                            y: point.y * canvas.zoomScale - canvas.contentOffset.y))
        }
        let drift = zip(fed, path).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
        if drift > 0.01 { failures.append("touch points off by \(drift)") }
        let changes = drawingChanges
        var sofar: [CGPoint] = []
        var goneMidway = false, reportedMidway = false
        for (i, point) in fed.enumerated() {
            sofar.append(point)
            guard i % 4 == 3 || i == fed.count - 1 else { continue }
            watcher.onMove?(sofar)
            // Past the crossing stroke: it's gone from the canvas already, but not yet from the note.
            if !goneMidway, point.x > start.x + length / 2 + reach + 6 {
                goneMidway = !present(canvas.drawing)[4]
                reportedMidway = drawingChanges != changes
            }
        }
        watcher.onEnd?(sofar)
        if !goneMidway { failures.append("crossing stroke still there as the tip passed") }
        if reportedMidway { failures.append("note told of the drawing mid-pass") }
        if drawingChanges == changes { failures.append("note not told of the drawing on lift") }
        try? await Task.sleep(for: .milliseconds(400))
        let erased = canvas.drawing
        let after = present(erased)
        for (i, test) in tests.enumerated() where after[i] == test.2 {
            failures.append("\(test.0) \(test.2 ? "kept" : "erased")")
        }
        let expectedCount = strokeCount - tests.filter(\.2).count
        if erased.strokes.count != expectedCount { failures.append("\(erased.strokes.count) strokes left, expected \(expectedCount)") }
        if let tapeID, tapes.contains(where: { $0.id == tapeID }) { failures.append("tape kept") }
        if returning, tools.current != .pen { failures.append("didn't go back to the pen (\(tools.current))") }

        tools.undo()
        try? await Task.sleep(for: .milliseconds(400))
        if canvas.drawing.strokes.count != strokeCount || present(canvas.drawing).contains(false) {
            failures.append("one undo brought back \(canvas.drawing.strokes.count - erased.strokes.count) of \(strokeCount - erased.strokes.count) strokes")
        }
        if let tapeID, !tapes.contains(where: { $0.id == tapeID }) { failures.append("undo didn't bring the tape back") }
        tools.redo()
        try? await Task.sleep(for: .milliseconds(400))
        if canvas.drawing.strokes.count != expectedCount || present(canvas.drawing) != after { failures.append("redo didn't erase them again") }
        if let tapeID, tapes.contains(where: { $0.id == tapeID }) { failures.append("redo kept the tape") }

        print("[OpenInk] eraser width stroke \(failures.isEmpty ? "PASS" : "FAIL"): \(name), width \(width) at zoom "
              + "\(String(format: "%.2f", canvas.zoomScale)), \(tests.filter(\.2).count) of \(tests.count) test strokes "
              + "erased\(withTape ? " and a tape" : "")\(returning ? ", back to the pen" : "")"
              + (failures.isEmpty ? "" : "; " + failures.joined(separator: "; ")))
        return failures.isEmpty
    }

    /// The stroke eraser's thickest tip dragged across the visible ink: how
    /// long each move takes. The pass is cancelled, which puts it all back.
    private func debugStrokeEraserBench() async {
        guard let container else { return }
        let canvas = container.canvas
        tools.select(.eraser)
        tools.setEraserMode(.stroke)
        tools.setWidthIndex(2)
        try? await Task.sleep(for: .milliseconds(300))
        let before = canvas.drawing
        let visible = CGRect(x: canvas.contentOffset.x / canvas.zoomScale, y: canvas.contentOffset.y / canvas.zoomScale,
                             width: canvas.bounds.width / canvas.zoomScale, height: canvas.bounds.height / canvas.zoomScale)
        // A zigzag across the screen, 4 points per event as a 240 Hz pencil gives.
        var points: [CGPoint] = []
        var times: [Double] = []
        for i in 0..<240 {
            let t = CGFloat(i) / 239
            points.append(CGPoint(x: visible.minX + visible.width * t, y: visible.midY + sin(t * 12) * visible.height * 0.3))
            guard i % 4 == 3 else { continue }
            let started = CACurrentMediaTime()
            eraserWatcher.onMove?(points)
            times.append((CACurrentMediaTime() - started) * 1000)
        }
        let erased = before.strokes.count - canvas.drawing.strokes.count
        eraserWatcher.onCancel?()
        let restored = canvas.drawing.strokes.count == before.strokes.count
        print("[OpenInk] eraser width bench: \(before.strokes.count) strokes, \(erased) erased in \(times.count) moves, "
              + "\(String(format: "%.1f", times.reduce(0, +) / Double(max(times.count, 1)))) ms a move on average, "
              + "\(String(format: "%.1f", times.max() ?? 0)) ms at most; cancel put them back \(restored)")
    }

    /// The top-left corner of a spot on screen (canvas points) with no ink,
    /// tape or block in it, or one right of the ink.
    private func debugEmptySpot(_ size: CGSize) -> CGPoint {
        guard let canvas = container?.canvas else { return .zero }
        let taken = canvas.drawing.strokes.map(\.renderBounds) + tapes.map(\.frame) + items.map(\.frame)
            + texts.map(\.frame) + tables.map(\.frame) + maths.map(\.frame) + images.map(\.bounds)
        let visible = CGRect(x: canvas.contentOffset.x / canvas.zoomScale, y: canvas.contentOffset.y / canvas.zoomScale,
                             width: canvas.bounds.width / canvas.zoomScale, height: canvas.bounds.height / canvas.zoomScale)
            .insetBy(dx: 40, dy: 80)
        for y in stride(from: visible.minY, through: visible.maxY - size.height, by: 20) {
            for x in stride(from: visible.minX, through: visible.maxX - size.width, by: 20) {
                let spot = CGRect(origin: CGPoint(x: x, y: y), size: size).insetBy(dx: -10, dy: -10)
                if !taken.contains(where: { $0.intersects(spot) }) { return CGPoint(x: x, y: y) }
            }
        }
        let ink = canvas.drawing.bounds
        return ink.isNull ? visible.origin : CGPoint(x: ink.maxX + 200, y: ink.minY)
    }

    /// A straight red monoline stroke 2 points wide.
    private func debugLine(_ a: CGPoint, _ b: CGPoint) -> PKStroke {
        let steps = max(Int(hypot(b.x - a.x, b.y - a.y) / 4), 2)
        // The ends repeated, so the curve runs all the way to them.
        let ts = [0.0] + (0...steps).map { CGFloat($0) / CGFloat(steps) } + [1.0]
        let points = ts.enumerated().map { i, t in
            PKStrokePoint(location: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), timeOffset: Double(i) * 0.01,
                          size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.monoline, color: .systemRed), path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }
}
#endif
