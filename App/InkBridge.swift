import OpenInkCore
import PencilKit
import UIKit

// Converts between PencilKit and the platform-independent ink model.
// Unmasked strokes round-trip exactly (control points are copied as-is).

extension InkContent {
    init(_ drawing: PKDrawing) {
        self.init(strokes: drawing.strokes.flatMap(InkStroke.strokes(from:)))
    }
}

extension PKDrawing {
    init(_ content: InkContent) {
        self.init(strokes: content.strokes.map(PKStroke.init))
    }
}

extension InkStroke {
    /// One PencilKit stroke becomes one or more ink strokes: a stroke partly
    /// cut by the pixel eraser is split into its visible pieces.
    static func strokes(from stroke: PKStroke) -> [InkStroke] {
        let transform = stroke.transform
        let sizeScale = sqrt(abs(transform.a * transform.d - transform.b * transform.c))
        // A turned stroke (lasso rotate) turns its nib too: a marker or
        // fountain pen keeps its slant instead of snapping back to the
        // unturned one when the points are stored transformed.
        let turn = atan2(transform.b, transform.a)
        let convert = { (p: PKStrokePoint) in
            let location = p.location.applying(transform)
            return InkPoint(
                location: Point(x: location.x, y: location.y),
                timeOffset: p.timeOffset,
                size: Size(width: p.size.width * sizeScale, height: p.size.height * sizeScale),
                opacity: p.opacity,
                pressure: p.force,
                azimuth: turn == 0 ? p.azimuth : (p.azimuth + turn).truncatingRemainder(dividingBy: 2 * .pi),
                altitude: p.altitude,
                // The tilted pencil's shading width and the ink texture: without
                // these a pencil stroke reloads as a thin line.
                secondaryScale: p.secondaryScale,
                threshold: p.threshold,
                lateralJitter: p.lateralJitterIfAvailable
            )
        }

        let pieces: [[InkPoint]]
        if stroke.mask == nil {
            pieces = [stroke.path.map(convert)]
        } else {
            pieces = stroke.maskedPathRanges.map { range in
                stroke.path.interpolatedPoints(in: range, by: .parametricStep(1)).map(convert)
            }
        }

        return pieces.filter { !$0.isEmpty }.map { points in
            InkStroke(
                tool: InkTool(stroke.ink.inkType),
                color: stroke.ink.color.hexRGBA,
                width: points.first?.size.width ?? 1,
                points: points,
                createdAt: stroke.path.creationDate,
                randomSeed: stroke.randomSeed
            )
        }
    }
}

extension PKStroke {
    init(_ stroke: InkStroke) {
        let points = stroke.points.map { p in
            PKStrokePoint.make(location: CGPoint(x: p.location.x, y: p.location.y), timeOffset: p.timeOffset,
                               size: CGSize(width: p.size.width, height: p.size.height), opacity: p.opacity,
                               force: p.pressure, azimuth: p.azimuth, altitude: p.altitude,
                               secondaryScale: p.secondaryScale, threshold: p.threshold, lateralJitter: p.lateralJitter)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: stroke.createdAt ?? Date())
        let ink = PKInk(PKInk.InkType(stroke.tool), color: UIColor(hexRGBA: stroke.color) ?? .black)
        if let seed = stroke.randomSeed {
            self.init(ink: ink, path: path, transform: .identity, mask: nil, randomSeed: seed)
        } else {
            self.init(ink: ink, path: path)
        }
    }
}

extension PKStrokePoint {
    /// Lateral jitter exists from iOS 27 on.
    var lateralJitterIfAvailable: Double? {
        // Built with the iOS 27 SDK (Swift 6.4) only; older Xcodes, such as CI's, don't know it.
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { return lateralJitter }
        #endif
        return nil
    }

    /// A point with as many of the texture values as this system takes; the
    /// ones missing fall back to PencilKit's defaults.
    static func make(location: CGPoint, timeOffset: TimeInterval, size: CGSize, opacity: CGFloat, force: CGFloat,
                     azimuth: CGFloat, altitude: CGFloat, secondaryScale: Double?, threshold: Double?, lateralJitter: Double?) -> PKStrokePoint {
        guard let secondaryScale else {
            return PKStrokePoint(location: location, timeOffset: timeOffset, size: size, opacity: opacity,
                                 force: force, azimuth: azimuth, altitude: altitude)
        }
        guard let threshold else {
            return PKStrokePoint(location: location, timeOffset: timeOffset, size: size, opacity: opacity,
                                 force: force, azimuth: azimuth, altitude: altitude, secondaryScale: secondaryScale)
        }
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), let lateralJitter {
            return PKStrokePoint(location: location, timeOffset: timeOffset, size: size, opacity: opacity, force: force,
                                 azimuth: azimuth, altitude: altitude, secondaryScale: secondaryScale,
                                 threshold: threshold, lateralJitter: lateralJitter)
        }
        #endif
        return PKStrokePoint(location: location, timeOffset: timeOffset, size: size, opacity: opacity, force: force,
                             azimuth: azimuth, altitude: altitude, secondaryScale: secondaryScale, threshold: threshold)
    }
}

extension InkTool {
    init(_ type: PKInk.InkType) {
        switch type {
        case .monoline: self = .monoline
        case .fountainPen: self = .fountainPen
        case .pencil: self = .pencil
        case .marker: self = .marker
        case .watercolor: self = .watercolor
        case .crayon: self = .crayon
        default: self = .pen
        }
    }
}

extension PKInk.InkType {
    init(_ tool: InkTool) {
        switch tool {
        case .pen: self = .pen
        case .monoline: self = .monoline
        case .fountainPen: self = .fountainPen
        case .pencil: self = .pencil
        case .marker: self = .marker
        case .watercolor: self = .watercolor
        case .crayon: self = .crayon
        }
    }
}

extension UIColor {
    var hexRGBA: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        let byte = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X%02X", byte(r), byte(g), byte(b), byte(a))
    }

    convenience init?(hexRGBA hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: CGFloat((value >> 24) & 0xFF) / 255,
            green: CGFloat((value >> 16) & 0xFF) / 255,
            blue: CGFloat((value >> 8) & 0xFF) / 255,
            alpha: CGFloat(value & 0xFF) / 255
        )
    }
}

extension Note {
    /// All of the note's ink on one editing canvas: an infinite note's ink as
    /// stored, a page note's pages laid out in a column.
    var canvasDrawing: PKDrawing {
        if kind == .page {
            return PKDrawing(InkContent(strokes: pageLayout.join(pageInk)))
        }
        return PKDrawing(InkContent(strokes: canvasInk()))
    }

    var paperPages: PaperPages? {
        kind == .page ? PaperPages(layout: pageLayout, count: max(pages.count, 1), pdfPages: pdfFile == nil ? nil : pdfPages) : nil
    }
}
