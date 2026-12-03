import OpenInkCore
import PencilKit
import SwiftUI

/// The drawing tool bar under the navigation bar: undo/redo, tools, and the
/// selected tool's options.
struct ToolBarView: View {
    @Bindable var tools: ToolController
    /// Swatches are shown as the ink will look on this paper.
    var paper: PaperStyle

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                iconButton("실행 취소", "arrow.uturn.backward", enabled: tools.canUndo) { tools.undo() }
                iconButton("다시 실행", "arrow.uturn.forward", enabled: tools.canRedo) { tools.redo() }
            }

            separator

            HStack(spacing: 4) {
                ForEach(ToolKind.allCases) { tool in
                    Button {
                        tools.select(tool)
                    } label: {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 40, height: 36)
                            .background(tools.current == tool ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                            .foregroundStyle(tools.current == tool ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tool.label)
                    .accessibilityAddTraits(tools.current == tool ? .isSelected : [])
                }
            }

            separator

            options
                .animation(.snappy(duration: 0.2), value: tools.current)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var options: some View {
        switch tools.current {
        case .pen:
            HStack(spacing: 14) {
                penTypeMenu
                colorSwatches(ToolPalette.pen)
                separator
                widthChips
            }
        case .highlighter:
            HStack(spacing: 14) {
                colorSwatches(ToolPalette.highlighter)
                separator
                widthChips
            }
        case .eraser:
            HStack(spacing: 14) {
                Picker("지우개 모드", selection: Binding(get: { tools.settings.eraser.mode }, set: tools.setEraserMode)) {
                    ForEach(EraserMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                if tools.settings.eraser.mode == .pixel {
                    separator
                    widthChips
                }
            }
        case .lasso:
            Text("선택할 필기를 둘러싸세요")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var penTypeMenu: some View {
        Menu {
            Picker("펜 종류", selection: Binding(get: { tools.settings.pen.inkType }, set: tools.setPenType)) {
                ForEach(ToolPalette.penTypes, id: \.self) { Text($0.penLabel).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(tools.settings.pen.inkType.penLabel)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.quaternary, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func colorSwatches(_ palette: [String]) -> some View {
        let selected = tools.currentInk?.color
        return HStack(spacing: 8) {
            ForEach(palette, id: \.self) { hex in
                Button {
                    tools.setColor(hex)
                } label: {
                    swatch(displayColor(hex), selected: selected == hex)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("색 \(hex)")
                .accessibilityAddTraits(selected == hex ? .isSelected : [])
            }

            // Custom color: shows the current color when it is not a preset.
            ColorPicker(
                "직접 고르기",
                selection: Binding(
                    get: { Color(uiColor: UIColor(hexRGBA: selected ?? "") ?? .black) },
                    set: { tools.setColor(UIColor($0).hexRGBA) }
                ),
                supportsOpacity: false
            )
            .labelsHidden()
            .overlay {
                if let selected, !palette.contains(selected) {
                    Circle().strokeBorder(Color.accentColor, lineWidth: 2).padding(-3).allowsHitTesting(false)
                }
            }
        }
    }

    private func swatch(_ color: UIColor, selected: Bool) -> some View {
        Circle()
            .fill(Color(uiColor: color))
            .frame(width: 26, height: 26)
            .overlay(Circle().strokeBorder(.separator, lineWidth: 0.5))
            .padding(3)
            .overlay {
                if selected { Circle().strokeBorder(Color.accentColor, lineWidth: 2) }
            }
    }

    private var widthChips: some View {
        let widths = tools.currentWidths
        return HStack(spacing: 4) {
            ForEach(widths.indices, id: \.self) { index in
                Button {
                    tools.setWidthIndex(index)
                } label: {
                    Circle()
                        .fill(.primary)
                        .frame(width: dotSize(index), height: dotSize(index))
                        .frame(width: 34, height: 34)
                        .background(tools.currentWidthIndex == index ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(["가늘게", "보통", "굵게"][min(index, 2)])
                .accessibilityAddTraits(tools.currentWidthIndex == index ? .isSelected : [])
            }
        }
    }

    private func dotSize(_ index: Int) -> CGFloat { [5, 9, 14][min(index, 2)] }

    /// PencilKit shows ink inverted on dark paper; preview it the same way.
    private func displayColor(_ hex: String) -> UIColor {
        let color = UIColor(hexRGBA: hex) ?? .black
        return paper.color.isDark ? PKInkingTool.convertColor(color, from: .light, to: .dark) : color
    }

    private func iconButton(_ label: String, _ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? .primary : .tertiary)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var separator: some View {
        Divider().frame(height: 24)
    }
}
