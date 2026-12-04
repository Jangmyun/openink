import SwiftUI
import UIKit

/// Popover for one color slot: the system color picker (grid, spectrum,
/// sliders, eyedropper), with recently drawn colors along the bottom.
struct ColorEditorView: View {
    let hex: String
    let recent: [String]
    let displayColor: (String) -> UIColor
    let canDelete: Bool
    let onChange: (String) -> Void
    let onDelete: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SystemColorPicker(hex: hex, onChange: onChange, onFinish: onDone)
                .fixedSize()

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("최근 사용한 색")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                if recent.isEmpty {
                    Text("필기한 색이 여기에 표시됩니다")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .frame(height: 30)
                } else {
                    HStack(spacing: 6) {
                        ForEach(recent, id: \.self) { color in
                            Button { onChange(color) } label: {
                                Circle()
                                    .fill(Color(uiColor: displayColor(color)))
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().strokeBorder(.separator, lineWidth: 0.5))
                                    .padding(2)
                                    .overlay {
                                        if color == hex { Circle().strokeBorder(Color.accentColor, lineWidth: 2) }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("최근 색 \(color)")
                        }
                    }
                }

                if canDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label("이 색 삭제", systemImage: "trash")
                            .font(.subheadline)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize()
    }
}

/// `UIColorPickerViewController` embedded in SwiftUI, reporting colors as hex.
private struct SystemColorPicker: UIViewControllerRepresentable {
    let hex: String
    let onChange: (String) -> Void
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(hexRGBA: hex) ?? .black
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {
        context.coordinator.parent = self
        // Follow outside changes (a recent color tapped), not our own echoes.
        if picker.selectedColor.hexRGBA != hex {
            picker.selectedColor = UIColor(hexRGBA: hex) ?? .black
        }
    }

    /// Use the picker's own preferred size so its tabs and grid are not clipped.
    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController picker: UIColorPickerViewController, context: Context) -> CGSize? {
        let preferred = picker.preferredContentSize
        return preferred.width > 0 ? preferred : CGSize(width: 390, height: 460)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var parent: SystemColorPicker
        init(parent: SystemColorPicker) { self.parent = parent }

        func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            let hex = color.hexRGBA
            if hex != parent.hex { parent.onChange(hex) }
        }

        func colorPickerViewControllerDidFinish(_ picker: UIColorPickerViewController) {
            parent.onFinish()
        }
    }
}
