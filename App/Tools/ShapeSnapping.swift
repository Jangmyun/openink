import OpenInkCore
import PencilKit
import UIKit

/// Watches Apple Pencil without taking part in drawing, and reports when a
/// stroke ends after the pencil was held still: the "draw and hold" gesture
/// that turns a rough shape into a clean one.
final class HoldToSnapRecognizer: UIGestureRecognizer {
    /// Called when a stroke ends after a hold.
    var onHoldEnded: (() -> Void)?
    /// Called the moment the hold is long enough, for feedback.
    var onHoldReached: ((CGPoint) -> Void)?

    static let holdDuration: TimeInterval = 0.45
    private static let stillDistance: CGFloat = 4

    private var anchor: CGPoint = .zero
    private var anchorTime: TimeInterval = 0
    private var holdTimer: Timer?
    private var reached = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        reached = false
        restartHold(at: touch.location(in: view), time: touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: view)
        if hypot(location.x - anchor.x, location.y - anchor.y) > Self.stillDistance {
            reached = false
            restartHold(at: location, time: touch.timestamp)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        holdTimer?.invalidate()
        if let touch = touches.first, reached || touch.timestamp - anchorTime >= Self.holdDuration {
            onHoldEnded?()
        }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        holdTimer?.invalidate()
        state = .failed
    }

    override func reset() {
        holdTimer?.invalidate()
        reached = false
    }

    private func restartHold(at location: CGPoint, time: TimeInterval) {
        anchor = location
        anchorTime = time
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reached = true
                self.onHoldReached?(self.anchor)
            }
        }
    }
}

extension PKStroke {
    /// This stroke redrawn as a clean shape, or `nil` if it isn't one.
    func snappedToShape() -> PKStroke? {
        let points = path.map { $0.location.applying(transform) }
        guard let shape = ShapeRecognizer.recognize(points.map { Point(x: $0.x, y: $0.y) }) else { return nil }
        let outline = ShapeRecognizer.outline(of: shape, spacing: 3)

        // Keep the stroke's look: its average tip size, pressure and angle.
        let samples = Array(path)
        let count = CGFloat(max(samples.count, 1))
        let size = samples.reduce(CGSize.zero) { CGSize(width: $0.width + $1.size.width, height: $0.height + $1.size.height) }
        let averageSize = CGSize(width: size.width / count, height: size.height / count)
        let force = samples.reduce(0) { $0 + $1.force } / count
        let opacity = samples.reduce(0) { $0 + $1.opacity } / count
        let reference = samples.first
        let duration = samples.last?.timeOffset ?? 0

        let newPoints = outline.enumerated().map { index, point in
            PKStrokePoint(
                location: CGPoint(x: point.x, y: point.y),
                timeOffset: duration * Double(index) / Double(max(outline.count - 1, 1)),
                size: averageSize,
                opacity: opacity,
                force: force,
                azimuth: reference?.azimuth ?? 0,
                altitude: reference?.altitude ?? .pi / 2
            )
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: newPoints, creationDate: path.creationDate))
    }
}
