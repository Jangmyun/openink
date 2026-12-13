import PencilKit
import UIKit

/// Draws PencilKit ink as vector paths, for PDFs that stay sharp at any
/// zoom. Each stroke becomes round-capped segments whose width follows the
/// stroke's points. A point's `size` isn't the width PencilKit draws (that
/// also depends on the ink, force and more; a monoline draws about twice its
/// size minus 4), so each stroke's widths are scaled until it covers as
/// much as PencilKit's own drawing of it. Inks whose look comes from a
/// texture (pencil, crayon, watercolor) or a slanted nib (fountain pen, whose
/// width follows the stroke's direction) can't be drawn this way and are
/// drawn as an image, in their place in the stroke order so overlaps stay
/// right. Highlighter strokes are drawn as an image too: their chisel tip
/// makes the width follow the pen's angle. Like on screen, where the canvas
/// is a transparent layer above the paper, pictures and PDF pages, all the
/// ink is drawn into one group laid over the page: a highlighter multiplies
/// with the ink under it but not with the paper, a picture or a PDF page.
enum VectorInk {
    /// Inks drawn as paths; the rest are rasterized.
    nonisolated static func isVector(_ ink: PKInk.InkType) -> Bool {
        switch ink {
        case .pen, .monoline: true
        default: false
        }
    }

    /// Width factors already measured, by ink and the stroke's typical point (one export).
    struct Calibration {
        fileprivate var factors: [String: CGFloat] = [:]
    }

    /// Draws the strokes of `drawing` that fall in `region` into `context`,
    /// whose origin is `region`'s corner, at `scale` points per canvas point.
    /// - Parameter dark: the ink is shown on dark paper (PencilKit inverts its colors there).
    nonisolated static func draw(_ drawing: PKDrawing, in region: CGRect, scale: CGFloat,
                                 context: CGContext, dark: Bool) {
        // Consecutive strokes drawn as one image; highlighters are kept apart
        // from other inks because they're blended differently.
        var raster: [PKStroke] = []
        var rasterIsMarker = false
        var calibration = Calibration()
        // The canvas's own layer: blends inside it see only ink.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        func flushRaster() {
            guard !raster.isEmpty else { return }
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
                image = PKDrawing(strokes: raster).image(from: region, scale: scale * 3)
            }
            UIGraphicsPushContext(context)
            // A highlighter tints the ink under it instead of covering it (the
            // group has nothing else in it, so over paper it keeps its own color).
            let blend: CGBlendMode = rasterIsMarker ? .multiply : .normal
            image.draw(in: CGRect(x: 0, y: 0, width: region.width * scale, height: region.height * scale),
                       blendMode: blend, alpha: 1)
            UIGraphicsPopContext()
            raster = []
        }
        for stroke in drawing.strokes where stroke.renderBounds.intersects(region) {
            if isVector(stroke.ink.inkType) {
                flushRaster()
                let factor = widthFactor(stroke, calibration: &calibration)
                guard factor > 0 else { continue }
                draw(stroke, in: region, scale: scale, context: context, dark: dark, widthFactor: factor)
            } else {
                let isMarker = stroke.ink.inkType == .marker
                if isMarker != rasterIsMarker { flushRaster() }
                rasterIsMarker = isMarker
                raster.append(stroke)
            }
        }
        flushRaster()
    }

    /// How much wider than its points' size the stroke must be drawn to put
    /// down as much ink as PencilKit does: both drawn small, their coverage
    /// compared, and the width corrected twice. Strokes drawn with the same
    /// pen settings share the answer.
    nonisolated static func widthFactor(_ stroke: PKStroke, calibration: inout Calibration) -> CGFloat {
        let points = Array(stroke.path)
        guard !points.isEmpty else { return 1 }
        let n = CGFloat(points.count)
        let size = points.reduce(0) { $0 + $1.size.width } / n
        let force = points.reduce(0) { $0 + $1.force } / n
        let spread = (points.map(\.size.width).max() ?? 0) - (points.map(\.size.width).min() ?? 0)
        let key = "\(stroke.ink.inkType.rawValue)|\((size * 8).rounded())|\((force * 10).rounded())|\((spread * 4).rounded())"
        if let known = calibration.factors[key] { return known }

        // An isolated copy, so the measurement doesn't depend on where it sits.
        var single = stroke
        single.transform = .identity
        single.mask = nil
        let bounds = single.renderBounds.insetBy(dx: -2, dy: -2)
        guard bounds.width > 0, bounds.height > 0 else { return 1 }
        let scale = min(4, 384 / max(bounds.width, bounds.height))
        let target = coverage(size: bounds.size, scale: scale) { context in
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                image = PKDrawing(strokes: [single]).image(from: bounds, scale: scale)
            }
            guard let cg = image.cgImage else { return }
            // CGContext is y-up; the image is drawn flipped back.
            context.saveGState()
            context.translateBy(x: 0, y: bounds.height * scale)
            context.scaleBy(x: 1, y: -1)
            context.draw(cg, in: CGRect(x: 0, y: 0, width: bounds.width * scale, height: bounds.height * scale))
            context.restoreGState()
        }
        func vector(_ factor: CGFloat) -> CGFloat {
            coverage(size: bounds.size, scale: scale) { context in
                context.translateBy(x: 0, y: bounds.height * scale)
                context.scaleBy(x: 1, y: -1)
                draw(single, in: bounds, scale: scale, context: context, dark: false, widthFactor: factor)
            }
        }
        // PencilKit draws nothing for this stroke (too thin for its ink): neither does the PDF.
        guard target > 0 else {
            calibration.factors[key] = 0
            return 0
        }
        var factor: CGFloat = 1
        for _ in 0..<2 {
            let drawn = vector(factor)
            guard drawn > 0 else { break }
            factor = min(max(factor * target / drawn, 0.2), 4)
        }
        calibration.factors[key] = factor
        return factor
    }

    /// The ink (sum of alpha, in pixels) that `draw` puts into a `size` area at `scale`.
    nonisolated private static func coverage(size: CGSize, scale: CGFloat, _ draw: (CGContext) -> Void) -> CGFloat {
        let width = max(Int((size.width * scale).rounded(.up)), 1), height = max(Int((size.height * scale).rounded(.up)), 1)
        // Gray and alpha, two bytes a pixel; only the alpha is read.
        var pixels = [UInt8](repeating: 0, count: width * height * 2)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 2, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            draw(context)
        }
        var sum = 0
        for i in stride(from: 1, to: pixels.count, by: 2) { sum += Int(pixels[i]) }
        return CGFloat(sum) / 255
    }

    /// The ink as solid black paths at least `minWidth` points wide, for
    /// reading handwriting: Vision needs dark shapes on white, not
    /// PencilKit's look, and drawing PencilKit's own image of the ink off
    /// the main thread sometimes found its surface without memory and
    /// crashed (`-debugFuzz`: SIGSEGV in `vConvert_PermuteChannels_ARGB8888`
    /// under `HandwritingRecognizer.recognize`). Draws into `context` with
    /// `region`'s corner at its origin, y down.
    nonisolated static func drawForReading(_ drawing: PKDrawing, in region: CGRect, scale: CGFloat, context: CGContext,
                                           minWidth: CGFloat) {
        for stroke in drawing.strokes where stroke.renderBounds.intersects(region) {
            draw(stroke, in: region, scale: scale, context: context, dark: false, solidBlack: minWidth)
        }
    }

    nonisolated private static func draw(_ stroke: PKStroke, in region: CGRect, scale: CGFloat,
                                         context: CGContext, dark: Bool, widthFactor: CGFloat = 1,
                                         solidBlack minWidth: CGFloat? = nil) {
        let points = Array(stroke.path.interpolatedPoints(by: .distance(1)))
        guard let first = points.first else { return }
        var color = minWidth == nil ? stroke.ink.color : .black
        if dark { color = PKInkingTool.convertColor(color, from: .light, to: .dark) }
        var alpha: CGFloat = 1
        color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
        let thinnest = minWidth ?? 0.1

        context.saveGState()
        // Canvas → page: move to the region's corner and scale; then the stroke's own transform.
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -region.minX, y: -region.minY)
        context.concatenate(stroke.transform)
        // Pixel-erased parts are cut out by the stroke's mask.
        if let mask = stroke.mask {
            context.addPath(mask.cgPath)
            context.clip()
        }
        // One transparency layer per stroke so a translucent stroke doesn't
        // darken where its own segments overlap.
        context.setAlpha(minWidth == nil ? alpha * CGFloat(first.opacity) : 1)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setStrokeColor(color.withAlphaComponent(1).cgColor)
        context.setFillColor(color.withAlphaComponent(1).cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if points.count == 1 {
            let r = max(max(first.size.width, first.size.height) * widthFactor, thinnest) / 2
            context.fillEllipse(in: CGRect(x: first.location.x - r, y: first.location.y - r, width: 2 * r, height: 2 * r))
        } else {
            for (a, b) in zip(points, points.dropFirst()) {
                context.setLineWidth(max((a.size.width + b.size.width) / 2 * widthFactor, thinnest))
                context.move(to: a.location)
                context.addLine(to: b.location)
                context.strokePath()
            }
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
