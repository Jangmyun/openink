import OpenInkCore
import SwiftUI
import UIKit

/// Draws a stamp (decision 0024): its emoji filling the square.
enum StampDrawing {
    nonisolated static func draw(_ stamp: StampContent, in context: CGContext) {
        let side = CGFloat(stamp.size)
        UIGraphicsPushContext(context)
        // Emoji glyphs are about 1.2× their point size tall; fit them in the square.
        let font = UIFont.systemFont(ofSize: side * 0.8)
        let text = stamp.symbol as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let measured = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: (side - measured.width) / 2, y: (side - measured.height) / 2), withAttributes: attributes)
        UIGraphicsPopContext()
    }
}

extension CanvasItem {
    /// Draws a stamp item into a UIKit-style context whose origin is `region`'s
    /// corner. Stamps sit above the ink, so they're drawn apart from other items.
    nonisolated func drawStamp(in region: CGRect, scale: CGFloat, context: CGContext) {
        guard case .stamp(let stamp) = content, frame.intersects(region) else { return }
        context.saveGState()
        context.translateBy(x: (frame.minX - region.minX) * scale, y: (frame.minY - region.minY) * scale)
        context.scaleBy(x: scale, y: scale)
        StampDrawing.draw(stamp, in: context)
        context.restoreGState()
    }
}

/// The stamp tool's choices in the tool bar: a stamp per button, then sizes.
struct StampPicker: View {
    let selected: String
    let size: Double
    let vertical: Bool
    let onSymbol: (String) -> Void
    let onSize: (Double) -> Void

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(StampContent.symbols, id: \.self) { symbol in
                Button { onSymbol(symbol) } label: {
                    Text(symbol)
                        .font(.system(size: 20))
                        .frame(width: 34, height: 34)
                        .contentShape(.rect)
                        .background(symbol == selected ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(symbol)
                .accessibilityAddTraits(symbol == selected ? .isSelected : [])
            }
            Divider().frame(width: vertical ? 24 : nil, height: vertical ? nil : 24)
            ForEach(Array(StampContent.sizes.enumerated()), id: \.offset) { index, side in
                Button { onSize(side) } label: {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: 6 + CGFloat(index) * 4, height: 6 + CGFloat(index) * 4)
                        .frame(width: 30, height: 34)
                        .contentShape(.rect)
                        .background(side == size ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel([String(localized: "작게"), String(localized: "보통"), String(localized: "크게")][index])
                .accessibilityAddTraits(side == size ? .isSelected : [])
            }
        }
    }
}

/// Changes or deletes a stamp tapped with another tool.
struct StampEditorView: View {
    @State var stamp: StampContent
    let onDone: (StampContent) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(56)), count: 4), spacing: 12) {
                    ForEach(StampContent.symbols, id: \.self) { symbol in
                        Button { stamp.symbol = symbol } label: {
                            Text(symbol)
                                .font(.system(size: 32))
                                .frame(width: 56, height: 56)
                                .background(stamp.symbol == symbol ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),
                                            in: .rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(stamp.symbol == symbol ? .isSelected : [])
                    }
                }
                Picker("크기", selection: $stamp.size) {
                    Text("작게").tag(StampContent.sizes[0])
                    Text("보통").tag(StampContent.sizes[1])
                    Text("크게").tag(StampContent.sizes[2])
                    if !StampContent.sizes.contains(stamp.size) {
                        Text("직접 지정").tag(stamp.size)
                    }
                }
                .pickerStyle(.segmented)
                Spacer()
                Button("스탬프 삭제", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            }
            .padding()
            .navigationTitle("스탬프")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onDone(stamp)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
