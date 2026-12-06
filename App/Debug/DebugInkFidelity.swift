#if DEBUG
import OpenInkCore
import PencilKit
import UIKit

/// `-debugInkFidelity`: for every new stroke, logs its real point values
/// and how much ink it covers live, after a trip through OpenInk's ink
/// format, and through PencilKit's own data format. Read-only.
enum DebugInkFidelity {
    static func report(_ stroke: PKStroke) {
        let points = Array(stroke.path)
        func range(_ values: [CGFloat]) -> String {
            String(format: "%.2f…%.2f", values.min() ?? 0, values.max() ?? 0)
        }
        let bounds = stroke.renderBounds.insetBy(dx: -10, dy: -10)
        func coverage(_ stroke: PKStroke) -> Int {
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                image = PKDrawing(strokes: [stroke]).image(from: bounds, scale: 1)
            }
            guard let cg = image.cgImage else { return 0 }
            let width = cg.width, height = cg.height
            var pixels = [UInt8](repeating: 255, count: width * height * 4)
            pixels.withUnsafeMutableBytes { buffer in
                guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                context.setFillColor(UIColor.white.cgColor)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            var count = 0
            for i in stride(from: 0, to: pixels.count, by: 4) where Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) < 700 { count += 1 }
            return count
        }
        let rebuilt = InkStroke.strokes(from: stroke).map(PKStroke.init)
        let viaPencilKit = (try? PKDrawing(data: PKDrawing(strokes: [stroke]).dataRepresentation()))?.strokes ?? []
        // What the build before 4991b30 rebuilt: no texture values or seed.
        let old = InkStroke.strokes(from: stroke).map { stroke -> PKStroke in
            var plain = stroke
            plain.points = plain.points.map { var p = $0; p.secondaryScale = nil; p.threshold = nil; p.lateralJitter = nil; return p }
            plain.randomSeed = nil
            return PKStroke(plain)
        }
        let previous = old.map(coverage).reduce(0, +)
        let live = coverage(stroke)
        let ours = rebuilt.map(coverage).reduce(0, +)
        let theirs = viaPencilKit.map(coverage).reduce(0, +)
        print("[OpenInk] fidelity \(stroke.ink.inkType.rawValue) n=\(points.count) size \(range(points.map(\.size.width))) force \(range(points.map(\.force))) opacity \(range(points.map(\.opacity))) alt \(range(points.map(\.altitude))) scale \(range(points.map(\.secondaryScale))) threshold \(range(points.map(\.threshold))) | ink pixels live \(live), OpenInk format \(ours) (\(ours * 100 / max(live, 1))%), PencilKit data \(theirs) (\(theirs * 100 / max(live, 1))%), old build \(previous) (\(previous * 100 / max(live, 1))%)")
    }
}
#endif
