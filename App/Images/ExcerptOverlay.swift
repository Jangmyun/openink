import SwiftUI

/// Drag a rectangle over the note to excerpt it (or to place a frame). The rectangle is reported
/// in the overlay's coordinates when the drag ends.
struct ExcerptOverlay: View {
    var prompt: LocalizedStringKey = "발췌할 영역을 끌어서 고르세요"
    var symbol = "crop"
    let onExcerpt: (CGRect) -> Void
    let onCancel: () -> Void
    @State private var start: CGPoint?
    @State private var current: CGPoint?

    private var rect: CGRect? {
        guard let start, let current else { return nil }
        return CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(current.x - start.x), height: abs(current.y - start.y))
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Dim everything except the selection.
            Color.black.opacity(0.25)
                .mask {
                    Rectangle()
                        .overlay {
                            if let rect {
                                Rectangle().frame(width: rect.width, height: rect.height)
                                    .position(x: rect.midX, y: rect.midY)
                                    .blendMode(.destinationOut)
                            }
                        }
                        .compositingGroup()
                }
            if let rect {
                Rectangle()
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
            }
            HStack(spacing: 12) {
                Label(prompt, systemImage: symbol)
                    .font(.subheadline.weight(.semibold))
                Button("취소", action: onCancel)
                    .buttonStyle(.bordered)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: .capsule)
            .padding(.top, 12)
        }
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    start = value.startLocation
                    current = value.location
                }
                .onEnded { _ in
                    if let rect, rect.width > 12, rect.height > 12 { onExcerpt(rect) }
                    start = nil
                    current = nil
                }
        )
    }
}
