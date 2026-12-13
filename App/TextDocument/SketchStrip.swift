import OpenInkCore
import PencilKit
import UIKit

/// A sketch strip in a text document (0033 spike): a text attachment, alone in
/// its paragraph, that reserves a full-width area of the sketch's height. The
/// editor lays a PencilKit canvas over that area (`DocumentTextView.Coordinator.layoutSketches`);
/// the attachment view providers of TextKit 2 were made but never loaded their view
/// in a `UITextView` on iPadOS 26. The ink is stored in points relative to the
/// strip's top-left corner.
final class SketchAttachment: NSTextAttachment {
    let blockID: BlockID
    var sketch: SketchContent
    /// Called on the main thread after the ink changed.
    var onChange: (@MainActor (SketchAttachment) -> Void)?
    /// The canvas, once the editor showed the strip.
    var canvas: PKCanvasView?
    private var canvasDelegate: SketchCanvasDelegate?

    init(blockID: BlockID, sketch: SketchContent) {
        self.blockID = blockID
        self.sketch = sketch
        super.init(data: nil, ofType: nil)
        // Nothing drawn by TextKit: the canvas covers the area.
        image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
    }

    /// Copy and paste archive attachments; a strip isn't rebuilt from an archive
    /// (pasting text that held one leaves the strip out, the original stays).
    required init?(coder: NSCoder) {
        return nil
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: NSTextLocation, textContainer: NSTextContainer?,
                                   proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        CGRect(x: 0, y: 0, width: max(proposedLineFragment.width - 2, 100), height: sketch.height)
    }

    /// The strip's canvas, made on first use.
    @MainActor
    func canvasView() -> PKCanvasView {
        if let canvas { return canvas }
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .pencilOnly          // fingers scroll the text
        canvas.isScrollEnabled = false
        canvas.backgroundColor = .secondarySystemBackground
        canvas.layer.cornerRadius = 8
        canvas.clipsToBounds = true
        canvas.tool = PKInkingTool(.pen, color: .label, width: 3)
        canvas.drawing = PKDrawing(sketch.ink)
        let delegate = SketchCanvasDelegate(attachment: self)
        canvas.delegate = delegate
        canvasDelegate = delegate
        self.canvas = canvas
        return canvas
    }

    /// The width exports draw the strip at: the editor's reference width, or wider
    /// when ink reaches past it, so nothing is cut off.
    var exportWidth: CGFloat {
        let inkEdge = sketch.ink.bounds.map { CGFloat($0.origin.x + $0.width) + 8 } ?? 0
        return max(768, inkEdge)   // DocumentRender.sketchReferenceWidth
    }

    /// The strip drawn as an image `width` points wide (exports, thumbnails).
    func image(width: CGFloat) -> UIImage {
        let size = CGSize(width: width, height: sketch.height)
        let ink = PKDrawing(sketch.ink)
        var picture = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            let strokes = ink.image(from: CGRect(origin: .zero, size: size), scale: 2)
            picture = UIGraphicsImageRenderer(size: size).image { _ in
                UIColor(white: 0.96, alpha: 1).setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8).fill()
                strokes.draw(at: .zero)
            }
        }
        return picture
    }
}

/// Copies the canvas's ink into the attachment and tells the editor.
@MainActor
final class SketchCanvasDelegate: NSObject, PKCanvasViewDelegate {
    weak var attachment: SketchAttachment?

    init(attachment: SketchAttachment) {
        self.attachment = attachment
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard let attachment else { return }
        let ink = InkContent(canvasView.drawing)
        guard ink.strokes != attachment.sketch.ink.strokes else { return }
        attachment.sketch.ink = ink
        attachment.onChange?(attachment)
    }
}

extension DocumentTextView.Coordinator {
    /// Puts each sketch strip's canvas over the area its attachment reserves, and
    /// removes canvases whose strip is gone.
    func layoutSketches() {
        guard let textView, let layoutManager = textView.textLayoutManager,
              let content = layoutManager.textContentManager else { return }
        let storage = textView.textStorage
        var shown: Set<ObjectIdentifier> = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let strip = value as? SketchAttachment,
                  let location = content.location(content.documentRange.location, offsetBy: range.location),
                  let end = content.location(location, offsetBy: 1),
                  let textRange = NSTextRange(location: location, end: end) else { return }
            layoutManager.ensureLayout(for: textRange)
            guard let fragment = layoutManager.textLayoutFragment(for: location) else { return }
            var frame = fragment.frameForTextAttachment(at: location)
            guard !frame.isEmpty else { return }
            frame.origin.x += fragment.layoutFragmentFrame.minX + textView.textContainerInset.left
            frame.origin.y += fragment.layoutFragmentFrame.minY + textView.textContainerInset.top
            let canvas = strip.canvasView()
            if canvas.superview !== textView { textView.addSubview(canvas) }
            if canvas.frame != frame { canvas.frame = frame }
            shown.insert(ObjectIdentifier(canvas))
        }
        for view in textView.subviews where view is PKCanvasView && !shown.contains(ObjectIdentifier(view)) {
            view.removeFromSuperview()
        }
    }
}
