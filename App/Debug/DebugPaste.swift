#if DEBUG
import PencilKit
import UIKit

extension InfiniteCanvasView.Coordinator {
    /// `-debugUI pasteClipboard`: puts a picture, then text, then OpenInk ink on a
    /// private pasteboard (the user's clipboard is never touched), opens the
    /// touch-and-hold paste menu at a spot and pastes through it, checks each
    /// lands centered on that spot, and that one undo removes it. Logs
    /// `[OpenInk] paste PASS/FAIL …`. Runs only with `-sampleLibrary`.
    func debugPaste() {
        guard DebugLaunch.sampleLibrary else {
            print("[OpenInk] paste FAIL: needs -sampleLibrary")
            return
        }
        guard let container, let pasteboard = UIPasteboard(name: UIPasteboard.Name("io.github.jangmyun.openink.debug-paste"), create: true) else {
            print("[OpenInk] paste FAIL: no canvas or pasteboard")
            return
        }
        let canvas = container.canvas
        let pasteView = container.pasteView
        pasteView.pasteboard = pasteboard
        pasteboard.items = []
        let center = canvas.visibleCenter

        /// Opens the menu over `point` (canvas points) and chooses Paste.
        func pasteThroughMenu(at point: CGPoint) async -> (shown: Bool, titles: [String]) {
            let screen = CGPoint(x: point.x * canvas.zoomScale - canvas.contentOffset.x,
                                 y: point.y * canvas.zoomScale - canvas.contentOffset.y)
            let shown = pasteView.showMenu(at: container.convert(screen, to: pasteView), canvasPoint: point)
            try? await Task.sleep(for: .milliseconds(700))
            let titles = pasteView.debugMenuTitles
            pasteView.dismissMenu()
            try? await Task.sleep(for: .milliseconds(200))
            pasteView.paste(nil)
            try? await Task.sleep(for: .milliseconds(700))
            return (shown, titles)
        }

        func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 2 }

        /// Whether touch and hold at `point` (canvas points) would offer the menu.
        func offers(at point: CGPoint) -> Bool {
            let screen = CGPoint(x: point.x * canvas.zoomScale - canvas.contentOffset.x,
                                 y: point.y * canvas.zoomScale - canvas.contentOffset.y)
            return offersPasteMenu(at: screen, location: point, in: container)
        }

        Task { @MainActor in
            var results: [String] = []
            var ok = true

            // A picture.
            let imagePoint = CGPoint(x: center.x - 200, y: center.y - 120)
            pasteboard.image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { context in
                UIColor.systemOrange.setFill(); context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
            }
            let emptySpot = offers(at: imagePoint)
            if !emptySpot {
                let screen = CGPoint(x: imagePoint.x * canvas.zoomScale - canvas.contentOffset.x,
                                     y: imagePoint.y * canvas.zoomScale - canvas.contentOffset.y)
                let hit = container.hitTest(screen, with: nil)
                print("[OpenInk] paste debug: policy \(canvas.drawingPolicy.rawValue) tool \(tools.current) hit \(hit.map { String(describing: type(of: $0)) } ?? "nil") canvasChild \(hit?.isDescendant(of: canvas) ?? false) screen \(screen)")
            }
            let imagesBefore = images.count
            let (imageShown, titles) = await pasteThroughMenu(at: imagePoint)
            let pasted = images.count == imagesBefore + 1 ? images.last : nil
            let imageAt = pasted.map { near(CGPoint(x: $0.frame.midX, y: $0.frame.midY), imagePoint) } ?? false
            canvas.undoManager?.undo()
            try? await Task.sleep(for: .milliseconds(600))
            let imageUndone = images.count == imagesBefore
            let imageOK = emptySpot && imageShown && pasted != nil && imageAt && imageUndone
            ok = ok && imageOK
            results.append("image \(imageOK ? "ok" : "bad") (empty spot offers menu \(emptySpot), menu \(imageShown) \(titles), added \(pasted != nil), at point \(imageAt), undo removes \(imageUndone))")

            // Text.
            let textPoint = CGPoint(x: center.x + 150, y: center.y + 100)
            let string = "Universal Clipboard 붙여넣기"
            pasteboard.string = string
            let textsBefore = texts.count
            let (textShown, _) = await pasteThroughMenu(at: textPoint)
            let text = texts.first { $0.text == string }
            let textAt = text.map { near(CGPoint(x: $0.frame.midX, y: $0.frame.midY), textPoint) } ?? false
            let notOnText = !offers(at: textPoint)
            canvas.undoManager?.undo()
            try? await Task.sleep(for: .milliseconds(600))
            let textUndone = texts.count == textsBefore && !texts.contains { $0.text == string }
            let textOK = textShown && text != nil && textAt && textUndone && notOnText
            ok = ok && textOK
            results.append("text \(textOK ? "ok" : "bad") (menu \(textShown), added \(text != nil), at point \(textAt), no menu on it \(notOnText), undo removes \(textUndone))")

            // Ink copied in OpenInk.
            let inkPoint = CGPoint(x: center.x, y: center.y + 250)
            let ink = PKInkingTool(.pen, color: .systemBlue, width: 4)
            let points = (0..<20).map { i in
                PKStrokePoint(location: CGPoint(x: Double(i) * 10, y: sin(Double(i) / 3) * 30), timeOffset: Double(i) * 0.01,
                              size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            let stroke = PKStroke(ink: PKInk(.pen, color: ink.color), path: PKStrokePath(controlPoints: points, creationDate: Date()))
            pasteboard.items = [[LassoController.inkType: PKDrawing(strokes: [stroke]).dataRepresentation()]]
            let strokesBefore = canvas.drawing.strokes.count
            let (inkShown, _) = await pasteThroughMenu(at: inkPoint)
            let added = canvas.drawing.strokes.count - strokesBefore
            let inkBounds = canvas.drawing.strokes.dropFirst(strokesBefore).map(\.renderBounds).reduce(CGRect.null) { $0.union($1) }
            let inkAt = added == 1 && hypot(inkBounds.midX - inkPoint.x, inkBounds.midY - inkPoint.y) < 6
            lasso.clear()
            canvas.undoManager?.undo()
            try? await Task.sleep(for: .milliseconds(600))
            let inkUndone = canvas.drawing.strokes.count == strokesBefore
            let inkOK = inkShown && added == 1 && inkAt && inkUndone
            ok = ok && inkOK
            results.append("ink \(inkOK ? "ok" : "bad") (menu \(inkShown), added \(added), at point \(inkAt), undo removes \(inkUndone))")

            // Nothing to paste: no menu.
            pasteboard.items = []
            let emptyShown = pasteView.showMenu(at: CGPoint(x: 100, y: 100), canvasPoint: center)
            ok = ok && !emptyShown
            results.append("empty pasteboard shows no menu \(!emptyShown)")

            UIPasteboard.remove(withName: pasteboard.name)
            pasteView.pasteboard = .general
            print("[OpenInk] paste \(ok ? "PASS" : "FAIL"): " + results.joined(separator: "; "))
        }
    }
}
#endif
