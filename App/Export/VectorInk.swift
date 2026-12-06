import PencilKit
import UIKit

/// Draws PencilKit ink as vector paths, for PDFs that stay sharp at any
/// zoom. Each stroke becomes round-capped segments whose width follows the
/// stroke's points. Inks whose look comes from a texture (pencil, crayon,
/// watercolor) can't be drawn this way and are drawn as an image, in their
/// place in the stroke order so overlaps stay right. Highlighter strokes are
/// drawn as an image too: their chisel tip makes the width follow the pen's
/// angle, and they're multiplied onto what's under them like on screen.
enum VectorInk {
    /// Inks drawn as paths; the rest are rasterized.
    nonisolated static func isVector(_ ink: PKInk.InkType) -> Bool {
        switch ink {
        case .pen, .monoline, .fountainPen: true
        default: false
        }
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
        func flushRaster() {
            guard !raster.isEmpty else { return }
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
                image = PKDrawing(strokes: raster).image(from: region, scale: scale * 3)
            }
            UIGraphicsPushContext(context)
            // A highlighter tints what's under it instead of covering it:
            // multiplied on light paper, screened on dark paper.
            let blend: CGBlendMode = rasterIsMarker ? (dark ? .screen : .multiply) : .normal
            image.draw(in: CGRect(x: 0, y: 0, width: region.width * scale, height: region.height * scale),
                       blendMode: blend, alpha: 1)
            UIGraphicsPopContext()
            raster = []
        }
        for stroke in drawing.strokes where stroke.renderBounds.intersects(region) {
            if isVector(stroke.ink.inkType) {
                flushRaster()
                draw(stroke, in: region, scale: scale, context: context, dark: dark)
            } else {
                let isMarker = stroke.ink.inkType == .marker
                if isMarker != rasterIsMarker { flushRaster() }
                rasterIsMarker = isMarker
                raster.append(stroke)
            }
        }
        flushRaster()
    }

    nonisolated private static func draw(_ stroke: PKStroke, in region: CGRect, scale: CGFloat,
                                         context: CGContext, dark: Bool) {
        let points = Array(stroke.path.interpolatedPoints(by: .distance(1)))
        guard let first = points.first else { return }
        var color = stroke.ink.color
        if dark { color = PKInkingTool.convertColor(color, from: .light, to: .dark) }
        var alpha: CGFloat = 1
        color.getRed(nil, green: nil, blue: nil, alpha: &alpha)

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
        context.setAlpha(alpha * CGFloat(first.opacity))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setStrokeColor(color.withAlphaComponent(1).cgColor)
        context.setFillColor(color.withAlphaComponent(1).cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if points.count == 1 {
            let r = max(first.size.width, first.size.height) / 2
            context.fillEllipse(in: CGRect(x: first.location.x - r, y: first.location.y - r, width: 2 * r, height: 2 * r))
        } else {
            for (a, b) in zip(points, points.dropFirst()) {
                context.setLineWidth(max((a.size.width + b.size.width) / 2, 0.1))
                context.move(to: a.location)
                context.addLine(to: b.location)
                context.strokePath()
            }
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
