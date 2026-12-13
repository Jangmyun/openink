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
    @State private var showsPenTypes = false
    @State private var showsEraserOptions = false
    @State private var showsCustomizer = false

    enum ColorEdit: Equatable { case slot(Int), add }
    /// Which color slot's picker is open.
    @State private var colorEdit: ColorEdit?
    /// Slot created by the "+" picker that is still open.
    @State private var addedSlot: Int?
    /// Which width slot's editor is open.
    @State private var widthEdit: Int?

    private var isVertical: Bool { axis == .vertical }
    private var stack: AnyLayout {
        isVertical ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
    }
    private var group: AnyLayout {
        isVertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
    }

    var body: some View {
        // On a smaller iPad (or a narrow window) the bar can be longer than its
        // edge: then it scrolls along its length instead of running off screen.
        ViewThatFits(in: isVertical ? .vertical : .horizontal) {
            bar
            ScrollView(isVertical ? .vertical : .horizontal, showsIndicators: false) {
                bar
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(isVertical ? .top : .leading)
            // The system's soft edge would fade the bar's own buttons away.
            .scrollEdgeEffectHidden(true, for: .all)
        }
        .modifier(BarChrome(style: style, axis: axis))
        // Touch and hold anywhere on the bar to choose and order its items.
        .contentShape(.rect)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in showsCustomizer = true })
        .sheet(isPresented: $showsCustomizer) {
            ToolbarCustomizer(tools: tools)
                .macSheetSize()
        }
        .task { await showDebugUI() }
    }

    /// On the Mac SwiftUI lays out this animation on its render thread, where
    /// the bar's main-actor content can't run (Swift 6 stops the app), so the
    /// bar changes without it there.
    #if targetEnvironment(macCatalyst)
    private static let barAnimation: Animation? = nil
    #else
    private static let barAnimation: Animation? = .snappy(duration: 0.2)
    #endif

    /// The bar's contents laid out along its axis, at their natural length.
    private var bar: some View {
        stack {
            handle

            // Items in the user's order; a separator wherever the group changes.
            let items = tools.layout.visibleItems
            ForEach(Array(items.enumerated()), id: \.element) { index, kind in
                if index > 0, items[index - 1].group != kind.group, kind != .favorites || hasFavorites {
                    separator
                }
                item(kind)
            }
            if items.last.map({ $0 != .favorites || hasFavorites }) == true {
                separator
            }

            options
        }
        .animation(Self.barAnimation, value: tools.current)
        .animation(Self.barAnimation, value: tools.layout.visibleItems)
        .padding(isVertical ? .vertical : .horizontal, style == .floating ? 12 : 16)
        .padding(isVertical ? .horizontal : .vertical, style == .floating ? 6 : 0)
    }

    // MARK: Favorites

    /// Saved pens, then a button that saves the current pen.
    @ViewBuilder
    private var favorites: some View {
        let list = tools.settings.favorites
        if !list.isEmpty || tools.canAddFavorite {
            group {
                ForEach(list) { favorite in
                    Button { tools.apply(favorite) } label: {
                        FavoriteChip(favorite: favorite, color: Color(uiColor: displayColor(favorite.color)),
                                     selected: tools.isCurrent(favorite))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "즐겨찾기 \(favorite.tool == .highlighter ? ToolKind.highlighter.label : favorite.inkType.penLabel)"))
                }
                if tools.canAddFavorite {
                    Button { tools.addFavorite() } label: {
                        Image(systemName: "star")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 36)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "plus")
                                    .font(.system(size: 8, weight: .heavy))
                                    .foregroundStyle(.secondary)
                                    .padding(4)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("지금 펜을 즐겨찾기에 추가")
                }
            }
        }
    }

    private var hasFavorites: Bool { !tools.settings.favorites.isEmpty || tools.canAddFavorite }

    @ViewBuilder
    private func item(_ kind: ToolbarItemKind) -> some View {
        switch kind {
        case .undo:
            iconButton(kind.label, kind.symbol, enabled: tools.canUndo) { tools.undo() }
        case .redo:
            iconButton(kind.label, kind.symbol, enabled: tools.canRedo) { tools.redo() }
        case .pen:
            penButton
        case .highlighter, .tape, .stamp, .eraser, .lasso:
            if let tool = kind.tool { toolButton(tool) }
        case .ruler:
            Button {
                tools.isRulerActive.toggle()
            } label: {
                Image(systemName: "ruler")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 40, height: 36)
                    .contentShape(.rect)
                    .background(tools.isRulerActive ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                    .foregroundStyle(tools.isRulerActive ? Color.accentColor : .primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("자")
            .accessibilityAddTraits(tools.isRulerActive ? .isSelected : [])
        case .favorites:
            favorites
        }
    }

    private func toolButton(_ tool: ToolKind) -> some View {
        let reopens = tool == .eraser && tools.current == .eraser
        return Button {
            // The selected eraser, tapped again, opens its options (as the pen opens its types).
            if reopens { showsEraserOptions = true } else { tools.select(tool) }
        } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 40, height: 36)
                .overlay(alignment: .bottomTrailing) {
                    if reopens {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                            .padding(3)
                    }
                }
                .contentShape(.rect)
                .background(tools.current == tool ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                .foregroundStyle(tools.current == tool ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tool.label)
        .accessibilityHint(reopens ? String(localized: "다시 누르면 지우개 옵션을 엽니다") : "")
        .accessibilityAddTraits(tools.current == tool ? .isSelected : [])
        .popover(isPresented: tool == .eraser ? $showsEraserOptions : .constant(false)) { eraserOptions }
        // ⌘1 pen, ⌘2 highlighter, ⌘3 eraser, ⌘4 lasso come from the Tools menu (`OpenInkCommands`).
    }

    /// The pen shows the pen type in use. Tapping it while it's already
    /// selected opens the pen types.
    private var penButton: some View {
        let selected = tools.current == .pen
        return Button {
            if selected { showsPenTypes = true } else { tools.select(.pen) }
        } label: {
            PenIcon(type: tools.settings.pen.inkType)
                .frame(width: 14, height: 26)
                .frame(width: 40, height: 36)
                .overlay(alignment: .bottomTrailing) {
                    if selected {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                            .padding(3)
                    }
                }
                .contentShape(.rect)
                .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                .foregroundStyle(selected ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(ToolKind.pen.label): \(tools.settings.pen.inkType.penLabel)")
        .accessibilityHint(selected ? String(localized: "다시 누르면 펜 종류를 고릅니다") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .popover(isPresented: $showsPenTypes) { penTypePicker }
    }

    private func showDebugUI() async {
        guard let ui = DebugLaunch.ui else { return }
        try? await Task.sleep(for: .milliseconds(600))
        switch ui {
        case "colorPicker":
            if tools.current != .pen && tools.current != .highlighter { tools.select(.pen) }
            let ink = tools.currentInk
            colorEdit = .slot(ink?.swatches.firstIndex(of: ink?.color ?? "") ?? 0)
        case "colorAdd":
            if tools.current != .pen && tools.current != .highlighter { tools.select(.pen) }
            colorEdit = .add
        case "widthEdit":
            if tools.current != .pen && tools.current != .highlighter { tools.select(.pen) }
            widthEdit = tools.currentWidthIndex
        case "penTypes":
            tools.select(.pen)
            showsPenTypes = true
        case "ruler":
            tools.isRulerActive = true
        case "palette":
            // Shows the palette only; never edits the saved tool settings.
            tools.paletteLocation = CGPoint(x: 700, y: 500)
        case "placement":
            showsPlacementMenu = true
        case "toolbarEdit":
            showsCustomizer = true
        default:
            break
        }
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
            if tools.layout.placement == .floating {
                Toggle(isOn: $tools.layout.floatingVertical) {
                    Label("세로로 세우기", systemImage: "rectangle.portrait")
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
            }
            Button {
                showsPlacementMenu = false
                showsCustomizer = true
            } label: {
                Label("툴바 편집…", systemImage: "slider.horizontal.3")
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Text("손잡이를 끌어서 옮길 수도 있습니다. 툴바를 길게 누르면 편집할 수 있습니다.")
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
                colorSwatches
                separator
                widthChips
            }
        case .highlighter:
            stack {
                colorSwatches
                separator
                widthChips
            }
        case .tape:
            stack {
                colorSwatches
                separator
                widthChips
                separator
                iconButton(String(localized: "모두 가리기"), "eye.slash", enabled: tools.setAllTapes != nil) { tools.setAllTapes?(false) }
                iconButton(String(localized: "모두 보이기"), "eye", enabled: tools.setAllTapes != nil) { tools.setAllTapes?(true) }
            }
        case .stamp:
            StampPicker(selected: tools.settings.stamp.symbol, size: tools.settings.stamp.size, vertical: isVertical,
                        onSymbol: { tools.setStamp($0) }, onSize: { tools.setStampSize($0) })
        case .eraser:
            stack {
                eraserModes
                separator
                widthChips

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
        let mode = Binding(get: { tools.settings.eraser.mode }, set: { tools.setEraserMode($0) })
        if isVertical {
            VStack(spacing: 4) {
                ForEach(EraserMode.allCases) { option in
                    Button {
                        mode.wrappedValue = option
                    } label: {
                        Text(option == .stroke ? String(localized: "획") : String(localized: "부분"))
                            .font(.caption.weight(.semibold))
                            .frame(width: 40, height: 30)
                            .contentShape(.rect)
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

    /// The eraser's options, from tapping the selected eraser again (as in other note apps).
    private var eraserOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("지우개 옵션").font(.headline)
            Picker("지우개 모드", selection: Binding(get: { tools.settings.eraser.mode }, set: { tools.setEraserMode($0) })) {
                ForEach(EraserMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle(isOn: Binding(get: { tools.settings.eraser.returnsToPrevious },
                                 set: { tools.setEraserReturnsToPrevious($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("지운 후 이전 도구로")
                    Text("한 번 지우고 펜을 떼면 쓰던 도구로 돌아갑니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private var penTypePicker: some View {
        HStack(spacing: 8) {
            ForEach(ToolPalette.penTypes, id: \.self) { type in
                let selected = tools.settings.pen.inkType == type
                Button {
                    tools.setPenType(type)
                    showsPenTypes = false
                } label: {
                    VStack(spacing: 8) {
                        PenIcon(type: type)
                            .frame(width: 22, height: 40)
                        Text(type.penLabel)
                            .font(.caption)
                    }
                    .foregroundStyle(selected ? Color.accentColor : .primary)
                    .frame(width: 68, height: 84)
                    .background(selected ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 12))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(12)
    }

    /// The tool's color slots, then a "+" to add one. Tapping a slot draws
    /// with it; tapping the slot already in use opens the color picker.
    private var colorSwatches: some View {
        let ink = tools.currentInk
        let swatches = ink?.swatches ?? []
        let selected = ink?.color
        return group {
            ForEach(swatches.indices, id: \.self) { index in
                let hex = swatches[index]
                Button {
                    if selected == hex {
                        colorEdit = .slot(index)
                    } else {
                        tools.setColor(hex)
                    }
                } label: {
                    swatch(displayColor(hex), selected: selected == hex)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("색 \(index + 1)")
                .accessibilityHint(selected == hex ? String(localized: "다시 누르면 색을 바꿉니다") : "")
                .accessibilityAddTraits(selected == hex ? .isSelected : [])
                .popover(isPresented: editBinding(.slot(index))) {
                    colorEditor(for: .slot(index))
                }
            }

            if swatches.count < InkToolSettings.maxSwatches {
                Button {
                    addedSlot = nil
                    colorEdit = .add
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5])))
                        .padding(4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("색 추가")
                .popover(isPresented: editBinding(.add)) {
                    colorEditor(for: .add)
                }
            }
        }
    }

    private func editBinding(_ target: ColorEdit) -> Binding<Bool> {
        Binding(
            get: { colorEdit == target },
            set: { if !$0, colorEdit == target { colorEdit = nil } }
        )
    }

    private func colorEditor(for target: ColorEdit) -> some View {
        let ink = tools.currentInk
        let slot: Int? = switch target {
        case .slot(let index): index
        case .add: addedSlot
        }
        let current = slot.flatMap { ink?.swatches.indices.contains($0) == true ? ink?.swatches[$0] : nil }
            ?? ink?.color ?? "#000000FF"
        return ColorEditorView(
            hex: current,
            recent: ink?.recent ?? [],
            displayColor: displayColor,
            canDelete: target != .add && (ink?.swatches.count ?? 0) > 1,
            onChange: { hex in apply(hex, to: target) },
            onDelete: {
                if case .slot(let index) = target { tools.removeSwatch(index) }
                colorEdit = nil
            },
            onDone: { colorEdit = nil }
        )
    }

    /// "+" adds a slot on the first pick, then keeps recoloring that slot.
    private func apply(_ hex: String, to target: ColorEdit) {
        switch target {
        case .slot(let index):
            tools.setSwatch(index, to: hex)
        case .add:
            if let addedSlot {
                tools.setSwatch(addedSlot, to: hex)
            } else {
                addedSlot = tools.addSwatch(hex)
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

    /// The tool's width slots. Tapping one draws with it; tapping the one in
    /// use opens its width editor (pen and highlighter), and "+" adds a slot.
    private var widthChips: some View {
        let widths = tools.currentWidths
        let editable = tools.currentInk != nil
        return group {
            ForEach(widths.indices, id: \.self) { index in
                let selected = tools.currentWidthIndex == index
                Button {
                    if selected, editable {
                        widthEdit = index
                    } else {
                        tools.setWidthIndex(index)
                    }
                } label: {
                    Circle()
                        .fill(.primary)
                        .frame(width: dotSize(widths[index]), height: dotSize(widths[index]))
                        .frame(width: 34, height: 34)
                        // The whole square takes the tap, not just the (thin pens': tiny) dot.
                        .contentShape(.rect)
                        .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "두께 \(String(format: "%.1f", widths[index]))"))
                .accessibilityHint(selected && editable ? String(localized: "다시 누르면 두께를 바꿉니다") : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .popover(isPresented: widthBinding(index)) {
                    widthEditor(for: index)
                }
            }

            if editable, widths.count < InkToolSettings.maxWidths {
                Button {
                    let range = tools.currentWidthRange
                    let next = min((widths.max() ?? 2) * 1.5, range.upperBound)
                    if let index = tools.addWidth(next) { widthEdit = index }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5])))
                        .frame(width: 34, height: 34)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("두께 추가")
            }
        }
    }

    private func widthBinding(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { widthEdit == index },
            set: { if !$0, widthEdit == index { widthEdit = nil } }
        )
    }

    private func widthEditor(for index: Int) -> some View {
        let widths = tools.currentWidths
        let width = widths.indices.contains(index) ? widths[index] : tools.currentWidth
        let ink = tools.currentInk
        return WidthEditorView(
            width: width,
            range: tools.currentWidthRange,
            color: Color(uiColor: displayColor(ink?.color ?? "#000000FF")),
            highlighter: tools.current == .highlighter,
            darkPaper: paper.isDark,
            canDelete: widths.count > 1,
            onChange: { tools.setWidth(index, to: $0) },
            onDelete: {
                tools.removeWidth(index)
                widthEdit = nil
            },
            onDone: { widthEdit = nil }
        )
    }

    /// A dot that grows with the width, within what fits the bar.
    private func dotSize(_ width: CGFloat) -> CGFloat {
        let range = tools.currentInk == nil ? (CGFloat(4)...CGFloat(60)) : tools.currentWidthRange
        // Log scale: thin widths differ as visibly as thick ones.
        let low = log(max(range.lowerBound, 0.1)), high = log(max(range.upperBound, 0.2))
        let t = (log(max(width, 0.1)) - low) / max(high - low, 0.001)
        return 4 + 16 * min(max(t, 0), 1)
    }

    /// PencilKit shows ink inverted on dark paper; preview it the same way.
    private func displayColor(_ hex: String) -> UIColor {
        let color = UIColor(hexRGBA: hex) ?? .black
        return paper.isDark ? PKInkingTool.convertColor(color, from: .light, to: .dark) : color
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
            // A plain color: the material's vibrant separator all but vanishes on a floating bar.
            .fill(Color.primary.opacity(0.18))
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
            // Its natural size, but never longer than the editor (it scrolls then).
            content
                .fixedSize(horizontal: axis == .vertical, vertical: axis == .horizontal)
                // The shadow is on the panel only: on the whole bar it would flatten
                // a scrolling bar and fade its secondary buttons into the material.
                .background {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(.regularMaterial)
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
                }
                .clipShape(.rect(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.separator, lineWidth: 0.5))
        case .docked:
            if axis == .horizontal {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 52)
                    .background(.bar)
            } else {
                content
                    .padding(.horizontal, 6)
                    .frame(width: 60)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(.bar)
            }
        }
    }
}
