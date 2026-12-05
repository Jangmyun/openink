import OpenInkCore
import UIKit

/// Standard frame sizes, in points (A4 and Letter at 72 pt per inch).
enum FramePreset: String, CaseIterable, Identifiable {
    case a4Portrait, a4Landscape, letterPortrait, widescreen, square

    var id: Self { self }

    var size: CGSize {
        switch self {
        case .a4Portrait: CGSize(width: 595, height: 842)
        case .a4Landscape: CGSize(width: 842, height: 595)
        case .letterPortrait: CGSize(width: 612, height: 792)
        case .widescreen: CGSize(width: 1280, height: 720)
        case .square: CGSize(width: 800, height: 800)
        }
    }

    var label: String {
        switch self {
        case .a4Portrait: String(localized: "A4 세로")
        case .a4Landscape: String(localized: "A4 가로")
        case .letterPortrait: String(localized: "Letter 세로")
        case .widescreen: String(localized: "16:9 슬라이드")
        case .square: String(localized: "정사각형")
        }
    }

    var symbol: String {
        switch self {
        case .a4Portrait, .letterPortrait: "rectangle.portrait"
        case .a4Landscape: "rectangle"
        case .widescreen: "rectangle.ratio.16.to.9"
        case .square: "square"
        }
    }
}

/// What the frame layer can ask the note to do with a frame.
struct FrameActions {
    var move: (BlockID, CGPoint) -> Void = { _, _ in }
    /// New size in canvas points; the top-left corner stays.
    var resize: (BlockID, CGSize) -> Void = { _, _ in }
    var rename: (BlockID) -> Void = { _ in }
    var delete: (BlockID) -> Void = { _ in }
    var focus: (BlockID) -> Void = { _ in }
}

/// Frames on an infinite note: an outline and a title tab above the ink.
/// Drag the tab to move the frame with its contents (they follow when the
/// drag ends); touch and hold it for rename, fit and delete. Touches
/// anywhere else pass through to the canvas.
final class FrameLayerView: UIView {
    private var frames: [CanvasFrame] = []
    private var actions = FrameActions()
    private var dark = false
    private let outlines = CAShapeLayer()
    private var tabs: [BlockID: FrameTab] = [:]
    private var grips: [BlockID: FrameGrip] = [:]
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    /// The frame being dragged and how far, in canvas points.
    private var drag: (id: BlockID, delta: CGPoint)?
    /// The frame being resized and its live size, in canvas points.
    private var sizing: (id: BlockID, size: CGSize)?
    static let minimumSize: CGFloat = 80

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        outlines.fillColor = nil
        outlines.lineWidth = 1.5
        layer.addSublayer(outlines)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ frames: [CanvasFrame], dark: Bool, actions: FrameActions) {
        self.actions = actions
        guard frames != self.frames || dark != self.dark else { return }
        self.frames = frames
        self.dark = dark
        let ids = Set(frames.map(\.id))
        for (id, tab) in tabs where !ids.contains(id) {
            tab.removeFromSuperview()
            tabs[id] = nil
            grips[id]?.removeFromSuperview()
            grips[id] = nil
        }
        for frame in frames {
            let tab = tabs[frame.id] ?? {
                let tab = FrameTab(id: frame.id)
                tab.owner = self
                addSubview(tab)
                tabs[frame.id] = tab
                return tab
            }()
            tab.set(title: frame.title, dark: dark)
            let grip = grips[frame.id] ?? {
                let grip = FrameGrip(id: frame.id)
                grip.owner = self
                addSubview(grip)
                grips[frame.id] = grip
                return grip
            }()
            grip.set(dark: dark)
        }
        outlines.strokeColor = (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.35).cgColor
        layoutFrames()
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        layoutFrames()
    }

    private func onScreen(_ frame: CanvasFrame) -> CGRect {
        var rect = CGRect(frame.rect)
        if let drag, drag.id == frame.id { rect = rect.offsetBy(dx: drag.delta.x, dy: drag.delta.y) }
        if let sizing, sizing.id == frame.id { rect.size = sizing.size }
        return CGRect(x: rect.minX * zoomScale - contentOffset.x, y: rect.minY * zoomScale - contentOffset.y,
                      width: rect.width * zoomScale, height: rect.height * zoomScale)
    }

    private func layoutFrames() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        for frame in frames {
            let rect = onScreen(frame)
            path.addRoundedRect(in: rect, cornerWidth: 6, cornerHeight: 6)
            if let tab = tabs[frame.id] {
                let size = tab.fittingSize(maxWidth: max(rect.width, 80))
                tab.frame = CGRect(x: rect.minX, y: rect.minY - size.height - 4, width: size.width, height: size.height)
            }
            if let grip = grips[frame.id] {
                let side = FrameGrip.side
                grip.frame = CGRect(x: rect.maxX - side / 2, y: rect.maxY - side / 2, width: side, height: side)
            }
        }
        outlines.frame = bounds
        outlines.path = path
        CATransaction.commit()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit is FrameTab || hit is FrameGrip ? hit : nil
    }

    // MARK: Tab callbacks

    fileprivate func dragChanged(_ id: BlockID, translation: CGPoint) {
        drag = (id, CGPoint(x: translation.x / zoomScale, y: translation.y / zoomScale))
        layoutFrames()
    }

    fileprivate func dragEnded(_ id: BlockID) {
        guard let drag, drag.id == id else { return }
        self.drag = nil
        // Keep showing the new place until the note sends the moved frame back.
        if let index = frames.firstIndex(where: { $0.id == id }) {
            frames[index].rect.origin = Point(x: frames[index].rect.minX + drag.delta.x, y: frames[index].rect.minY + drag.delta.y)
        }
        layoutFrames()
        actions.move(id, drag.delta)
    }

    fileprivate func dragCancelled() {
        drag = nil
        layoutFrames()
    }

    fileprivate func resizeChanged(_ id: BlockID, translation: CGPoint) {
        guard let frame = frames.first(where: { $0.id == id }) else { return }
        let minimum = Self.minimumSize
        sizing = (id, CGSize(width: max(frame.rect.width + translation.x / zoomScale, minimum),
                             height: max(frame.rect.height + translation.y / zoomScale, minimum)))
        layoutFrames()
    }

    fileprivate func resizeEnded(_ id: BlockID) {
        guard let sizing, sizing.id == id else { return }
        self.sizing = nil
        if let index = frames.firstIndex(where: { $0.id == id }) {
            frames[index].rect.width = sizing.size.width
            frames[index].rect.height = sizing.size.height
        }
        layoutFrames()
        actions.resize(id, sizing.size)
    }

    fileprivate func resizeCancelled() {
        sizing = nil
        layoutFrames()
    }

    fileprivate func menu(for id: BlockID) -> UIMenu {
        UIMenu(children: [
            UIAction(title: String(localized: "프레임에 맞춰 보기"), image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { [weak self] _ in
                self?.actions.focus(id)
            },
            UIAction(title: String(localized: "이름 변경"), image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.actions.rename(id)
            },
            UIAction(title: String(localized: "프레임 삭제"), subtitle: String(localized: "안의 내용은 남습니다"),
                     image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.actions.delete(id)
            },
        ])
    }
}

/// A frame's title tab: drag to move, touch and hold for the menu.
private final class FrameTab: UIView, UIContextMenuInteractionDelegate {
    let id: BlockID
    weak var owner: FrameLayerView?
    private let label = UILabel()
    private static let padding = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)

    init(id: BlockID) {
        self.id = id
        super.init(frame: .zero)
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = String(localized: "끌어서 프레임을 옮깁니다. 길게 누르면 메뉴가 열립니다.")
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
        addInteraction(UIContextMenuInteraction(delegate: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func set(title: String, dark: Bool) {
        label.text = title
        accessibilityLabel = String(localized: "프레임 \(title)")
        label.textColor = dark ? .white : .black
        backgroundColor = (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.08)
    }

    func fittingSize(maxWidth: CGFloat) -> CGSize {
        let p = Self.padding
        let text = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        return CGSize(width: min(text.width + p.left + p.right, maxWidth), height: text.height + p.top + p.bottom)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.inset(by: Self.padding)
    }

    @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
        guard let owner else { return }
        switch recognizer.state {
        case .changed: owner.dragChanged(id, translation: recognizer.translation(in: owner))
        case .ended: owner.dragEnded(id)
        case .cancelled, .failed: owner.dragCancelled()
        default: break
        }
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let owner else { return nil }
        let id = id
        return UIContextMenuConfiguration(actionProvider: { [weak owner] _ in owner?.menu(for: id) })
    }
}

/// The handle on a frame's bottom-right corner: drag to resize.
private final class FrameGrip: UIView {
    static let side: CGFloat = 28
    let id: BlockID
    weak var owner: FrameLayerView?
    private let dot = CAShapeLayer()

    init(id: BlockID) {
        self.id = id
        super.init(frame: .zero)
        dot.path = UIBezierPath(ovalIn: CGRect(x: Self.side / 2 - 6, y: Self.side / 2 - 6, width: 12, height: 12)).cgPath
        dot.lineWidth = 1.5
        layer.addSublayer(dot)
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "프레임 크기 조절")
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func set(dark: Bool) {
        dot.fillColor = (dark ? UIColor.black : UIColor.white).cgColor
        dot.strokeColor = (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.5).cgColor
    }

    @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
        guard let owner else { return }
        switch recognizer.state {
        case .changed: owner.resizeChanged(id, translation: recognizer.translation(in: owner))
        case .ended: owner.resizeEnded(id)
        case .cancelled, .failed: owner.resizeCancelled()
        default: break
        }
    }
}
