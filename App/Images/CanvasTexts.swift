import OpenInkCore
import UIKit

/// A typed text box on the canvas, in canvas coordinates. Its height
/// follows the text.
struct CanvasText: Identifiable, Equatable, Sendable {
    let id: BlockID
    var text: String
    var origin: CGPoint
    var width: CGFloat
    var fontSize: CGFloat
    var style: TextBoxStyle? = nil

    var isCode: Bool { style == .code }

    static let defaultWidth: CGFloat = 420
    static let defaultFontSize: CGFloat = 22

    /// The box's font, `scale` times as large. A scaled font keeps the
    /// letter shapes and widths of the unscaled one (the system font changes
    /// them at 20 pt otherwise), so text wraps the same at any zoom and in
    /// exports drawn at 2×.
    nonisolated func font(scale: CGFloat = 1) -> UIFont {
        let size = isCode ? fontSize * 0.85 : fontSize
        let base = isCode ? UIFont.monospacedSystemFont(ofSize: size, weight: .regular) : UIFont.systemFont(ofSize: size)
        guard scale != 1 else { return base }
        let optical = UIFontDescriptor.AttributeName(rawValue: kCTFontOpticalSizeAttribute as String)
        return UIFont(descriptor: base.fontDescriptor.addingAttributes([optical: size]), size: size * scale)
    }

    /// Background behind code, readable on light and dark paper.
    nonisolated static let codeBackground = UIColor.gray.withAlphaComponent(0.14)

    /// Frame at 100% zoom, sized to the text (at least one line).
    nonisolated var frame: CGRect {
        let measured = (text.isEmpty ? " " : text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: [.font: font()], context: nil)
        return CGRect(origin: origin, size: CGSize(width: width, height: ceil(measured.height)))
    }

    /// Draws the text into the current UIKit context, whose origin is `region`'s corner.
    nonisolated func draw(in region: CGRect, scale: CGFloat, color: UIColor) {
        let rect = CGRect(x: (origin.x - region.minX) * scale, y: (origin.y - region.minY) * scale,
                          width: width * scale, height: frame.height * scale + 4)
        if isCode {
            Self.codeBackground.setFill()
            UIBezierPath(roundedRect: CGRect(x: rect.minX - 8 * scale, y: rect.minY - 6 * scale,
                                             width: rect.width + 16 * scale, height: frame.height * scale + 12 * scale),
                         cornerRadius: 6 * scale).fill()
        }
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin],
                                attributes: [.font: font(scale: scale), .foregroundColor: color], context: nil)
    }
}

/// Text boxes drawn behind the ink, following the canvas.
final class TextLayerView: UIView {
    private let content = UIView()
    private var labels: [BlockID: UILabel] = [:]
    private var backgrounds: [BlockID: UIView] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        content.layer.anchorPoint = .zero
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ texts: [CanvasText], editing: BlockID?, color: UIColor) {
        let ids = Set(texts.map(\.id))
        for (id, label) in labels where !ids.contains(id) {
            label.removeFromSuperview()
            labels[id] = nil
            backgrounds[id]?.removeFromSuperview()
            backgrounds[id] = nil
        }
        for text in texts {
            let label = labels[text.id] ?? {
                let label = UILabel()
                label.numberOfLines = 0
                // Wrap like the editor and exports (a label otherwise avoids a lone last word).
                label.lineBreakStrategy = []
                content.addSubview(label)
                labels[text.id] = label
                return label
            }()
            label.text = text.text
            label.font = text.font()
            label.textColor = color
            // Code sits on a tinted panel a little larger than the text (same as in exports).
            let panel = backgrounds[text.id] ?? {
                let panel = UIView()
                panel.backgroundColor = CanvasText.codeBackground
                panel.layer.cornerRadius = 6
                content.insertSubview(panel, at: 0)
                backgrounds[text.id] = panel
                return panel
            }()
            label.transform = .identity
            panel.transform = .identity
            previewBase[text.id] = nil
            panel.frame = text.frame.insetBy(dx: -8, dy: -6)
            panel.isHidden = !text.isCode || text.id == editing
            label.frame = text.frame
            label.isHidden = text.id == editing
        }
    }

    /// Where the dragged boxes sat before the lasso moved them.
    private var previewBase: [BlockID: [CGPoint]] = [:]

    /// Shows `ids` moved and scaled by `transform` (canvas points) while the
    /// lasso drags them; nil puts them back.
    func preview(_ ids: Set<BlockID>, transform: CGAffineTransform?) {
        let scale = transform.map { sqrt(abs($0.a * $0.d - $0.b * $0.c)) } ?? 1
        for id in ids {
            let views = [labels[id], backgrounds[id]].compactMap { $0 }
            let base = previewBase[id] ?? views.map(\.center)
            for (view, center) in zip(views, base) {
                view.center = transform.map { center.applying($0) } ?? center
                view.transform = transform == nil ? .identity : CGAffineTransform(scaleX: scale, y: scale)
            }
            previewBase[id] = transform == nil ? nil : base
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

/// The text box being edited: a text view in screen coordinates at the
/// current zoom, with a grip to move it.
final class TextEditingView: UIView, UITextViewDelegate {
    var onChange: ((BlockID, String) -> Void)?
    var onMove: ((BlockID, CGPoint) -> Void)?
    var onEnd: ((BlockID) -> Void)?
    /// The box moved or grew on screen.
    var onLayout: (() -> Void)?
    var onFontSize: ((BlockID, CGFloat) -> Void)?
    var onStyle: ((BlockID, TextBoxStyle?) -> Void)?

    static let fontSizes: [(name: String, size: CGFloat)] = [(String(localized: "작게"), 16), (String(localized: "보통"), 22), (String(localized: "크게"), 30), (String(localized: "제목"), 40)]

    private(set) var editing: CanvasText?
    private let textView = UITextView()
    private let grip = UIView()
    private let styleButton = UIButton(type: .system)
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private var dragStart: (origin: CGPoint, point: CGPoint)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        textView.backgroundColor = UIColor.tintColor.withAlphaComponent(0.06)
        textView.layer.borderColor = UIColor.tintColor.cgColor
        textView.layer.borderWidth = 1.5
        textView.layer.cornerRadius = 4
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.isScrollEnabled = false
        textView.delegate = self
        textView.isHidden = true
        addSubview(textView)

        grip.backgroundColor = .tintColor
        grip.layer.cornerRadius = 11
        grip.isHidden = true
        let icon = UIImageView(image: UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right",
                                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
        icon.tintColor = .white
        icon.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        icon.contentMode = .center
        grip.addSubview(icon)
        grip.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        addSubview(grip)

        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: "textformat.size", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero
        styleButton.configuration = configuration
        styleButton.accessibilityLabel = String(localized: "텍스트 상자 옵션")
        styleButton.showsMenuAsPrimaryAction = true
        styleButton.isHidden = true
        addSubview(styleButton)
    }

    private func updateMenu() {
        guard let editing else { return }
        let sizes = Self.fontSizes.map { option in
            UIAction(title: option.name, state: editing.fontSize == option.size ? .on : .off) { [weak self] _ in
                self?.setFontSize(option.size)
            }
        }
        let code = UIAction(title: String(localized: "코드"), image: UIImage(systemName: "chevron.left.forwardslash.chevron.right"),
                            state: editing.isCode ? .on : .off) { [weak self] _ in
            self?.setStyle(editing.isCode ? nil : .code)
        }
        styleButton.menu = UIMenu(children: [
            UIMenu(title: String(localized: "글자 크기"), options: .displayInline, children: sizes),
            UIMenu(options: .displayInline, children: [code]),
            UIAction(title: String(localized: "상자 삭제"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.deleteBox()
            },
        ])
    }

    private func setFontSize(_ size: CGFloat) {
        guard let id = editing?.id else { return }
        editing?.fontSize = size
        layout()
        updateMenu()
        onFontSize?(id, size)
        onLayout?()
    }

    private func setStyle(_ style: TextBoxStyle?) {
        guard let id = editing?.id else { return }
        editing?.style = style
        applyStyle()
        layout()
        updateMenu()
        onStyle?(id, style)
        onLayout?()
    }

    /// Code boxes edit on their tinted background, without autocorrection.
    private func applyStyle() {
        let code = editing?.isCode ?? false
        textView.backgroundColor = code ? CanvasText.codeBackground : .clear
        textView.autocorrectionType = code ? .no : .default
        textView.autocapitalizationType = code ? .none : .sentences
        textView.smartQuotesType = code ? .no : .default
        textView.smartDashesType = code ? .no : .default
    }

    /// An emptied box is removed when editing ends.
    private func deleteBox() {
        guard let id = editing?.id else { return }
        textView.text = ""
        onChange?(id, "")
        endEditing()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func edit(_ text: CanvasText?, color: UIColor) {
        let started = text?.id != editing?.id
        editing = text
        textView.isHidden = text == nil
        grip.isHidden = text == nil
        styleButton.isHidden = text == nil
        guard let text else {
            textView.resignFirstResponder()
            return
        }
        if started || textView.text != text.text { textView.text = text.text }
        textView.textColor = color
        applyStyle()
        layout()
        updateMenu()
        if started {
            DispatchQueue.main.async {
                self.textView.becomeFirstResponder()
                self.onLayout?()
            }
        }
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        layout()
    }

    private func layout() {
        guard let editing else { return }
        textView.font = editing.font(scale: zoomScale)
        let width = editing.width * zoomScale
        let height = max(textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height,
                         editing.fontSize * zoomScale * 1.3)
        textView.frame = CGRect(x: editing.origin.x * zoomScale - contentOffset.x, y: editing.origin.y * zoomScale - contentOffset.y,
                                width: width, height: height)
        grip.frame = CGRect(x: textView.frame.minX - 11, y: textView.frame.minY - 26, width: 22, height: 22)
        styleButton.frame = CGRect(x: grip.frame.maxX + 8, y: grip.frame.minY, width: 22, height: 22)
    }

    /// The box being edited, in screen coordinates.
    var editingFrame: CGRect? { editing == nil ? nil : textView.frame }

    /// Only the text view and grip take touches.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard editing != nil else { return nil }
        if styleButton.frame.insetBy(dx: -8, dy: -8).contains(point) { return styleButton }
        if grip.frame.insetBy(dx: -10, dy: -10).contains(point) { return grip }
        return textView.frame.contains(point) ? textView.hitTest(convert(point, to: textView), with: event) : nil
    }

    func contains(screenPoint point: CGPoint) -> Bool {
        editing != nil && (textView.frame.contains(point) || grip.frame.insetBy(dx: -10, dy: -10).contains(point)
                           || styleButton.frame.insetBy(dx: -8, dy: -8).contains(point))
    }

    func endEditing() {
        guard let id = editing?.id else { return }
        textView.resignFirstResponder()
        onEnd?(id)
    }

    func textViewDidChange(_ textView: UITextView) {
        guard let id = editing?.id else { return }
        editing?.text = textView.text
        layout()
        onChange?(id, textView.text)
        onLayout?()
    }

    @objc private func drag(_ recognizer: UIPanGestureRecognizer) {
        guard let editing else { return }
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            dragStart = (editing.origin, point)
        case .changed:
            guard let start = dragStart else { return }
            let origin = CGPoint(x: start.origin.x + (point.x - start.point.x) / zoomScale,
                                 y: start.origin.y + (point.y - start.point.y) / zoomScale)
            self.editing?.origin = origin
            layout()
            onMove?(editing.id, origin)
        default:
            dragStart = nil
        }
    }
}
