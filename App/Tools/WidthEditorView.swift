import SwiftUI

/// Popover for one width slot: a slider (finer at the thin end) or a typed
/// number, both in 0.1 pt steps, a preview of the line in the ink's color,
/// and delete.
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

    @State private var current: CGFloat = 1
    @State private var position: Double = 0
    @State private var text = ""
    @FocusState private var typing: Bool
    @State private var selection: TextSelection?

    /// Slider position 0…1 ⇄ width, on a log scale.
    private func width(at position: Double) -> CGFloat {
        let low = log(Double(range.lowerBound)), high = log(Double(range.upperBound))
        return CGFloat(exp(low + (high - low) * position))
    }

    private func position(of width: CGFloat) -> Double {
        let low = log(Double(range.lowerBound)), high = log(Double(range.upperBound))
        return (log(Double(min(max(width, range.lowerBound), range.upperBound))) - low) / max(high - low, 0.0001)
    }

    /// In range, to 0.1 pt.
    private func clean(_ width: CGFloat) -> CGFloat {
        let rounded = (width * 10).rounded() / 10
        return min(max(rounded, (range.lowerBound * 10).rounded(.up) / 10), range.upperBound)
    }

    private func set(_ width: CGFloat, fromSlider: Bool) {
        let width = clean(width)
        if !fromSlider { position = position(of: width) }
        if !typing { text = String(format: "%.1f", width) }
        guard width != current else { return }
        current = width
        onChange(width)
    }

    /// Applies what was typed ("2.4" or "2,4"); anything else puts the current width back.
    private func commitText() {
        if let typed = Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) {
            set(CGFloat(typed), fromSlider: false)
        }
        text = String(format: "%.1f", current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Text("두께")
                    .font(.headline)
                Spacer()
                TextField("두께", text: $text, selection: $selection)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit())
                    .frame(width: 64)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.quaternary, in: .rect(cornerRadius: 8))
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit(commitText)
                    .onChange(of: typing) { _, focused in
                        if focused {
                            // The cursor goes after the number, where deleting starts (after the
                            // tap has placed it, so it isn't moved back).
                            DispatchQueue.main.async { selection = TextSelection(insertionPoint: text.endIndex) }
                        } else {
                            commitText()
                        }
                    }
                Text("pt")
                    .foregroundStyle(.secondary)
            }
            // Drawn as a real anti-aliased stroke, so 0.1 pt steps show as they do in ink.
            Canvas { context, size in
                var path = Path()
                let mid = size.height / 2
                path.move(to: CGPoint(x: 20, y: mid + 6))
                path.addCurve(to: CGPoint(x: size.width - 20, y: mid - 6),
                              control1: CGPoint(x: size.width * 0.4, y: mid - 18),
                              control2: CGPoint(x: size.width * 0.6, y: mid + 18))
                context.stroke(path, with: .color(color.opacity(highlighter ? 0.6 : 1)),
                               style: StrokeStyle(lineWidth: current, lineCap: highlighter ? .butt : .round))
            }
            .frame(height: max(56, current + 24))
            .background(Color(white: darkPaper ? 0.12 : 0.97), in: .rect(cornerRadius: 10))
            .accessibilityHidden(true)
            Slider(value: $position, in: 0...1) {
                Text("두께")
            } minimumValueLabel: {
                Image(systemName: "circle.fill").font(.system(size: 5))
            } maximumValueLabel: {
                Image(systemName: "circle.fill").font(.system(size: 14))
            }
            .onChange(of: position) { _, newValue in set(width(at: newValue), fromSlider: true) }
            HStack {
                if canDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label("이 두께 삭제", systemImage: "trash")
                            .font(.subheadline)
                    }
                }
                Spacer()
                Button("완료") {
                    if typing { commitText() }
                    onDone()
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(16)
        .frame(width: 280)
        .onAppear {
            current = clean(width)
            position = position(of: current)
            text = String(format: "%.1f", current)
        }
    }
}
