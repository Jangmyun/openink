import OpenInkCore
import PencilKit
import UIKit

/// Watches Apple Pencil without taking part in drawing. When the pencil is
/// held still mid-stroke, it reports the points drawn so far; if they made
/// a shape, the stroke becomes that shape at once, and moving the pencil
/// before lifting it reshapes it.
final class HoldToSnapRecognizer: UIGestureRecognizer {
    /// The pencil was held still. Points are in the view's coordinates.
    /// Return true if a shape took over the stroke.
    var onHold: (([CGPoint], CGPoint) -> Bool)?
    /// After a snap: the pencil moved to a point, or was lifted.
    var onAdjust: ((CGPoint) -> Void)?
    var onAdjustEnded: ((CGPoint) -> Void)?
    var onAdjustCancelled: (() -> Void)?
    /// A new pencil stroke started.
    var onPencilDown: (() -> Void)?

    static let holdDuration: TimeInterval = 0.45
    private static let stillDistance: CGFloat = 4

    private var points: [CGPoint] = []
    private var anchor: CGPoint = .zero
    private var holdTimer: Timer?
    private var snapped = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        snapped = false
        points = [touch.location(in: view)]
        onPencilDown?()
        restartHold(at: points[0])
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: view)
        if snapped {
            onAdjust?(location)
            return
        }
        for sample in event.coalescedTouches(for: touch) ?? [touch] { points.append(sample.location(in: view)) }
        if hypot(location.x - anchor.x, location.y - anchor.y) > Self.stillDistance {
            restartHold(at: location)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        holdTimer?.invalidate()
        if snapped, let touch = touches.first { onAdjustEnded?(touch.location(in: view)) }
        snapped = false
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        holdTimer?.invalidate()
        if snapped { onAdjustCancelled?() }
        snapped = false
        state = .failed
    }

    override func reset() {
        holdTimer?.invalidate()
    }

    private func restartHold(at location: CGPoint) {
        anchor = location
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.snapped else { return }
                self.snapped = self.onHold?(self.points, self.anchor) ?? false
            }
        }
    }
}

/// How a shape stroke looks. PencilKit doesn't draw a point at the tool's
/// width: a pencil at width 4 draws points about 1.5 pt wide at half opacity,
/// for example. So the look is copied from a real stroke of the same pen.
struct ShapeStyle {
    struct Sample {
        var size: CGSize
        var opacity: CGFloat
        var force: CGFloat
        var azimuth: CGFloat
        var altitude: CGFloat
        /// Pencil shading and texture, as the reference stroke had them.
        var texture: (scale: CGFloat, threshold: CGFloat, jitter: CGFloat?)?

        /// Typical values along a stroke (medians, so the ends don't skew them).
        init?(_ stroke: PKStroke) {
            let points = Array(stroke.path)
            guard !points.isEmpty else { return nil }
            func median(_ values: [CGFloat]) -> CGFloat { values.sorted()[values.count / 2] }
            let scale = sqrt(abs(stroke.transform.a * stroke.transform.d - stroke.transform.b * stroke.transform.c))
            size = CGSize(width: median(points.map(\.size.width)) * scale, height: median(points.map(\.size.height)) * scale)
            opacity = median(points.map(\.opacity))
            force = median(points.map(\.force))
            azimuth = median(points.map(\.azimuth))
            altitude = median(points.map(\.altitude))
            let jitters = points.compactMap(\.lateralJitterIfAvailable).map { CGFloat($0) }
            texture = (median(points.map(\.secondaryScale)), median(points.map(\.threshold)),
                       jitters.isEmpty ? nil : median(jitters))
        }

        /// A guess for a pen nothing has been drawn with yet.
        init(ink: PKInk.InkType, width: CGFloat) {
            switch ink {
            case .pencil, .crayon:
                size = CGSize(width: width * 0.4, height: width * 0.4)
                opacity = 0.5
            default:
                size = CGSize(width: width, height: width)
                opacity = 1
            }
            force = 1
            azimuth = 0
            altitude = .pi / 3
            texture = nil
        }
    }

    var ink: PKInk
    var sample: Sample

    /// Line width to preview the shape with.
    var width: CGFloat { sample.size.width }

    func stroke(_ shape: RecognizedShape, creationDate: Date = .now) -> PKStroke {
        // Corners repeated and closed shapes started mid-edge, so PencilKit's
        // spline draws every corner alike.
        let outline = ShapeRecognizer.strokePoints(of: shape, spacing: 3)
        let points = outline.enumerated().map { index, point -> PKStrokePoint in
            PKStrokePoint.make(location: CGPoint(x: point.x, y: point.y), timeOffset: 0.004 * Double(index), size: sample.size,
                               opacity: sample.opacity, force: sample.force, azimuth: sample.azimuth, altitude: sample.altitude,
                               secondaryScale: sample.texture.map { Double($0.scale) }, threshold: sample.texture.map { Double($0.threshold) },
                               lateralJitter: sample.texture?.jitter.map { Double($0) })
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: creationDate))
    }
}

extension PKStroke {
    /// This stroke redrawn as a clean shape, or `nil` if it isn't one.
    func snappedToShape() -> PKStroke? {
        let points = path.map { $0.location.applying(transform) }
        guard let shape = ShapeRecognizer.recognize(points.map { Point(x: $0.x, y: $0.y) }),
              let sample = ShapeStyle.Sample(self) else { return nil }
        return ShapeStyle(ink: ink, sample: sample).stroke(shape, creationDate: path.creationDate)
    }
}

/// The shape just drawn: a preview while it is being reshaped, and, once
/// placed, handles to resize it (corners, or a line's ends) and a body that
/// a finger drags to move it. A pencil touching anything but a handle passes
/// through to write.
final class ShapeEditView: UIView {
    /// Reshaping started, changed and finished (canvas coordinates).
    var onBegan: (() -> Void)?
    var onChanged: ((RecognizedShape) -> Void)?
    var onEnded: ((RecognizedShape) -> Void)?

    private(set) var shape: RecognizedShape?
    private var selected = false
    private var color: UIColor = .black
    private var width: CGFloat = 2
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private let previewLayer = CAShapeLayer()
    private let boxLayer = CAShapeLayer()
    private let handlesLayer = CAShapeLayer()
    private static let handleRadius: CGFloat = 9
    private static let handleHit: CGFloat = 26

    private enum Drag { case handle(Int), body }
    private var drag: (kind: Drag, start: CGPoint, shape: RecognizedShape)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        previewLayer.fillColor = nil
        previewLayer.lineCap = .round
        previewLayer.lineJoin = .round
        boxLayer.fillColor = nil
        boxLayer.strokeColor = UIColor.tintColor.cgColor
        boxLayer.lineWidth = 1
        boxLayer.lineDashPattern = [5, 4]
        handlesLayer.fillColor = UIColor.white.cgColor
        handlesLayer.strokeColor = UIColor.tintColor.cgColor
        handlesLayer.lineWidth = 1.5
        for sublayer in [previewLayer, boxLayer, handlesLayer] { layer.addSublayer(sublayer) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `shape` drawn in ink (the stroke itself is hidden meanwhile).
    func preview(_ shape: RecognizedShape, color: UIColor, width: CGFloat) {
        self.shape = shape
        self.color = color
        self.width = width
        update()
    }

    /// Shows handles around the placed shape (the stroke is on the canvas).
    func select(_ shape: RecognizedShape) {
        self.shape = shape
        selected = true
        update()
    }

    func clear() {
        shape = nil
        selected = false
        drag = nil
        update()
    }

    var isActive: Bool { shape != nil }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        update()
    }

    private func screen(_ p: Point) -> CGPoint {
        CGPoint(x: p.x * zoomScale - contentOffset.x, y: p.y * zoomScale - contentOffset.y)
    }

    private func canvas(_ p: CGPoint) -> Point {
        Point(x: (p.x + contentOffset.x) / zoomScale, y: (p.y + contentOffset.y) / zoomScale)
    }

    /// Handle positions in canvas coordinates: a line's ends, or the corners of the bounds.
    private func handles(of shape: RecognizedShape) -> [Point] {
        if case .line(let a, let b) = shape { return [a, b] }
        let b = shape.bounds
        return [Point(x: b.minX, y: b.minY), Point(x: b.maxX, y: b.minY), Point(x: b.maxX, y: b.maxY), Point(x: b.minX, y: b.maxY)]
    }

    private func update() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let shape else {
            previewLayer.path = nil
            boxLayer.path = nil
            handlesLayer.path = nil
            return
        }
        // The preview only shows while the stroke is lifted off the canvas.
        if drag != nil || !selected {
            let outline = ShapeRecognizer.outline(of: shape, spacing: 3)
            let path = UIBezierPath()
            for (i, p) in outline.enumerated() {
                i == 0 ? path.move(to: screen(p)) : path.addLine(to: screen(p))
            }
            previewLayer.path = path.cgPath
            previewLayer.strokeColor = color.cgColor
            previewLayer.lineWidth = max(width * zoomScale, 1)
        } else {
            previewLayer.path = nil
        }
        guard selected else {
            boxLayer.path = nil
            handlesLayer.path = nil
            return
        }
        let corners = handles(of: shape).map(screen)
        if case .line = shape {
            boxLayer.path = nil
        } else {
            let b = shape.bounds
            let box = CGRect(origin: screen(b.origin), size: CGSize(width: b.width * zoomScale, height: b.height * zoomScale))
            boxLayer.path = UIBezierPath(rect: box.insetBy(dx: -4, dy: -4)).cgPath
        }
        let dots = UIBezierPath()
        for c in corners {
            dots.append(UIBezierPath(ovalIn: CGRect(x: c.x - Self.handleRadius, y: c.y - Self.handleRadius,
                                                    width: 2 * Self.handleRadius, height: 2 * Self.handleRadius)))
        }
        handlesLayer.path = dots.cgPath
    }

    private func handle(at point: CGPoint) -> Int? {
        guard let shape, selected else { return nil }
        return handles(of: shape).map(screen).firstIndex { hypot($0.x - point.x, $0.y - point.y) <= Self.handleHit }
    }

    private func bodyContains(_ point: CGPoint) -> Bool {
        guard let shape, selected else { return false }
        if case .line(let a, let b) = shape {
            let p = canvas(point), d = Self.handleHit / zoomScale
            let dx = b.x - a.x, dy = b.y - a.y, length2 = max(dx * dx + dy * dy, 0.0001)
            let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length2, 0), 1)
            return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy)) <= d
        }
        let b = shape.bounds
        return CGRect(origin: screen(b.origin), size: CGSize(width: b.width * zoomScale, height: b.height * zoomScale))
            .insetBy(dx: -8, dy: -8).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard selected else { return nil }
        if handle(at: point) != nil { return self }
        // A pencil inside the shape writes; a finger moves it.
        let pencil = event?.allTouches?.contains { $0.type == .pencil } ?? false
        return !pencil && bodyContains(point) ? self : nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let shape else { return }
        let point = touch.location(in: self)
        let kind: Drag = handle(at: point).map { .handle($0) } ?? .body
        drag = (kind, point, shape)
        onBegan?()
        update()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let drag else { return }
        let point = touch.location(in: self)
        let reshaped: RecognizedShape
        switch drag.kind {
        case .body:
            reshaped = drag.shape.moved(by: Point(x: (point.x - drag.start.x) / zoomScale, y: (point.y - drag.start.y) / zoomScale))
        case .handle(let index):
            let target = canvas(point)
            if case .line(let a, let b) = drag.shape {
                reshaped = index == 0 ? .line(target, b) : .line(a, target)
            } else {
                let corners = handles(of: drag.shape)
                reshaped = drag.shape.resized(anchor: corners[(index + 2) % 4], to: target, minimumSize: 8)
            }
        }
        shape = reshaped
        onChanged?(reshaped)
        update()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drag != nil, let shape else { return }
        drag = nil
        onEnded?(shape)
        update()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }
}
