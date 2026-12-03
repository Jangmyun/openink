import OpenInkCore
import PencilKit
import SwiftUI

/// The drawing tool bar: a drag handle, undo/redo, tools, and the selected
/// tool's options. Lays out horizontally or vertically; where it sits is
/// decided by `EditorToolbarHost`.
struct ToolBarView: View {
    enum Style { case docked, floating }

    @Bindable var tools: ToolController
    /// Swatches are shown as the ink will look on this paper.
    var paper: PaperStyle
    var axis: Axis
    var style: Style
    /// Drag on the handle, in the editor's coordinate space.
    var onDragChanged: (CGPoint) -> Void = { _ in }
    var onDragEnded: (CGPoint) -> Void = { _ in }

    @State private var showsPlacementMenu = false

    private var isVertical: Bool { axis == .vertical }
    private var stack: AnyLayout {
        isVertical ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
    }
    private var group: AnyLayout {
        isVertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
    }

    var body: some View {
        stack {
            handle

            group {
                iconButton("실행 취소", "arrow.uturn.backward", enabled: tools.canUndo) { tools.undo() }
                iconButton("다시 실행", "arrow.uturn.forward", enabled: tools.canRedo) { tools.redo() }
            }

            separator

            group {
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
        }
        .animation(.snappy(duration: 0.2), value: tools.current)
        .padding(isVertical ? .vertical : .horizontal, style == .floating ? 12 : 16)
        .padding(isVertical ? .horizontal : .vertical, style == .floating ? 6 : 0)
        .modifier(BarChrome(style: style, axis: axis))
    }

    // MARK: Handle

    /// Drag to move the bar; tap to choose a placement.
    private var handle: some View {
        // Six dots drawn by hand (2 columns × 3 rows, turned for vertical
        // bars) so the handle never depends on an SF Symbol being available.
        let columns = isVertical ? 3 : 2
        let rows = isVertical ? 2 : 3
        return VStack(spacing: 3.5) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 3.5) {
                    ForEach(0..<columns, id: \.self) { _ in
                        Circle().frame(width: 4, height: 4)
                    }
                }
            }
        }
        .foregroundStyle(.secondary)
        .frame(width: isVertical ? 40 : 24, height: isVertical ? 24 : 36)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 6))
        .contentShape(.rect)
            .onTapGesture { showsPlacementMenu = true }
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named(ToolbarSpace.name))
                    .onChanged { onDragChanged($0.location) }
                    .onEnded { onDragEnded($0.location) }
            )
            .popover(isPresented: $showsPlacementMenu) { placementMenu }
            .accessibilityLabel("툴바 위치")
            .accessibilityHint("탭하면 위치를 고르고, 끌어서 옮길 수 있습니다")
            .accessibilityAddTraits(.isButton)
    }

    private var placementMenu: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("툴바 위치")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            ForEach(ToolbarPlacement.allCases) { placement in
                Button {
                    tools.layout.placement = placement
                    showsPlacementMenu = false
                } label: {
                    HStack {
                        Label(placement.label, systemImage: placement.symbol)
                        Spacer()
                        if tools.layout.placement == placement {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Text("손잡이를 끌어서 옮길 수도 있습니다")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 6)
        }
        .padding(.vertical, 12)
        .frame(width: 240)
    }

    // MARK: Options

    @ViewBuilder
    private var options: some View {
        switch tools.current {
        case .pen:
            stack {
                penTypeMenu
                colorSwatches(ToolPalette.pen)
                separator
                widthChips
            }
        case .highlighter:
            stack {
                colorSwatches(ToolPalette.highlighter)
                separator
                widthChips
            }
        case .eraser:
            stack {
                eraserModes
                if tools.settings.eraser.mode == .pixel {
                    separator
                    widthChips
                }
            }
        case .lasso:
            if !isVertical {
                Text("선택할 필기를 둘러싸세요")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }

    @ViewBuilder
    private var eraserModes: some View {
        let mode = Binding(get: { tools.settings.eraser.mode }, set: tools.setEraserMode)
        if isVertical {
            VStack(spacing: 4) {
                ForEach(EraserMode.allCases) { option in
                    Button {
                        mode.wrappedValue = option
                    } label: {
                        Text(option == .stroke ? "획" : "부분")
                            .font(.caption.weight(.semibold))
                            .frame(width: 40, height: 30)
                            .background(mode.wrappedValue == option ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                            .foregroundStyle(mode.wrappedValue == option ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(mode.wrappedValue == option ? .isSelected : [])
                }
            }
        } else {
            Picker("지우개 모드", selection: mode) {
                ForEach(EraserMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    private var penTypeMenu: some View {
        Menu {
            Picker("펜 종류", selection: Binding(get: { tools.settings.pen.inkType }, set: tools.setPenType)) {
                ForEach(ToolPalette.penTypes, id: \.self) { Text($0.penLabel).tag($0) }
            }
        } label: {
            Group {
                if isVertical {
                    Text(tools.settings.pen.inkType.penLabel)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 44, height: 28)
                } else {
                    HStack(spacing: 4) {
                        Text(tools.settings.pen.inkType.penLabel)
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                }
            }
            .background(.quaternary, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func colorSwatches(_ palette: [String]) -> some View {
        let selected = tools.currentInk?.color
        return group {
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

            // Custom color: ringed when the current color is not a preset.
            ColorPicker(
                "직접 고르기",
                selection: Binding(
                    get: { Color(uiColor: UIColor(hexRGBA: selected ?? "") ?? .black) },
                    set: { tools.setColor(UIColor($0).hexRGBA) }
                ),
                supportsOpacity: false
            )
            .labelsHidden()
            .padding(4)
            .overlay {
                if let selected, !palette.contains(selected) {
                    Circle().strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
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
            .padding(1)
    }

    private var widthChips: some View {
        let widths = tools.currentWidths
        return group {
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
        Rectangle()
            .fill(.separator)
            .frame(width: isVertical ? 24 : 1, height: isVertical ? 1 : 24)
    }
}

/// Docked bars span their edge with a bar background and a hairline toward
/// the canvas; floating bars are a compact rounded panel with a shadow.
private struct BarChrome: ViewModifier {
    let style: ToolBarView.Style
    let axis: Axis

    func body(content: Content) -> some View {
        switch style {
        case .floating:
            content
                .fixedSize()
                .background(.regularMaterial, in: .rect(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        case .docked:
            if axis == .horizontal {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 52)
                    .background(.bar)
            } else {
                ScrollView(.vertical) {
                    content.padding(.horizontal, 6)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 60)
                .frame(maxHeight: .infinity)
                .background(.bar)
            }
        }
    }
}
