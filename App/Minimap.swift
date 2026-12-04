import OpenInkCore
import PencilKit
import SwiftUI

/// What the minimap shows: a small picture of all the ink and the part of
/// the canvas on screen. Kept apart from the document so scrolling only
/// redraws the minimap.
@Observable @MainActor
final class MinimapModel {
    /// Canvas area the picture covers.
    private(set) var area: CGRect = .zero
    private(set) var image: UIImage?
    /// Visible part of the canvas, in canvas points.
    var viewport: CGRect = .zero

    @ObservationIgnored private var pending: Task<Void, Never>?

    /// Re-renders shortly after the ink stops changing.
    func inkChanged(_ drawing: PKDrawing, style: UIUserInterfaceStyle) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let rendered = await Task.detached(priority: .utility) { () -> (CGRect, UIImage)? in
                guard !drawing.strokes.isEmpty else { return nil }
                let area = drawing.bounds.insetBy(dx: -200, dy: -200)
                let scale = 220 / max(area.width, area.height)
                var image = UIImage()
                UITraitCollection(userInterfaceStyle: style).performAsCurrent {
                    image = drawing.image(from: area, scale: scale * 2)
                }
                return (area, image)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.area = rendered?.0 ?? .zero
            self.image = rendered?.1
        }
    }
}

struct MinimapView: View {
    let model: MinimapModel
    let paper: PaperStyle
    let onJump: (CGPoint) -> Void

    private let side: CGFloat = 170

    var body: some View {
        // The whole area, plus the viewport so it never falls off the map.
        let area = model.area.isEmpty ? model.viewport : model.area.union(model.viewport)
        let scale = side / max(area.width, area.height, 1)
        let size = CGSize(width: area.width * scale, height: area.height * scale)
        ZStack(alignment: .topLeading) {
            Color(uiColor: paper.uiColor)
            if let image = model.image {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: model.area.width * scale, height: model.area.height * scale)
                    .offset(x: (model.area.minX - area.minX) * scale, y: (model.area.minY - area.minY) * scale)
            }
            Rectangle()
                .strokeBorder(Color.accentColor, lineWidth: 1.5)
                .background(Color.accentColor.opacity(0.12))
                .frame(width: max(model.viewport.width * scale, 6), height: max(model.viewport.height * scale, 6))
                .offset(x: (model.viewport.minX - area.minX) * scale, y: (model.viewport.minY - area.minY) * scale)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        .contentShape(.rect)
        .onTapGesture { location in
            onJump(CGPoint(x: area.minX + location.x / scale, y: area.minY + location.y / scale))
        }
        .accessibilityLabel("미니맵")
        .accessibilityHint("탭한 곳으로 이동합니다")
    }
}
