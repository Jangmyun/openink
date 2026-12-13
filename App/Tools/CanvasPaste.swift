import UIKit

/// What pasting on the canvas adds to the note (ink copied in OpenInk is
/// pasted by the lasso controller itself).
enum CanvasPasteContent {
    case image(UIImage)
    case text(String)
}

/// Paste on the canvas: the edit menu shown by touching and holding an empty
/// spot, and ⌘V on a hardware keyboard.
///
/// It goes through the standard `paste(_:)` action, so iPadOS treats it as a
/// paste the user asked for (no "Allow Paste" prompt), and the menu's Paste
/// item is the system's own. Showing the menu only asks whether the pasteboard
/// has something (`hasImages`, `hasStrings`, …), which reads nothing; the
/// content is read when Paste is chosen. The view takes no touches.
final class CanvasPasteView: UIView {
    /// Where pasted content comes from (a private pasteboard in debug checks).
    var pasteboard: UIPasteboard = .general
    /// Pastes at a point (canvas points), or the middle of the screen when nil.
    var onPaste: ((CGPoint?) -> Void)?

    /// The spot the menu was shown for (canvas points).
    private var menuPoint: CGPoint?
    /// When the menu went away: a Paste right after it still goes to its spot.
    private var menuDismissed: CFTimeInterval?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        let menu = UIEditMenuInteraction(delegate: self)
        addInteraction(menu)
        menuInteraction = menu
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private weak var menuInteraction: UIEditMenuInteraction?

    /// Whether the pasteboard holds something the canvas can paste. Reads nothing.
    var canPaste: Bool {
        LassoController.canPaste(from: pasteboard) || pasteboard.hasImages || pasteboard.hasStrings || pasteboard.hasURLs
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // First responder so ⌘V reaches the canvas; a text box being typed in takes it over.
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.becomeFirstResponder()
            }
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        action == #selector(UIResponderStandardEditActions.paste(_:)) ? canPaste : false
    }

    override func paste(_ sender: Any?) {
        let recent = menuDismissed.map { CACurrentMediaTime() - $0 < 1 } ?? true
        let point = recent ? menuPoint : nil
        menuPoint = nil
        onPaste?(point)
    }

    /// Shows the edit menu with Paste at `screenPoint` (in this view), pasting
    /// at `canvasPoint`. Nothing shows when there's nothing to paste.
    @discardableResult
    func showMenu(at screenPoint: CGPoint, canvasPoint: CGPoint) -> Bool {
        guard canPaste, let menuInteraction else { return false }
        menuPoint = canvasPoint
        menuDismissed = nil
        becomeFirstResponder()
        menuInteraction.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: screenPoint))
        return true
    }

    func dismissMenu() {
        menuInteraction?.dismissMenu()
    }

    #if DEBUG
    /// Titles of the last menu's items, for the debug check.
    private(set) var debugMenuTitles: [String] = []
    #endif
}

extension CanvasPasteView: @preconcurrency UIEditMenuInteractionDelegate {
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        // Only Paste: the system's item when it offers one (titled in the system's language).
        var children = Self.pasteCommands(in: suggestedActions)
        #if DEBUG
        let fromSystem = !children.isEmpty
        #endif
        if children.isEmpty {
            children = [UICommand(title: String(localized: "붙여넣기"), image: UIImage(systemName: "doc.on.clipboard"),
                                  action: #selector(paste(_:)))]
        }
        #if DEBUG
        debugMenuTitles = children.compactMap { ($0 as? UICommand).map { "\(fromSystem ? "system" : "own"): \($0.title)" } }
        #endif
        return UIMenu(children: children)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration,
                             animator: any UIEditMenuInteractionAnimating) {
        menuDismissed = CACurrentMediaTime()
    }

    private static func pasteCommands(in elements: [UIMenuElement]) -> [UIMenuElement] {
        elements.flatMap { element -> [UIMenuElement] in
            if let command = element as? UICommand, command.action == #selector(UIResponderStandardEditActions.paste(_:)) {
                return [command]
            }
            if let menu = element as? UIMenu { return pasteCommands(in: menu.children) }
            return []
        }
    }
}
