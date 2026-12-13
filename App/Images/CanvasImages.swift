import OpenInkCore
import UIKit

/// A picture placed on the canvas, in canvas coordinates. `frame` is the
/// picture before it is turned (decision 0028); `edits` crop, fade, turn
/// and frame it.
struct CanvasImage: Identifiable, Equatable, Sendable {
    let id: BlockID
    let file: String
    var frame: CGRect
    var edits = ImageEdits()

    /// The upright box around the turned picture.
    var bounds: CGRect { CGRect(ImageGeometry.bounds(of: Rect(frame), rotation: edits.rotation)) }

    /// Whether `point` (canvas points) is on the turned picture, give or take `slop`.
    func contains(_ point: CGPoint, slop: CGFloat = 0) -> Bool {
        ImageGeometry.contains(Point(x: point.x, y: point.y), frame: Rect(frame), rotation: edits.rotation, slop: slop)
    }
}

/// A picture to draw in an export or thumbnail: its unturned frame (canvas
/// points), its file and its edits.
typealias PlacedImage = (frame: CGRect, url: URL, edits: ImageEdits)

enum PictureRenderer {
    /// The upright box around a placed picture, turned.
    nonisolated static func bounds(of image: PlacedImage) -> CGRect {
        CGRect(ImageGeometry.bounds(of: Rect(image.frame), rotation: image.edits.rotation))
    }

    /// Draws the pictures that overlap `region` into the current UIKit context,
    /// whose origin is `region`'s corner, `scale` context points per canvas point.
    nonisolated static func draw(_ images: [PlacedImage], in region: CGRect, scale: CGFloat) {
        for image in images where bounds(of: image).intersects(region) {
            guard let picture = UIImage(contentsOfFile: image.url.path(percentEncoded: false)) else { continue }
            draw(picture, in: CGRect(x: (image.frame.minX - region.minX) * scale, y: (image.frame.minY - region.minY) * scale,
                                     width: image.frame.width * scale, height: image.frame.height * scale),
                 edits: image.edits, scale: scale)
        }
    }

    /// Draws `picture` with its edits into `rect` (the unturned frame, in the
    /// context's coordinates) of the current UIKit context; `scale` is
    /// context points per canvas point (for the border's width). The same
    /// result as `PictureView` on screen.
    nonisolated static func draw(_ picture: UIImage, in rect: CGRect, edits: ImageEdits, scale: CGFloat) {
        guard let context = UIGraphicsGetCurrentContext(), rect.width > 0, rect.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.midX, y: rect.midY)
        if edits.rotation != 0 { context.rotate(by: edits.rotation * .pi / 180) }
        let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
        let radius = edits.cornerRadius(for: Size(width: rect.width, height: rect.height))
        context.saveGState()
        context.addPath(roundedPath(local, radius: radius))
        context.clip()
        let crop = edits.cropRect
        let whole = CGRect(x: local.minX - crop.minX / crop.width * local.width, y: local.minY - crop.minY / crop.height * local.height,
                           width: local.width / crop.width, height: local.height / crop.height)
        picture.draw(in: whole, blendMode: .normal, alpha: min(max(edits.opacity, 0), 1))
        context.restoreGState()
        if let border = edits.border, border.width > 0 {
            // Inside the frame, as CALayer draws it on screen.
            let width = min(border.width * scale, min(rect.width, rect.height) / 2)
            context.addPath(roundedPath(local.insetBy(dx: width / 2, dy: width / 2), radius: max(radius - width / 2, 0)))
            context.setLineWidth(width)
            context.setStrokeColor((UIColor(hexRGBA: border.color) ?? .black).cgColor)
            context.strokePath()
        }
    }

    /// Circular corners, like `CALayer.cornerRadius`.
    nonisolated private static func roundedPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let r = min(radius, rect.width / 2 - 0.001, rect.height / 2 - 0.001)
        guard r > 0 else { return CGPath(rect: rect, transform: nil) }
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }
}

/// One picture on screen: a layer showing the cropped part, faded, inside
/// a view that is turned, rounds the corners and draws the border.
final class PictureView: UIView {
    let picture = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        picture.minificationFilter = .trilinear
        picture.contentsGravity = .resize
        layer.addSublayer(picture)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func place(_ frame: CGRect, edits: ImageEdits) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        transform = .identity
        bounds = CGRect(origin: .zero, size: frame.size)
        center = CGPoint(x: frame.midX, y: frame.midY)
        transform = CGAffineTransform(rotationAngle: edits.rotation * .pi / 180)
        picture.frame = bounds
        picture.contentsRect = CGRect(edits.cropRect)
        picture.opacity = Float(min(max(edits.opacity, 0), 1))
        layer.cornerRadius = edits.cornerRadius(for: Size(width: frame.width, height: frame.height))
        layer.borderWidth = min(edits.border?.width ?? 0, min(frame.width, frame.height) / 2)
        layer.borderColor = edits.border.flatMap { UIColor(hexRGBA: $0.color) }?.cgColor
        CATransaction.commit()
    }
}

/// Pictures drawn behind the ink, following the canvas like the PDF pages.
final class ImageLayerView: UIView {
    private let content = UIView()
    private var views: [BlockID: PictureView] = [:]
    private var cache: [String: UIImage] = [:]
    private var placed: [BlockID: CanvasImage] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        content.layer.anchorPoint = .zero
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ images: [CanvasImage], url: (String) -> URL) {
        let ids = Set(images.map(\.id))
        for (id, view) in views where !ids.contains(id) {
            view.removeFromSuperview()
            views[id] = nil
            placed[id] = nil
        }
        for image in images {
            let view = views[image.id] ?? {
                let view = PictureView()
                content.addSubview(view)
                views[image.id] = view
                return view
            }()
            if view.picture.contents == nil {
                if cache[image.file] == nil { cache[image.file] = UIImage(contentsOfFile: url(image.file).path(percentEncoded: false)) }
                view.picture.contents = cache[image.file]?.cgImage
            }
            view.place(image.frame, edits: image.edits)
            placed[image.id] = image
        }
    }

    /// Shows `ids` moved by `transform` (canvas points) while the lasso drags
    /// them; nil puts them back. The lasso only moves and scales objects, so
    /// a turned picture keeps its angle.
    func preview(_ ids: Set<BlockID>, transform: CGAffineTransform?) {
        for id in ids {
            guard let view = views[id], let image = placed[id] else { continue }
            view.place(transform.map { image.frame.applying($0) } ?? image.frame, edits: image.edits)
        }
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.transform = CGAffineTransform(scaleX: zoomScale, y: zoomScale)
        content.layer.position = CGPoint(x: -contentOffset.x, y: -contentOffset.y)
        CATransaction.commit()
    }
}

/// Selection frame for one picture, above the ink, following its turn.
/// Drag inside to move, drag any corner handle to resize (keeping
/// proportions, the opposite corner stays put), drag the dot above the top
/// edge to turn it (snapping to right angles). Touches elsewhere pass
/// through to the canvas.
final class ImageSelectionView: UIView {
    var onChange: ((BlockID, CGRect) -> Void)?
    var onDelete: ((BlockID) -> Void)?
    /// A move or resize finished; passes the frame it started from.
    var onCommit: ((BlockID, CGRect) -> Void)?
    var onDeselect: (() -> Void)?
    /// Opens the picture editor (crop, opacity, border, corners).
    var onEdit: ((BlockID) -> Void)?
    /// Live turn while the rotation handle is dragged, in degrees.
    var onRotate: ((BlockID, Double) -> Void)?
    /// A turn finished; passes the angle it started from.
    var onRotateCommit: ((BlockID, Double) -> Void)?

    private(set) var selection: CanvasImage?
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private let border = CAShapeLayer()
    private let handle = CAShapeLayer()
    private let rotateLayer = CAShapeLayer()
    private enum Drag {
        case move
        /// The corner being dragged, as signs: x -1 left, +1 right; y -1 top, +1 bottom.
        case corner(x: CGFloat, y: CGFloat)
        case rotate
    }
    private var dragStart: (image: CanvasImage, point: CGPoint, kind: Drag)?
    /// In the order of `ImageGeometry.corners`: top-left, top-right, bottom-right, bottom-left.
    private static let corners: [(x: CGFloat, y: CGFloat)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    private static let handleRadius: CGFloat = 11
    private static let rotateDistance: CGFloat = 36

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        for shape in [border, handle, rotateLayer] {
            shape.strokeColor = UIColor.tintColor.cgColor
            shape.lineWidth = 2
            layer.addSublayer(shape)
        }
        border.fillColor = nil
        handle.fillColor = UIColor.white.cgColor
        rotateLayer.fillColor = UIColor.white.cgColor

        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        addInteraction(UIEditMenuInteraction(delegate: self))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func select(_ image: CanvasImage?) {
        let changed = image?.id != selection?.id
        selection = image
        layout()
        if changed, image != nil { showMenu() }
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        layout()
    }

    private func screen(_ point: Point) -> CGPoint {
        CGPoint(x: point.x * zoomScale - contentOffset.x, y: point.y * zoomScale - contentOffset.y)
    }

    private func canvas(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x + contentOffset.x) / zoomScale, y: (point.y + contentOffset.y) / zoomScale)
    }

    /// The turned picture's corners on screen: top-left, top-right, bottom-right, bottom-left.
    private var screenCorners: [CGPoint]? {
        selection.map { image in ImageGeometry.corners(of: Rect(image.frame), rotation: image.edits.rotation).map(screen) }
    }

    /// The rotation dot: a short line up from the middle of the (turned) top edge.
    private var rotateHandle: (top: CGPoint, dot: CGPoint)? {
        guard let c = screenCorners else { return nil }
        let top = CGPoint(x: (c[0].x + c[1].x) / 2, y: (c[0].y + c[1].y) / 2)
        let up = CGPoint(x: c[0].x - c[3].x, y: c[0].y - c[3].y)
        let length = max(hypot(up.x, up.y), 0.001)
        return (top, CGPoint(x: top.x + up.x / length * Self.rotateDistance, y: top.y + up.y / length * Self.rotateDistance))
    }

    /// The corner handle under `point`, if any.
    private func corner(at point: CGPoint) -> (x: CGFloat, y: CGFloat)? {
        guard let c = screenCorners else { return nil }
        return zip(Self.corners, c)
            .map { ($0, hypot(point.x - $1.x, point.y - $1.y)) }
            .filter { $0.1 < Self.handleRadius * 2.2 }
            .min { $0.1 < $1.1 }?.0
    }

    private func onRotateHandle(_ point: CGPoint) -> Bool {
        guard let dot = rotateHandle?.dot else { return false }
        return hypot(point.x - dot.x, point.y - dot.y) < Self.handleRadius * 2.4
    }

    private func layout() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let c = screenCorners, let rotate = rotateHandle else {
            border.path = nil
            handle.path = nil
            rotateLayer.path = nil
            return
        }
        let outline = UIBezierPath()
        outline.move(to: c[0])
        for p in c.dropFirst() { outline.addLine(to: p) }
        outline.close()
        border.path = outline.cgPath
        let r = Self.handleRadius
        let handles = UIBezierPath()
        for center in c {
            handles.append(UIBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)))
        }
        handle.path = handles.cgPath
        let line = UIBezierPath()
        line.move(to: rotate.top)
        line.addLine(to: CGPoint(x: rotate.dot.x + (rotate.top.x - rotate.dot.x) * 0.8 * r / Self.rotateDistance,
                                 y: rotate.dot.y + (rotate.top.y - rotate.dot.y) * 0.8 * r / Self.rotateDistance))
        line.append(UIBezierPath(ovalIn: CGRect(x: rotate.dot.x - r * 0.8, y: rotate.dot.y - r * 0.8, width: 1.6 * r, height: 1.6 * r)))
        rotateLayer.path = line.cgPath
    }

    /// Only the selected picture and its handles take touches.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let selection else { return nil }
        if corner(at: point) != nil || onRotateHandle(point) { return self }
        return selection.contains(canvas(point), slop: 8 / zoomScale) ? self : nil
    }

    @objc private func tap(_ recognizer: UITapGestureRecognizer) {
        showMenu(at: recognizer.location(in: self))
    }

    @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
        guard let selection else { return }
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            let kind: Drag
            if onRotateHandle(point) {
                kind = .rotate
            } else if let c = corner(at: point) {
                kind = .corner(x: c.x, y: c.y)
            } else {
                kind = .move
            }
            dragStart = (selection, point, kind)
        case .changed:
            guard let start = dragStart else { return }
            let dx = (point.x - start.point.x) / zoomScale, dy = (point.y - start.point.y) / zoomScale
            let frame = start.image.frame
            let rotation = start.image.edits.rotation
            switch start.kind {
            case .rotate:
                let location = canvas(point)
                let degrees = ImageGeometry.rotation(pointingAt: Point(x: location.x, y: location.y), around: Point(x: frame.midX, y: frame.midY))
                guard degrees != selection.edits.rotation else { return }
                self.selection?.edits.rotation = degrees
                layout()
                onRotate?(selection.id, degrees)
            case .corner(let x, let y):
                // The drag in the picture's own (unturned) directions; the opposite corner stays put.
                let local = ImageGeometry.rotate(Point(x: dx, y: dy), by: -rotation, around: .zero)
                let resized = Self.resized(frame, corner: (x, y), dx: local.x, dy: local.y)
                let moved = CGRect(ImageGeometry.frame(Rect(resized), within: Rect(frame), rotation: rotation))
                self.selection?.frame = moved
                layout()
                onChange?(selection.id, moved)
            case .move:
                let moved = frame.offsetBy(dx: dx, dy: dy)
                self.selection?.frame = moved
                layout()
                onChange?(selection.id, moved)
            }
        default:
            if let start = dragStart {
                if case .rotate = start.kind {
                    if start.image.edits.rotation != selection.edits.rotation { onRotateCommit?(selection.id, start.image.edits.rotation) }
                } else if start.image.frame != selection.frame {
                    onCommit?(selection.id, start.image.frame)
                }
            }
            dragStart = nil
        }
    }

    /// `frame` resized by dragging `corner` by (dx, dy) canvas points:
    /// proportions kept, growing along whichever axis moved more outward,
    /// with the opposite corner fixed. At least 40pt wide.
    static func resized(_ frame: CGRect, corner: (x: CGFloat, y: CGFloat), dx: CGFloat, dy: CGFloat) -> CGRect {
        let aspect = frame.height / max(frame.width, 1)
        let width = max(frame.width + max(corner.x * dx, corner.y * dy / max(aspect, 0.01)), 40)
        let height = width * aspect
        return CGRect(x: corner.x > 0 ? frame.minX : frame.maxX - width,
                      y: corner.y > 0 ? frame.minY : frame.maxY - height,
                      width: width, height: height)
    }

    private func showMenu(at point: CGPoint? = nil) {
        guard let rotate = rotateHandle, let menu = interactions.compactMap({ $0 as? UIEditMenuInteraction }).first else { return }
        let configuration = UIEditMenuConfiguration(identifier: nil, sourcePoint: point ?? rotate.top)
        menu.presentEditMenu(with: configuration)
    }
}

extension ImageSelectionView: @preconcurrency UIEditMenuInteractionDelegate {
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let id = selection?.id else { return nil }
        return UIMenu(children: [
            UIAction(title: String(localized: "완료"), image: UIImage(systemName: "checkmark")) { [weak self] _ in self?.onDeselect?() },
            UIAction(title: String(localized: "편집"), image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
                self?.onEdit?(id)
            },
            UIAction(title: String(localized: "삭제"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.onDelete?(id)
            },
        ])
    }
}

extension UIImage {
    /// JPEG no larger than `maxPixels` on its long side, for storing in a note.
    func noteJPEG(maxPixels: CGFloat = 2400) -> Data? {
        let longSide = max(size.width * scale, size.height * scale)
        let factor = min(maxPixels / longSide, 1)
        let target = CGSize(width: (size.width * scale * factor).rounded(), height: (size.height * scale * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.85)
    }
}
