import OpenInkCore
import UIKit

/// A picture placed on the canvas, in canvas coordinates.
struct CanvasImage: Identifiable, Equatable, Sendable {
    let id: BlockID
    let file: String
    var frame: CGRect
}

/// Pictures drawn behind the ink, following the canvas like the PDF pages.
final class ImageLayerView: UIView {
    private let content = UIView()
    private var views: [BlockID: UIImageView] = [:]
    private var cache: [String: UIImage] = [:]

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
        }
        for image in images {
            let view = views[image.id] ?? {
                let view = UIImageView()
                view.contentMode = .scaleToFill
                view.layer.minificationFilter = .trilinear
                content.addSubview(view)
                views[image.id] = view
                return view
            }()
            if view.image == nil {
                if cache[image.file] == nil { cache[image.file] = UIImage(contentsOfFile: url(image.file).path(percentEncoded: false)) }
                view.image = cache[image.file]
            }
            view.frame = image.frame
            frames[image.id] = image.frame
        }
    }

    private var frames: [BlockID: CGRect] = [:]

    /// Shows `ids` moved by `transform` (canvas points) while the lasso drags
    /// them; nil puts them back.
    func preview(_ ids: Set<BlockID>, transform: CGAffineTransform?) {
        for id in ids {
            guard let view = views[id], let frame = frames[id] else { continue }
            view.frame = transform.map { frame.applying($0) } ?? frame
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

/// Selection frame for one picture, above the ink. Drag inside to move,
/// drag any corner handle to resize (keeping proportions, the opposite
/// corner stays put). Touches
/// elsewhere pass through to the canvas.
final class ImageSelectionView: UIView {
    var onChange: ((BlockID, CGRect) -> Void)?
    var onDelete: ((BlockID) -> Void)?
    /// A move or resize finished; passes the frame it started from.
    var onCommit: ((BlockID, CGRect) -> Void)?
    var onDeselect: (() -> Void)?

    private(set) var selection: CanvasImage?
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private let border = CAShapeLayer()
    private let handle = CAShapeLayer()
    /// The corner being dragged, as signs: x -1 left, +1 right; y -1 top, +1 bottom.
    private var dragStart: (frame: CGRect, point: CGPoint, corner: (x: CGFloat, y: CGFloat)?)?
    private static let corners: [(x: CGFloat, y: CGFloat)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]
    private static let handleRadius: CGFloat = 11

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        border.fillColor = nil
        border.strokeColor = UIColor.tintColor.cgColor
        border.lineWidth = 2
        handle.fillColor = UIColor.white.cgColor
        handle.strokeColor = UIColor.tintColor.cgColor
        handle.lineWidth = 2
        layer.addSublayer(border)
        layer.addSublayer(handle)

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

    private var screenFrame: CGRect? {
        selection.map { frame in
            CGRect(x: frame.frame.minX * zoomScale - contentOffset.x, y: frame.frame.minY * zoomScale - contentOffset.y,
                   width: frame.frame.width * zoomScale, height: frame.frame.height * zoomScale)
        }
    }

    private func handleCenter(_ corner: (x: CGFloat, y: CGFloat), of frame: CGRect) -> CGPoint {
        CGPoint(x: corner.x < 0 ? frame.minX : frame.maxX, y: corner.y < 0 ? frame.minY : frame.maxY)
    }

    /// The corner handle under `point`, if any.
    private func corner(at point: CGPoint) -> (x: CGFloat, y: CGFloat)? {
        guard let frame = screenFrame else { return nil }
        return Self.corners
            .map { ($0, hypot(point.x - handleCenter($0, of: frame).x, point.y - handleCenter($0, of: frame).y)) }
            .filter { $0.1 < Self.handleRadius * 2.2 }
            .min { $0.1 < $1.1 }?.0
    }

    private func layout() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let frame = screenFrame {
            border.path = UIBezierPath(rect: frame).cgPath
            let r = Self.handleRadius
            let path = UIBezierPath()
            for corner in Self.corners {
                let center = handleCenter(corner, of: frame)
                path.append(UIBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)))
            }
            handle.path = path.cgPath
        } else {
            border.path = nil
            handle.path = nil
        }
        CATransaction.commit()
    }

    /// Only the selected picture and its handle take touches.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let frame = screenFrame else { return nil }
        if corner(at: point) != nil { return self }
        return frame.insetBy(dx: -8, dy: -8).contains(point) ? self : nil
    }

    @objc private func tap(_ recognizer: UITapGestureRecognizer) {
        showMenu(at: recognizer.location(in: self))
    }

    @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
        guard let selection else { return }
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            dragStart = (selection.frame, point, corner(at: point))
        case .changed:
            guard let start = dragStart else { return }
            let dx = (point.x - start.point.x) / zoomScale, dy = (point.y - start.point.y) / zoomScale
            var frame = start.frame
            if let corner = start.corner {
                frame = Self.resized(start.frame, corner: corner, dx: dx, dy: dy)
            } else {
                frame.origin = CGPoint(x: start.frame.minX + dx, y: start.frame.minY + dy)
            }
            self.selection?.frame = frame
            layout()
            onChange?(selection.id, frame)
        default:
            if let start = dragStart, start.frame != selection.frame { onCommit?(selection.id, start.frame) }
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
        guard let frame = screenFrame, let menu = interactions.compactMap({ $0 as? UIEditMenuInteraction }).first else { return }
        let configuration = UIEditMenuConfiguration(identifier: nil, sourcePoint: point ?? CGPoint(x: frame.midX, y: frame.minY))
        menu.presentEditMenu(with: configuration)
    }
}

extension ImageSelectionView: @preconcurrency UIEditMenuInteractionDelegate {
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let id = selection?.id else { return nil }
        return UIMenu(children: [
            UIAction(title: String(localized: "완료"), image: UIImage(systemName: "checkmark")) { [weak self] _ in self?.onDeselect?() },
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
