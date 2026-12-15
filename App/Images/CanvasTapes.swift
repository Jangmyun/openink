import OpenInkCore
import UIKit

/// A cover tape on the canvas (decision 0023), in canvas coordinates.
struct CanvasTape: Identifiable, Equatable, Sendable {
    let id: BlockID
    var origin: CGPoint
    var content: TapeContent

    var frame: CGRect {
        let size = content.size
        return CGRect(x: origin.x, y: origin.y, width: size.width, height: size.height)
    }

    /// Whether a canvas point is on the band.
    func contains(_ point: CGPoint) -> Bool {
        frame.insetBy(dx: -8, dy: -8).contains(point)
            && content.contains(Point(x: point.x - origin.x, y: point.y - origin.y))
    }

    /// Draws the tape into a UIKit-style context whose origin is `region`'s corner.
    /// Covered: an opaque band with faint stripes. Revealed: a dashed outline
    /// (on screen only; exports leave revealed tapes out).
    nonisolated func draw(in region: CGRect, scale: CGFloat, context: CGContext, outlineRevealed: Bool = true) {
        guard content.points.count > 0 else { return }
        if content.revealed && !outlineRevealed { return }
        let path = CGMutablePath()
        let points = content.points.map { CGPoint(x: (origin.x + $0.x - region.minX) * scale, y: (origin.y + $0.y - region.minY) * scale) }
        path.move(to: points[0])
        if points.count == 1 { path.addLine(to: CGPoint(x: points[0].x + 0.1, y: points[0].y)) }
        for p in points.dropFirst() { path.addLine(to: p) }
        let width = CGFloat(content.width) * scale
        let color = UIColor(hexRGBA: content.color) ?? .systemOrange
        context.saveGState()
        if content.revealed {
            // The band's outline, with the overlaps of a winding stroke merged away.
            let band = path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10).normalized()
            context.addPath(band)
            context.setStrokeColor(color.withAlphaComponent(0.8).cgColor)
            context.setLineWidth(max(1.2, scale))
            context.setLineDash(phase: 0, lengths: [5 * max(scale, 0.6), 4 * max(scale, 0.6)])
            context.strokePath()
        } else {
            context.addPath(path)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            // Diagonal stripes inside the band, so it reads as tape.
            let band = path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
            context.addPath(band)
            context.clip()
            let bounds = band.boundingBox
            context.setStrokeColor(UIColor.white.withAlphaComponent(0.18).cgColor)
            context.setLineWidth(max(2, 3 * scale))
            var x = bounds.minX - bounds.height
            while x < bounds.maxX {
                context.move(to: CGPoint(x: x, y: bounds.maxY))
                context.addLine(to: CGPoint(x: x + bounds.height, y: bounds.minY))
                x += 12 * max(scale, 0.5)
            }
            context.strokePath()
        }
        context.restoreGState()
    }
}

/// Stamps and cover tapes above the ink, and the tape being drawn.
final class TapeLayerView: UIView {
    private var tapes: [CanvasTape] = []
    private var stamps: [CanvasItem] = []
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private var moving: (ids: Set<BlockID>, transform: CGAffineTransform)?
    /// The tape being drawn (canvas points), its width and color.
    private var live: (points: [CGPoint], width: CGFloat, color: String)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ tapes: [CanvasTape]) {
        guard tapes != self.tapes else { return }
        self.tapes = tapes
        moving = nil
        setNeedsDisplay()
    }

    func showStamps(_ stamps: [CanvasItem]) {
        guard stamps != self.stamps else { return }
        self.stamps = stamps
        moving = nil
        setNeedsDisplay()
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        if !tapes.isEmpty || !stamps.isEmpty || live != nil { setNeedsDisplay() }
    }

    func preview(_ ids: Set<BlockID>, transform: CGAffineTransform?) {
        guard !ids.isEmpty else { return }
        moving = transform.map { (ids, $0) }
        setNeedsDisplay()
    }

    /// Tapes and stamps the eraser is over (hovering or passing): drawn faded.
    private var erasing: Set<BlockID> = []

    func markErasing(_ ids: Set<BlockID>) {
        guard ids != erasing else { return }
        erasing = ids
        setNeedsDisplay()
    }

    /// Tapes left out while the shape editor shows them being reshaped.
    private var hiddenTapes: Set<BlockID> = []

    func hide(_ ids: Set<BlockID>) {
        guard ids != hiddenTapes else { return }
        hiddenTapes = ids
        setNeedsDisplay()
    }

    func drawLive(_ points: [CGPoint]?, width: CGFloat, color: String) {
        live = points.map { ($0, width, color) }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let region = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                            width: bounds.width / zoomScale, height: bounds.height / zoomScale)
        for var stamp in stamps {
            if let moving, moving.ids.contains(stamp.id) {
                let t = moving.transform
                stamp.origin = stamp.origin.applying(t)
                stamp.content = stamp.content.scaled(by: sqrt(abs(t.a * t.d - t.b * t.c)))
            }
            context.saveGState()
            if erasing.contains(stamp.id) { context.setAlpha(0.3) }
            stamp.drawStamp(in: region, scale: zoomScale, context: context)
            context.restoreGState()
        }
        for var tape in tapes where !hiddenTapes.contains(tape.id) {
            if let moving, moving.ids.contains(tape.id) {
                let t = moving.transform
                let scale = sqrt(abs(t.a * t.d - t.b * t.c))
                // The tape's points through the transform, kept relative to its new corner.
                let canvasPoints = tape.content.points.map {
                    CGPoint(x: tape.origin.x + $0.x, y: tape.origin.y + $0.y).applying(t)
                }
                let made = TapeContent.from(canvasPoints: canvasPoints.map { Point(x: $0.x, y: $0.y) },
                                            width: tape.content.width * scale, color: tape.content.color)
                tape.origin = CGPoint(x: made.origin.x, y: made.origin.y)
                tape.content.points = made.tape.points
                tape.content.width = made.tape.width
            }
            guard tape.frame.intersects(region) else { continue }
            context.saveGState()
            if erasing.contains(tape.id) { context.setAlpha(0.3) }
            tape.draw(in: region, scale: zoomScale, context: context)
            context.restoreGState()
        }
        if let live, !live.points.isEmpty {
            let made = TapeContent.from(canvasPoints: live.points.map { Point(x: $0.x, y: $0.y) }, width: live.width, color: live.color)
            CanvasTape(id: BlockID(), origin: CGPoint(x: made.origin.x, y: made.origin.y), content: made.tape)
                .draw(in: region, scale: zoomScale, context: context)
        }
    }
}

/// Draws cover tape with the tape tool: pencil touches (and finger ones with
/// finger drawing), one at a time. A tap (no movement) toggles the tape under it.
/// Holding still mid-stroke snaps it to a shape, like the pens; moving on
/// then sizes the shape until the touch lifts.
final class TapeRecognizer: UIGestureRecognizer {
    /// A touch started drawing.
    var onStart: (() -> Void)?
    /// Canvas points of the touch so far.
    var onMove: (([CGPoint]) -> Void)?
    var onEnd: (([CGPoint]) -> Void)?
    /// Held still: the stroke's canvas points and where it's held. Return true if a shape took over.
    var onHold: (([CGPoint], CGPoint) -> Bool)?
    /// After a snap: the touch moved (canvas point), lifted, or was cancelled.
    var onAdjust: ((CGPoint) -> Void)?
    var onAdjustEnded: (() -> Void)?
    var onAdjustCancelled: (() -> Void)?
    private var holdTimer: Timer?
    private var anchor: CGPoint = .zero
    private var snapped = false
    /// A tap's canvas point, and whether the pencil made it.
    var onTap: ((CGPoint, Bool) -> Void)?
    /// Converts a point in the canvas's container to canvas coordinates.
    var toCanvas: (CGPoint) -> CGPoint = { $0 }
    private var points: [CGPoint] = []
    private var start: CGPoint = .zero
    private var moved = false
    private var pencil = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, touches.count == 1, let touch = touches.first, let view = view?.superview else {
            for touch in touches { ignore(touch, for: event) }
            return
        }
        start = touch.location(in: view)
        pencil = touch.type == .pencil
        points = [toCanvas(start)]
        moved = false
        snapped = false
        restartHold(at: start)
        onStart?()
        state = .began
    }

    private func restartHold(at location: CGPoint) {
        anchor = location
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: HoldToSnapRecognizer.holdDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.moved, !self.snapped else { return }
                self.snapped = self.onHold?(self.points, self.toCanvas(self.anchor)) ?? false
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view = view?.superview else { return }
        let location = touch.location(in: view)
        state = .changed
        if snapped {
            onAdjust?(toCanvas(location))
            return
        }
        if !moved, hypot(location.x - start.x, location.y - start.y) > 6 { moved = true }
        if hypot(location.x - anchor.x, location.y - anchor.y) > 4 { restartHold(at: location) }
        for coalesced in event.coalescedTouches(for: touch) ?? [touch] {
            points.append(toCanvas(coalesced.location(in: view)))
        }
        if moved { onMove?(points) }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        holdTimer?.invalidate()
        if snapped {
            onAdjustEnded?()
            state = .ended
            return
        }
        if moved { onEnd?(points) } else if let first = points.first { onTap?(first, pencil) }
        onMove?([])
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        holdTimer?.invalidate()
        if snapped { onAdjustCancelled?() }
        onMove?([])
        state = .cancelled
    }

    override func reset() {
        holdTimer?.invalidate()
        points = []
        moved = false
        snapped = false
    }
}

/// Watches the eraser's touches (without taking them from PencilKit) and
/// reports the canvas points it passed: the stroke eraser erases along them
/// (PencilKit's drawing is switched off then), and tapes it touched go too.
final class EraserWatcher: UIGestureRecognizer {
    var toCanvas: (CGPoint) -> CGPoint = { $0 }
    var onEnd: (([CGPoint]) -> Void)?
    /// The points so far, as the touch moves.
    var onMove: (([CGPoint]) -> Void)?
    /// The touch was cancelled.
    var onCancel: (() -> Void)?
    private var points: [CGPoint] = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view = view?.superview else { return }
        points = [toCanvas(touch.location(in: view))]
        onMove?(points)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view = view?.superview else { return }
        for coalesced in event.coalescedTouches(for: touch) ?? [touch] {
            points.append(toCanvas(coalesced.location(in: view)))
        }
        onMove?(points)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        onEnd?(points)
        points = []
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        points = []
        onCancel?()
        state = .failed
    }

    /// Switched off mid-stroke (another tool): the stroke ends where it is.
    override func reset() {
        super.reset()
        if !points.isEmpty { onEnd?(points) }
        points = []
    }
}

/// A ring as wide as the eraser erases, around the pencil tip, while it
/// erases or hovers: PencilKit shows no size for its eraser.
final class EraserCursorView: UIView {
    private let ring = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        ring.fillColor = UIColor.systemGray.withAlphaComponent(0.12).cgColor
        ring.strokeColor = UIColor.systemGray.cgColor
        ring.lineWidth = 1.5
        ring.isHidden = true
        layer.addSublayer(ring)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows the ring centred on `center` (this view's points), `diameter` across.
    func show(at center: CGPoint, diameter: CGFloat) {
        let size = max(diameter, 4)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.path = UIBezierPath(ovalIn: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)).cgPath
        ring.isHidden = false
        CATransaction.commit()
    }

    func hide() {
        guard !ring.isHidden else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.isHidden = true
        CATransaction.commit()
    }

    #if DEBUG
    var debugIsShown: Bool { !ring.isHidden }
    /// The ring's box, in this view's points.
    var debugFrame: CGRect { ring.path?.boundingBox ?? .null }
    #endif
}
