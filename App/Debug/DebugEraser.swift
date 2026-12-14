#if DEBUG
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
        print("[OpenInk] eraser width pixel \(failures.isEmpty ? "PASS" : "FAIL"): widths read back \(widths) in \(range)"
              + (failures.isEmpty ? "" : "; " + failures.joined(separator: "; ")))
    }
}
#endif
