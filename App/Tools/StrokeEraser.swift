import OpenInkCore
import PencilKit

/// One pass of OpenInk's stroke eraser, from touch down to lift. PencilKit's
/// own (`.vector`) eraser takes no width, so OpenInk removes whole strokes
/// itself: every stroke the round tip, `width` across, touches along the
/// pencil's path. The canvas shows `drawing` as strokes go; the caller
/// registers the whole pass as one undo step when the pencil lifts.
///
/// `PKDrawing.strokes` copies every stroke each time it's read, so the
/// strokes are read once when the pass starts, each stroke's render bounds
/// rule out most of them for every move, and only strokes near the tip have
/// their paths sampled (once, then kept).
@MainActor
final class StrokeEraser {
    /// The drawing when the pass started.
    let original: PKDrawing
    private let strokes: [PKStroke]
    private let bounds: [CGRect]
    private var erased: [Bool]
    /// Each sampled stroke's visible pieces: points and half widths, in drawing points.
    private var lines: [Int: [(points: [Point], halfWidths: [Double])]] = [:]
    private(set) var erasedCount = 0

    init(_ drawing: PKDrawing) {
        original = drawing
        strokes = drawing.strokes
        bounds = strokes.map(\.renderBounds)
        erased = Array(repeating: false, count: strokes.count)
    }

    /// The drawing without the strokes erased so far.
    var drawing: PKDrawing {
        var result = original
        var kept: [PKStroke] = []
        kept.reserveCapacity(strokes.count - erasedCount)
        for (index, stroke) in strokes.enumerated() where !erased[index] { kept.append(stroke) }
        result.strokes = kept
        return result
    }

    /// Erases the strokes a tip `width` across touches along `path` (drawing
    /// points; one point for a tap). Returns whether any went.
    @discardableResult
    func erase(along path: [CGPoint], width: CGFloat) -> Bool {
        guard !path.isEmpty, width > 0 else { return false }
        let radius = width / 2
        var box = CGRect(origin: path[0], size: .zero)
        for point in path.dropFirst() { box = box.union(CGRect(origin: point, size: .zero)) }
        // Render bounds include the ink's width, so the tip's radius is all the slack needed.
        box = box.insetBy(dx: -radius - 1, dy: -radius - 1)
        let tip = path.map { Point(x: $0.x, y: $0.y) }
        var changed = false
        for index in strokes.indices where !erased[index] && bounds[index].intersects(box) {
            let pieces = lines[index] ?? sample(strokes[index])
            lines[index] = pieces
            if pieces.contains(where: { EraserGeometry.touches(path: tip, radius: radius, line: $0.points, halfWidths: $0.halfWidths) }) {
                erased[index] = true
                erasedCount += 1
                changed = true
            }
        }
        return changed
    }

    /// The stroke's visible pieces (a stroke cut by the pixel eraser has a
    /// mask), sampled every 2 points along its curve.
    private func sample(_ stroke: PKStroke) -> [(points: [Point], halfWidths: [Double])] {
        let transform = stroke.transform
        let scale = sqrt(abs(transform.a * transform.d - transform.b * transform.c))
        let piece = { (points: [PKStrokePoint]) -> (points: [Point], halfWidths: [Double]) in
            (points.map { let p = $0.location.applying(transform); return Point(x: p.x, y: p.y) },
             // The nib's mean size: a marker's is wider than it is tall.
             points.map { Double($0.size.width + $0.size.height) / 4 * scale })
        }
        if stroke.mask == nil {
            return [piece(Array(stroke.path.interpolatedPoints(by: .distance(2))))]
        }
        return stroke.maskedPathRanges.map { piece(Array(stroke.path.interpolatedPoints(in: $0, by: .distance(2)))) }
    }
}
