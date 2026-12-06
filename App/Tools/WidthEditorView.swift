import SwiftUI

/// Popover for one width slot: a slider (finer at the thin end), a preview
/// of the line in the ink's color, and delete.
struct WidthEditorView: View {
    let width: CGFloat
    let range: ClosedRange<CGFloat>
    let color: Color
    let highlighter: Bool
    /// The preview sits on the note's paper color.
    let darkPaper: Bool
    let canDelete: Bool
    let onChange: (CGFloat) -> Void
    let onDelete: () -> Void
    let onDone: () -> Void

    @State private var value: Double = 0

    /// Slider position 0…1 ⇄ width, on a log scale.
    private func width(at position: Double) -> CGFloat {
        let low = log(Double(range.lowerBound)), high = log(Double(range.upperBound))
        return CGFloat(exp(low + (high - low) * position))
    }

    private func position(of width: CGFloat) -> Double {
        let low = log(Double(range.lowerBound)), high = log(Double(range.upperBound))
        return (log(Double(min(max(width, range.lowerBound), range.upperBound))) - low) / max(high - low, 0.0001)
    }

    var body: some View {
        let current = width(at: value)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("두께")
                    .font(.headline)
                Spacer()
                Text(String(format: "%.1f pt", current))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Capsule()
                .fill(color.opacity(highlighter ? 0.6 : 1))
                .frame(width: 180, height: min(max(current, 1), 40))
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color(white: darkPaper ? 0.12 : 0.97), in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            Slider(value: $value, in: 0...1) {
                Text("두께")
            } minimumValueLabel: {
                Image(systemName: "circle.fill").font(.system(size: 5))
            } maximumValueLabel: {
                Image(systemName: "circle.fill").font(.system(size: 14))
            }
            .onChange(of: value) { _, newValue in onChange(width(at: newValue)) }
            HStack {
                if canDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label("이 두께 삭제", systemImage: "trash")
                            .font(.subheadline)
                    }
                }
                Spacer()
                Button("완료", action: onDone)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(16)
        .frame(width: 260)
        .onAppear { value = position(of: width) }
    }
}
