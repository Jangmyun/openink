import OpenInkCore
import UIKit

/// The drawn blocks of decision 0022 — function graphs (and, as they're
/// added, charts, diagrams and sticky notes) — handled alike on the canvas:
/// typeset once into a vector picture, placed by their top-left corner, sized
/// by their content.
enum ItemContent: Hashable, Sendable {
    case graph(GraphContent)
    case chart(ChartContent)
    case diagram(DiagramContent)
    case sticky(StickyContent)
    /// A stamp (decision 0024).
    case stamp(StampContent)

    init?(_ content: BlockContent) {
        switch content {
        case .graph(let graph): self = .graph(graph)
        case .chart(let chart): self = .chart(chart)
        case .diagram(let diagram): self = .diagram(diagram)
        case .sticky(let sticky): self = .sticky(sticky)
        case .stamp(let stamp): self = .stamp(stamp)
        default: return nil
        }
    }

    var block: BlockContent {
        switch self {
        case .graph(let graph): .graph(graph)
        case .chart(let chart): .chart(chart)
        case .diagram(let diagram): .diagram(diagram)
        case .sticky(let sticky): .sticky(sticky)
        case .stamp(let stamp): .stamp(stamp)
        }
    }

    var size: CGSize {
        switch self {
        case .graph(let graph): CGSize(width: graph.width, height: graph.height)
        case .chart(let chart): CGSize(width: chart.width, height: chart.height)
        case .diagram(let diagram): CGSize(width: diagram.size.width, height: diagram.size.height)
        case .sticky(let sticky): CGSize(width: sticky.width, height: sticky.height)
        case .stamp(let stamp): CGSize(width: stamp.size, height: stamp.size)
        }
    }

    /// The same content drawn `scale` times as large (the lasso's resize).
    func scaled(by scale: CGFloat) -> ItemContent {
        switch self {
        case .graph(var graph):
            graph.width = min(max(graph.width * scale, 120), 2400)
            graph.height = min(max(graph.height * scale, 80), 2400)
            return .graph(graph)
        case .chart(var chart):
            chart.width = min(max(chart.width * scale, 160), 2400)
            chart.height = min(max(chart.height * scale, 120), 2400)
            return .chart(chart)
        case .diagram(var diagram):
            let s = Double(min(max(scale, 0.3), 3))
            for i in diagram.nodes.indices {
                diagram.nodes[i].x *= s
                diagram.nodes[i].y *= s
                diagram.nodes[i].width = max(diagram.nodes[i].width * s, 40)
                diagram.nodes[i].height = max(diagram.nodes[i].height * s, 24)
            }
            diagram.normalize()
            return .diagram(diagram)
        case .sticky(var sticky):
            sticky.width = min(max(sticky.width * scale, 80), 1200)
            sticky.height = min(max(sticky.height * scale, 80), 1200)
            sticky.fontSize = min(max(sticky.fontSize * scale, 10), 120)
            return .sticky(sticky)
        case .stamp(let stamp):
            return .stamp(stamp.scaled(by: scale))
        }
    }

    var searchText: String {
        switch self {
        case .graph(let graph): graph.searchText
        case .chart(let chart): chart.searchText
        case .diagram(let diagram): diagram.searchText
        case .sticky(let sticky): sticky.text
        case .stamp: ""
        }
    }

    var isStamp: Bool {
        if case .stamp = self { true } else { false }
    }
}

struct CanvasItem: Identifiable, Equatable, Sendable {
    let id: BlockID
    var origin: CGPoint
    var content: ItemContent

    var frame: CGRect { CGRect(origin: origin, size: content.size) }
}

/// Draws items into vector pictures, cached like formulas.
enum ItemRenderer {
    private struct Key: Hashable {
        let content: ItemContent
        let dark: Bool
    }

    @MainActor private static var cache: [Key: VectorPicture] = [:]

    @MainActor static func render(_ content: ItemContent, dark: Bool) -> VectorPicture {
        let key = Key(content: content, dark: dark)
        if let cached = cache[key] { return cached }
        if cache.count > 200 { cache.removeAll() }
        let size = content.size
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            context.beginPage()
            switch content {
            case .graph(let graph): GraphDrawing.draw(graph, size: size, dark: dark, in: context.cgContext)
            case .chart(let chart): ChartBlockView.draw(chart, dark: dark, in: context.cgContext)
            case .diagram(let diagram): DiagramDrawing.draw(diagram, dark: dark, in: context.cgContext)
            case .sticky(let sticky): StickyDrawing.draw(sticky, dark: dark, in: context.cgContext)
            case .stamp(let stamp): StampDrawing.draw(stamp, in: context.cgContext)
            }
        }
        let picture = VectorPicture(pdf: pdf, size: size, error: nil)
        cache[key] = picture
        return picture
    }
}

/// Axes, grid, tick labels and curves of a function graph, in a UIKit-style context.
enum GraphDrawing {
    nonisolated static func draw(_ graph: GraphContent, size: CGSize, dark: Bool, in context: CGContext) {
        let ink = dark ? UIColor.white : UIColor.black
        let width = size.width, height = size.height
        guard graph.xMax > graph.xMin, graph.yMax > graph.yMin else { return }
        func px(_ x: Double) -> CGFloat { CGFloat((x - graph.xMin) / (graph.xMax - graph.xMin)) * width }
        func py(_ y: Double) -> CGFloat { CGFloat((graph.yMax - y) / (graph.yMax - graph.yMin)) * height }

        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: size))
        // A faint card so the graph reads as one object on the paper.
        context.setFillColor(ink.withAlphaComponent(0.03).cgColor)
        context.fill(CGRect(origin: .zero, size: size))

        let xStep = niceStep(graph.xMax - graph.xMin, count: Double(width) / 60)
        let yStep = niceStep(graph.yMax - graph.yMin, count: Double(height) / 50)
        if graph.showsGrid {
            context.setStrokeColor(ink.withAlphaComponent(0.1).cgColor)
            context.setLineWidth(0.5)
            for x in stride(from: (graph.xMin / xStep).rounded(.up) * xStep, through: graph.xMax, by: xStep) {
                context.move(to: CGPoint(x: px(x), y: 0)); context.addLine(to: CGPoint(x: px(x), y: height))
            }
            for y in stride(from: (graph.yMin / yStep).rounded(.up) * yStep, through: graph.yMax, by: yStep) {
                context.move(to: CGPoint(x: 0, y: py(y))); context.addLine(to: CGPoint(x: width, y: py(y)))
            }
            context.strokePath()
        }

        // Axes where 0 is in view, else along the edge nearest to it.
        let axisX = min(max(px(0), 0), width)
        let axisY = min(max(py(0), 0), height)
        context.setStrokeColor(ink.withAlphaComponent(0.6).cgColor)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: 0, y: axisY)); context.addLine(to: CGPoint(x: width, y: axisY))
        context.move(to: CGPoint(x: axisX, y: 0)); context.addLine(to: CGPoint(x: axisX, y: height))
        context.strokePath()

        // Tick labels.
        let font = UIFont.systemFont(ofSize: 10)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink.withAlphaComponent(0.55)]
        UIGraphicsPushContext(context)
        for x in stride(from: (graph.xMin / xStep).rounded(.up) * xStep, through: graph.xMax, by: xStep) where abs(x) > xStep / 2 {
            let text = label(x) as NSString
            let size = text.size(withAttributes: attributes)
            let y = axisY + 3 + size.height > height ? axisY - 3 - size.height : axisY + 3
            text.draw(at: CGPoint(x: px(x) - size.width / 2, y: y), withAttributes: attributes)
        }
        for y in stride(from: (graph.yMin / yStep).rounded(.up) * yStep, through: graph.yMax, by: yStep) where abs(y) > yStep / 2 {
            let text = label(y) as NSString
            let size = text.size(withAttributes: attributes)
            let x = axisX - 4 - size.width < 0 ? axisX + 4 : axisX - 4 - size.width
            text.draw(at: CGPoint(x: x, y: py(y) - size.height / 2), withAttributes: attributes)
        }
        UIGraphicsPopContext()

        // Curves.
        context.setLineWidth(2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for function in graph.functions {
            let color = UIColor(hexRGBA: function.color) ?? ink
            context.setStrokeColor(color.cgColor)
            for piece in graph.curves(of: function, samples: max(Int(width), 200)) {
                context.move(to: CGPoint(x: px(piece[0].x), y: py(piece[0].y)))
                for point in piece.dropFirst() { context.addLine(to: CGPoint(x: px(point.x), y: py(point.y))) }
                context.strokePath()
            }
        }

        // Legend: each function in its color, top-left.
        UIGraphicsPushContext(context)
        var y: CGFloat = 6
        for function in graph.functions where !function.expression.trimmingCharacters(in: .whitespaces).isEmpty {
            let color = UIColor(hexRGBA: function.color) ?? ink
            let valid = (try? MathExpression(function.expression)) != nil
            let text = "y = \(function.expression)\(valid ? "" : "  ⚠︎")" as NSString
            let legend: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: color]
            let size = text.size(withAttributes: legend)
            context.setFillColor((dark ? UIColor.black : UIColor.white).withAlphaComponent(0.75).cgColor)
            context.fill(CGRect(x: 6, y: y - 1, width: size.width + 8, height: size.height + 2))
            text.draw(at: CGPoint(x: 10, y: y), withAttributes: legend)
            y += size.height + 4
        }
        UIGraphicsPopContext()
        context.restoreGState()
    }

    /// 1, 2 or 5 times a power of ten, giving about `count` steps over `span`.
    nonisolated static func niceStep(_ span: Double, count: Double) -> Double {
        let raw = span / max(count, 1)
        let power = pow(10, floor(log10(raw)))
        let fraction = raw / power
        let nice: Double = fraction < 1.5 ? 1 : fraction < 3.5 ? 2 : fraction < 7.5 ? 5 : 10
        return nice * power
    }

    nonisolated static func label(_ value: Double) -> String {
        let rounded = (value * 1000).rounded() / 1000
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}

/// Items above the ink, drawn as vectors at the current zoom.
final class ItemLayerView: UIView {
    private var items: [CanvasItem] = []
    private var dark = false
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private var moving: (ids: Set<BlockID>, transform: CGAffineTransform)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ items: [CanvasItem], dark: Bool) {
        guard items != self.items || dark != self.dark else { return }
        self.items = items
        self.dark = dark
        moving = nil
        setNeedsDisplay()
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        if !items.isEmpty { setNeedsDisplay() }
    }

    func preview(_ ids: Set<BlockID>, transform: CGAffineTransform?) {
        guard !ids.isEmpty else { return }
        moving = transform.map { (ids, $0) }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let region = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                            width: bounds.width / zoomScale, height: bounds.height / zoomScale)
        for item in items {
            var frame = item.frame
            if let moving, moving.ids.contains(item.id) { frame = frame.applying(moving.transform) }
            guard frame.intersects(region) else { continue }
            let screen = CGRect(x: frame.minX * zoomScale - contentOffset.x, y: frame.minY * zoomScale - contentOffset.y,
                                width: frame.width * zoomScale, height: frame.height * zoomScale)
            MathRenderer.draw(ItemRenderer.render(item.content, dark: dark), in: screen, context: context)
        }
    }
}
