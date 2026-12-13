#if DEBUG
import OpenInkCore
import PencilKit
import UIKit

/// `-debugUI imageEdit` and the self test's picture-editing checks
/// (decision 0028): a picture, red on the left and blue on the right, gets
/// the right half cropped, 50 % opacity, a red 8 pt border, rounded corners
/// and a 90° turn; the stored values, the format, a save and reload, the
/// PDF, PNG and thumbnail drawing and undo are checked. Use with
/// `-sampleLibrary` (a throwaway library).
@MainActor
enum DebugImageEdit {
    /// 600 × 400: red left half, blue right half.
    static func sample() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400), format: format).image { context in
            UIColor(red: 1, green: 0, blue: 0, alpha: 1).setFill(); context.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
            UIColor(red: 0, green: 0, blue: 1, alpha: 1).setFill(); context.fill(CGRect(x: 300, y: 0, width: 300, height: 400))
        }
    }

    static let edits = ImageEdits(crop: Rect(x: 0.5, y: 0, width: 0.5, height: 1), opacity: 0.5,
                                  border: ImageBorder(color: "#D7263DFF", width: 8), cornerRadius: 0.2)

    /// Crops, styles and turns the document's picture `id`, with a pause
    /// between so each is its own undo step. Returns a description of what's wrong.
    static func apply(to document: NoteDocument, id: BlockID, pause: Bool) async -> [String] {
        var problems: [String] = []
        guard let before = document.images.first(where: { $0.id == id }) else { return ["no picture"] }
        document.setImageEdits(id, edits)
        if pause { try? await Task.sleep(for: .milliseconds(150)) }
        document.rotateImage(id, to: 90)
        document.imageRotated(id, from: 0)
        if pause { try? await Task.sleep(for: .milliseconds(150)) }
        guard let after = document.images.first(where: { $0.id == id }) else { return ["picture gone"] }
        var expected = edits
        expected.rotation = 90
        if after.edits != expected { problems.append("edits \(after.edits)") }
        // The right half stays where it was, at the same scale.
        let frame = CGRect(x: before.frame.midX, y: before.frame.minY, width: before.frame.width / 2, height: before.frame.height)
        if !close(after.frame, frame) { problems.append("frame \(after.frame) ≠ \(frame)") }
        return problems
    }

    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01 && abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01
    }

    /// Draws `image` (with its edits) in the PNG export, the PDF export and a
    /// thumbnail and checks pixels that only come out right with every edit:
    /// inside the crop (blue, half faded), on the turned border (red) and in
    /// a rounded-off corner (paper).
    nonisolated static func checkDrawing(_ image: PlacedImage) -> [String] {
        let paper = PaperStyle(color: .white, pattern: .blank, spacing: .medium)
        let c = CGPoint(x: image.frame.midX, y: image.frame.midY)
        let region = CGRect(x: c.x - 200, y: c.y - 200, width: 400, height: 400)
        let snapshot = NoteSnapshot(title: "image edit", drawing: PKDrawing(), paper: paper, pages: nil, pdf: nil,
                                    images: [image], region: region)
        let bounds = PictureRenderer.bounds(of: image)
        var problems: [String] = []
        func check(_ name: String, _ sample: (CGPoint) -> (Int, Int, Int)?) {
            problems += Self.check(name, image: image, sample)
        }
        // PNG export: 2 px per point.
        if let data = snapshot.png(page: nil), let png = UIImage(data: data).flatMap(Pixels.init) {
            check("png") { png.rgb(x: (200 + $0.x) * 2, y: (200 + $0.y) * 2) }
        } else {
            problems.append("no png")
        }
        // PDF export, drawn back at 2 px per point.
        if let url = try? snapshot.writePDF(), let page = CGPDFDocument(url as CFURL)?.page(at: 1) {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let rendered = UIGraphicsImageRenderer(size: region.size, format: format).image { context in
                UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: region.size))
                context.cgContext.translateBy(x: 0, y: region.height)
                context.cgContext.scaleBy(x: 1, y: -1)
                context.cgContext.drawPDFPage(page)
            }
            if let pdf = Pixels(rendered) {
                check("pdf") { pdf.rgb(x: (200 + $0.x) * 2, y: (200 + $0.y) * 2) }
            } else {
                problems.append("pdf unreadable")
            }
        } else {
            problems.append("no pdf")
        }
        // Thumbnail: the picture's turned bounds plus 40 pt, widened to 4:3, centered, 400 pt wide at 2×.
        let thumb = Thumbnail.png(for: PKDrawing(), paper: paper, images: [image])
        if let pixels = UIImage(data: thumb).flatMap(Pixels.init) {
            let width = max(bounds.width + 80, (bounds.height + 80) * Thumbnail.size.width / Thumbnail.size.height)
            let scale = Thumbnail.size.width / width * 2
            check("thumbnail") { pixels.rgb(x: Thumbnail.size.width + $0.x * scale, y: Thumbnail.size.height + $0.y * scale) }
        } else {
            problems.append("no thumbnail")
        }
        return problems
    }

    /// Samples canvas points (as offsets from the picture's middle) that only
    /// come out right with every edit: inside the crop (blue, half faded), on
    /// the turned border (red) and in a rounded-off corner (paper).
    nonisolated static func check(_ name: String, image: PlacedImage, _ sample: (CGPoint) -> (Int, Int, Int)?) -> [String] {
        let half = image.frame.width / 2
        let bounds = PictureRenderer.bounds(of: image)
        let probes: [(CGPoint, String)] = [
            (CGPoint(x: 0, y: -half / 2), "faded blue"),          // left part of the kept half, turned up
            (CGPoint(x: 0, y: -(half - 3)), "border"),             // the turned left edge
            (CGPoint(x: -bounds.width / 2 + 4, y: -bounds.height / 2 + 4), "paper"),   // a rounded-off corner
        ]
        let seen = probes.map { probe in sample(probe.0).map { "\(probe.1) \($0.0),\($0.1),\($0.2)" } ?? "\(probe.1) -" }
        print("[OpenInk] image edit pixels \(name): \(seen.joined(separator: ", "))")
        var problems: [String] = []
        for (offset, kind) in probes {
            guard let (r, g, b) = sample(offset) else { return ["\(name) unreadable"] }
            let ok = switch kind {
            case "faded blue": b > 220 && (90...170).contains(r) && (90...170).contains(g)
            case "border": r > 170 && g < 100 && b < 120
            default: r > 235 && g > 235 && b > 235
            }
            if !ok { problems.append("\(name) \(kind) at \(offset): \(r),\(g),\(b)") }
        }
        return problems
    }

    /// The picture layer on screen, drawn over white, checked like the exports.
    static func checkScreen(_ image: PlacedImage) -> [String] {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              let container = find(CanvasContainerView.self, in: window) else { return ["screen: no canvas"] }
        let layer = container.imageView
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: layer.bounds.size, format: format).image { context in
            UIColor.white.setFill(); context.fill(layer.bounds)
            layer.drawHierarchy(in: layer.bounds, afterScreenUpdates: true)
        }
        guard let pixels = Pixels(rendered) else { return ["screen unreadable"] }
        let canvas = container.canvas
        let zoom = canvas.zoomScale
        let c = CGPoint(x: image.frame.midX, y: image.frame.midY)
        print("[OpenInk] image edit screen: middle \(c) zoom \(zoom) offset \(canvas.contentOffset) layer \(layer.bounds.size) pixels \(pixels.width)×\(pixels.height)")
        func screen(_ offset: CGPoint) -> CGPoint {
            CGPoint(x: (c.x + offset.x) * zoom - canvas.contentOffset.x, y: (c.y + offset.y) * zoom - canvas.contentOffset.y)
        }
        var problems = check("screen", image: image) { offset in
            let point = screen(offset)
            return pixels.rgb(x: point.x, y: point.y)
        }
        // The selection follows the turned shape (turned 90°: wide, not tall),
        // and the rotation dot sits past the turned top edge, now on the right.
        let selection = container.selectionView
        let h = image.frame.height / 2, w = image.frame.width / 2
        let hits = [(CGPoint(x: h - 10, y: 0), true), (CGPoint(x: 0, y: -(w + 25)), false),
                    (CGPoint(x: h + 36 / zoom, y: 0), true)].map { offset, expected in
            (selection.hitTest(container.convert(screen(offset), to: selection), with: nil) === selection) == expected
        }
        print("[OpenInk] image edit hit test: inside turned \(hits[0]), outside turned \(hits[1]), rotation dot \(hits[2])")
        if hits.contains(false) { problems.append("hit test \(hits)") }
        return problems
    }

    private static func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews { if let match = find(type, in: subview) { return match } }
        return nil
    }

    /// `-debugUI imageEdit` on the open note: adds the picture, edits it,
    /// checks, saves and reloads, checks the drawing, then undoes.
    static func run(document: NoteDocument, store: NoteStore, center: () -> CGPoint) async {
        try? await Task.sleep(for: .milliseconds(1200))
        document.addImage(sample(), at: center())
        try? await Task.sleep(for: .milliseconds(150))
        guard let id = document.selectedImage, let original = document.images.first(where: { $0.id == id }) else {
            print("[OpenInk] image edit FAIL: no picture added")
            return
        }
        var problems = await apply(to: document, id: id, pause: true)
        document.saveNow()
        await document.waitForWrites()
        let loaded = try? store.load(document.note.id)
        let block = loaded?.blocks[id]
        var stored: ImageEdits?
        if case .image(_, _, let edits)? = block?.content { stored = edits }
        if stored != document.images.first(where: { $0.id == id })?.edits { problems.append("stored \(String(describing: stored))") }
        let format = loaded?.formatVersion ?? 0
        let meta = (try? store.list())?.first { $0.id == document.note.id }?.formatVersion ?? 0
        if format != 7 || meta != 7 { problems.append("format \(format) meta \(meta)") }
        if let image = document.images.first(where: { $0.id == id }) {
            let placed: PlacedImage = (image.frame, document.imageURL(image.file), image.edits)
            problems += await Task.detached { checkDrawing(placed) }.value
            problems += checkScreen(placed)
        }
        // Undo the turn, then the edits.
        let manager = document.undoManager()
        manager?.undo()
        let unturned = document.images.first { $0.id == id }?.edits.rotation
        manager?.undo()
        let restored = document.images.first { $0.id == id }
        if unturned != 0 { problems.append("undo turn → \(String(describing: unturned))") }
        if restored?.edits != ImageEdits() || restored.map({ close($0.frame, original.frame) }) != true {
            problems.append("undo edits → \(String(describing: restored))")
        }
        manager?.redo()
        manager?.redo()
        let redone = document.images.first { $0.id == id }?.edits.rotation == 90
        if !redone { problems.append("redo") }
        print("[OpenInk] image edit \(problems.isEmpty ? "PASS" : "FAIL"): format \(format) meta \(meta), stored \(stored.map { "\($0)" } ?? "-")"
              + (problems.isEmpty ? "" : " — " + problems.joined(separator: "; ")))
    }
}

/// An image's pixels as 8-bit sRGB, for checking drawn results.
struct Pixels: Sendable {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    nonisolated init?(_ image: UIImage) {
        guard let cg = image.cgImage else { return nil }
        width = cg.width
        height = cg.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                          bytesPerRow: cg.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return true
        }
        guard drawn else { return nil }
        bytes = buffer
    }

    /// The color at (x, y) from the top-left, or nil outside.
    nonisolated func rgb(x: CGFloat, y: CGFloat) -> (Int, Int, Int)? {
        let px = Int(x), py = Int(y)
        guard px >= 0, py >= 0, px < width, py < height else { return nil }
        let o = (py * width + px) * 4
        return (Int(bytes[o]), Int(bytes[o + 1]), Int(bytes[o + 2]))
    }
}
#endif
