#if DEBUG
import OpenInkCore
import PencilKit
import UIKit

/// `-debugUI exportCompare`: fills the visible part of the open note with
/// every tool (each pen type, highlighter, text, picture, table, formula,
/// graph, chart, sticky note, cover tapes), then saves three images of the
/// same canvas area at the same pixel size — the screen, the PDF export and
/// the PNG export — to `tmp/ExportCompare` for diffing on a Mac.
/// Use with `-sampleLibrary` (a throwaway library).
@MainActor
enum DebugExportCompare {
    /// `-debugInkSequence`: the tool to draw each next stroke with, so a UI
    /// test drawing plain lines gets every pen type at a thin, a middle and a
    /// thick width, then the highlighter. Real PencilKit strokes, unlike made-up ones.
    static let inks: [(InkTool?, CGFloat, String)] = [
        (.pen, 1, "#000000FF"), (.pen, 3, "#000000FF"), (.pen, 8, "#000000FF"),
        (.fountainPen, 1.5, "#D7263DFF"), (.fountainPen, 4, "#D7263DFF"), (.fountainPen, 10, "#D7263DFF"),
        (.pencil, 2.4, "#444444FF"), (.pencil, 5, "#444444FF"), (.pencil, 12, "#444444FF"),
        (.monoline, 0.5, "#1E5AD6FF"), (.monoline, 1.5, "#1E5AD6FF"), (.monoline, 4, "#1E5AD6FF"),
        (nil, 12, "#FFD43BFF"), (nil, 30, "#69DB7CFF"),
    ]
    private static var next = 0

    static func nextInk(_ tools: ToolController) {
        guard next < inks.count else { return }
        let (type, width, color) = inks[next]
        next += 1
        if let type {
            tools.select(.pen)
            tools.setPenType(type)
        } else {
            tools.select(.highlighter)
        }
        tools.setWidthIndex(0)
        tools.setWidth(0, to: width)
        tools.setColor(color)
        print("[OpenInk] ink sequence \(next): \(type?.rawValue ?? "highlighter") \(width) → tool width \(tools.currentWidth)")
    }

    /// One stroke: its points, and how much ink PencilKit and the PDF's vector
    /// path put down (pixels at 4×, on white).
    static func report(_ stroke: PKStroke) {
        let points = Array(stroke.path)
        guard !points.isEmpty else { return }
        let bounds = stroke.renderBounds.insetBy(dx: -4, dy: -4)
        let scale: CGFloat = 4
        func coverage(_ draw: (CGContext) -> Void) -> Int {
            let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
            var pixels = [UInt8](repeating: 255, count: w * h * 4)
            pixels.withUnsafeMutableBytes { buffer in
                guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                context.translateBy(x: 0, y: CGFloat(h))
                context.scaleBy(x: 1, y: -1)
                UIGraphicsPushContext(context)
                draw(context)
                UIGraphicsPopContext()
            }
            var count = 0
            for i in stride(from: 0, to: pixels.count, by: 4) where Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2]) < 600 { count += 1 }
            return count
        }
        let screen = coverage { _ in
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                image = PKDrawing(strokes: [stroke]).image(from: bounds, scale: scale)
            }
            image.draw(in: CGRect(x: 0, y: 0, width: bounds.width * scale, height: bounds.height * scale))
        }
        let vector = coverage { context in
            VectorInk.draw(PKDrawing(strokes: [stroke]), in: bounds, scale: scale, context: context, dark: false)
        }
        var length: CGFloat = 0
        for (a, b) in zip(points, points.dropFirst()) { length += hypot(b.location.x - a.location.x, b.location.y - a.location.y) }
        func range(_ values: [CGFloat]) -> String { String(format: "%.2f…%.2f", values.min() ?? 0, values.max() ?? 0) }
        let dx = (points.last?.location.x ?? 0) - points[0].location.x, dy = (points.last?.location.y ?? 0) - points[0].location.y
        log(String(format: "[OpenInk] ink %@ len %.0f dir %.0f°", stroke.ink.inkType.rawValue.replacingOccurrences(of: "com.apple.ink.", with: ""),
                     length, atan2(dy, dx) * 180 / .pi)
              + " size w \(range(points.map(\.size.width))) h \(range(points.map(\.size.height)))"
              + " azimuth \(range(points.map(\.azimuth))) altitude \(range(points.map(\.altitude))) force \(range(points.map(\.force)))"
              + String(format: " | width screen %.2f pdf %.2f", Double(screen) / Double(scale * scale) / max(length, 1),
                       Double(vector) / Double(scale * scale) / max(length, 1)))
    }

    static var lines: [String] = []
    static func log(_ line: String) {
        print(line)
        lines.append(line)
    }

    static func run(document: NoteDocument, tools: ToolController) async {
        try? await Task.sleep(for: .milliseconds(1200))
        guard let canvas = tools.canvas, let container = canvas.superview else { return }
        if ProcessInfo.processInfo.arguments.contains("-debugInkSequence") { nextInk(tools) }
        let zoom = canvas.zoomScale
        let visible = CGRect(x: canvas.contentOffset.x / zoom, y: canvas.contentOffset.y / zoom,
                             width: canvas.bounds.width / zoom, height: canvas.bounds.height / zoom)
        // The area to compare: what's on screen (on a page note, the part of page 1 on screen),
        // leaving room for the bars at the top and bottom.
        var area = visible.insetBy(dx: 20 / zoom, dy: 0)
        area.origin.y += 150 / zoom
        area.size.height -= 220 / zoom
        if let pages = document.pages { area = area.intersection(CGRect(pages.layout.frame(ofPage: 0))) }
        let c = CGPoint(x: area.midX, y: area.midY)
        let u = min(area.width / 1100, area.height / 800)   // layout unit, so everything fits

        // `-debugCaptureAfter N`: a UI test draws real strokes meanwhile, so no made-up ink.
        let arguments = ProcessInfo.processInfo.arguments
        let captureDelay = arguments.firstIndex(of: "-debugCaptureAfter").flatMap { i in
            arguments.indices.contains(i + 1) ? Double(arguments[i + 1]) : nil
        }
        // Ink: one row per pen type, three widths each; highlighter across them.
        var drawing = canvas.drawing
        if captureDelay != nil { drawing = PKDrawing() }
        let types: [(PKInk.InkType, UIColor)] = [(.pen, .black), (.monoline, .systemBlue), (.fountainPen, .systemRed), (.pencil, .darkGray)]
        for (row, (type, color)) in types.enumerated() {
            for (col, width) in [CGFloat(1.5), 4, 9].enumerated() {
                let x0 = area.minX + 30 * u + CGFloat(col) * 170 * u
                let y = area.minY + 40 * u + CGFloat(row) * 55 * u
                let points = (0...40).map { i in CGPoint(x: x0 + CGFloat(i) * 3.5 * u, y: y + sin(CGFloat(i) / 4) * 12 * u) }
                drawing.strokes.append(DebugShowcase.stroke(points, color: color, width: width, type: type, wobble: 0))
            }
        }
        drawing.strokes.append(DebugShowcase.stroke(DebugShowcase.line(CGPoint(x: area.minX + 20 * u, y: area.minY + 95 * u),
                                                                       CGPoint(x: area.minX + 520 * u, y: area.minY + 95 * u)),
                                                    color: UIColor(red: 1, green: 0.85, blue: 0.2, alpha: 1), width: 24, type: .marker, wobble: 0))
        drawing.strokes.append(DebugShowcase.stroke(DebugShowcase.line(CGPoint(x: area.minX + 300 * u, y: area.minY + 30 * u),
                                                                       CGPoint(x: area.minX + 300 * u, y: area.minY + 250 * u)),
                                                    color: UIColor(red: 0.3, green: 0.9, blue: 0.5, alpha: 1), width: 16, type: .marker, wobble: 0))
        // A hand-drawn loop and an arrow-ish line with a dark ink on light paper (or light on dark).
        drawing.strokes.append(DebugShowcase.stroke(DebugShowcase.loop(CGPoint(x: area.minX + 640 * u, y: area.minY + 120 * u), 80 * u, 55 * u),
                                                    color: .systemPurple, width: 3, type: .pen))
        if captureDelay == nil { canvas.drawing = drawing }

        // Text box.
        document.addText(at: CGPoint(x: area.minX + 180 * u, y: area.minY + 320 * u))
        if let id = document.editingText {
            document.changeText(id, to: "Text 한글 텍스트 123\n두 번째 줄 — with a long line that wraps maybe")
            document.endText(id)
        }
        // Picture: a gradient with a white circle, so position and scale show.
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 180)).image { context in
            let colors = [UIColor.systemTeal.cgColor, UIColor.systemIndigo.cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 300, y: 180), options: [])
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 110, y: 50, width: 80, height: 80))
        }
        document.addImage(picture, at: CGPoint(x: area.minX + 900 * u, y: area.minY + 130 * u))
        // Table, formula, graph, chart, sticky note.
        _ = document.addTable(at: CGPoint(x: area.minX + 560 * u, y: area.minY + 340 * u))
        document.addMath(at: CGPoint(x: area.minX + 150 * u, y: area.minY + 470 * u), latex: "x = \\frac{-b \\pm \\sqrt{b^2-4ac}}{2a}")
        var graph = GraphContent(functions: [.init(expression: "sin(x)", color: GraphContent.colors[0])])
        graph.width = 260; graph.height = 180
        document.addItem(.graph(graph), at: CGPoint(x: area.minX + 420 * u, y: area.minY + 560 * u), undoName: "graph")
        var chart = ChartContent.starter
        chart.width = 280; chart.height = 200
        document.addItem(.chart(chart), at: CGPoint(x: area.minX + 760 * u, y: area.minY + 560 * u), undoName: "chart")
        document.addItem(.sticky(StickyContent(text: "스티커\nsticky", color: StickyContent.colors[0])),
                         at: CGPoint(x: area.minX + 1000 * u, y: area.minY + 400 * u), undoName: "sticky")
        // Tapes: one covering the first pen row, one revealed over the second.
        document.addTape(through: [CGPoint(x: area.minX + 20 * u, y: area.minY + 40 * u), CGPoint(x: area.minX + 200 * u, y: area.minY + 40 * u)],
                         width: 26, color: TapeContent.colors[0])
        document.addTape(through: [CGPoint(x: area.minX + 360 * u, y: area.minY + 95 * u), CGPoint(x: area.minX + 520 * u, y: area.minY + 95 * u)],
                         width: 26, color: TapeContent.colors[1])
        if let id = document.tapes.last?.id { document.toggleTape(id) }
        _ = c

        // Let the layers draw, then capture.
        try? await Task.sleep(for: .seconds(captureDelay ?? 2.5))
        let screenScale = container.window?.screen.scale ?? 2
        let onScreen = CGRect(x: area.minX * zoom - canvas.contentOffset.x, y: area.minY * zoom - canvas.contentOffset.y,
                              width: area.width * zoom, height: area.height * zoom)
        let pixelSize = CGSize(width: (onScreen.width * screenScale).rounded(), height: (onScreen.height * screenScale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let screen = UIGraphicsImageRenderer(size: pixelSize, format: format).image { context in
            context.cgContext.scaleBy(x: screenScale, y: screenScale)
            context.cgContext.translateBy(x: -onScreen.minX, y: -onScreen.minY)
            container.drawHierarchy(in: container.bounds, afterScreenUpdates: true)
        }

        var snapshot = document.snapshot
        let pageFrame = document.pages.map { CGRect($0.layout.frame(ofPage: 0)) }
        if pageFrame == nil { snapshot.region = area }
        let pdfImage: UIImage? = await {
            let exported = snapshot
            guard let url = try? await Task.detached(operation: { try exported.writePDF() }).value,
                  let page = CGPDFDocument(url as CFURL)?.page(at: 1) else { return nil }
            let pageRect = pageFrame ?? area
            let s = pixelSize.width / area.width
            return UIGraphicsImageRenderer(size: pixelSize, format: format).image { context in
                let cg = context.cgContext
                UIColor.magenta.setFill()   // anything the PDF doesn't cover shows up
                cg.fill(CGRect(origin: .zero, size: pixelSize))
                cg.scaleBy(x: s, y: s)
                cg.translateBy(x: pageRect.minX - area.minX, y: pageRect.minY - area.minY)
                // PDF space is y-up.
                cg.translateBy(x: 0, y: pageRect.height)
                cg.scaleBy(x: 1, y: -1)
                let box = page.getBoxRect(.mediaBox)
                cg.scaleBy(x: pageRect.width / box.width, y: pageRect.height / box.height)
                cg.drawPDFPage(page)
            }
        }()
        let pngImage: UIImage? = await {
            let exported = snapshot
            let page = pageFrame == nil ? nil : 0
            guard let data = await Task.detached(operation: { exported.png(page: page) }).value,
                  let image = UIImage(data: data) else { return nil }
            let pageRect = pageFrame ?? area
            let s = pixelSize.width / area.width
            return UIGraphicsImageRenderer(size: pixelSize, format: format).image { _ in
                UIColor.magenta.setFill()
                UIRectFill(CGRect(origin: .zero, size: pixelSize))
                image.draw(in: CGRect(x: (pageRect.minX - area.minX) * s, y: (pageRect.minY - area.minY) * s,
                                      width: pageRect.width * s, height: pageRect.height * s))
            }
        }()

        let folder = URL.temporaryDirectory.appending(path: "ExportCompare", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = document.pages == nil ? "infinite" : "page"
        let tag = "\(name)-\(document.paper.isDark ? "dark" : "light")"
        try? screen.pngData()?.write(to: folder.appending(path: "\(tag)-screen.png"))
        try? pdfImage?.pngData()?.write(to: folder.appending(path: "\(tag)-pdf.png"))
        try? pngImage?.pngData()?.write(to: folder.appending(path: "\(tag)-png.png"))
        for stroke in canvas.drawing.strokes where stroke.renderBounds.intersects(area) { report(stroke) }
        try? lines.joined(separator: "\n").write(to: folder.appending(path: "\(tag)-report.txt"), atomically: true, encoding: .utf8)
        print("[OpenInk] exportCompare \(tag): area \(area.integral), zoom \(zoom), pixels \(pixelSize), pdf \(pdfImage != nil), png \(pngImage != nil)")
    }
}
#endif
