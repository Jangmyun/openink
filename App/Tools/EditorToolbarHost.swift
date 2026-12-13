import OpenInkCore
import SwiftUI

/// Places the tool bar around the editor content: docked to any edge, or
/// floating anywhere. Dragging the bar's handle moves it; releasing near an
/// edge docks it there, elsewhere it floats where it was dropped.
struct EditorToolbarHost<Content: View>: View {
    @Bindable var tools: ToolController
    var paper: PaperStyle
    @ViewBuilder var content: Content

    /// Finger location while the bar is being dragged.
    @State private var dragLocation: CGPoint?
    @State private var floatingSize: CGSize = .zero

    /// Releasing within this distance of an edge docks the bar there.
    private let dockThreshold: CGFloat = 90

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            content
                .safeAreaInset(edge: .top, spacing: 0) { docked(.top) }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    docked(.bottom)
                        // Cover the home-indicator inset so the bar sits flush with
                        // the screen edge and its buttons are centered like on the
                        // other edges. The home gesture is deferred below.
                        .padding(.bottom, -geometry.safeAreaInsets.bottom)
                }
                .safeAreaInset(edge: .leading, spacing: 0) { docked(.leading) }
                .safeAreaInset(edge: .trailing, spacing: 0) { docked(.trailing) }
                .overlay { dockHighlight(in: size) }
                .overlay(alignment: .topLeading) { floating(in: size) }
                .animation(.snappy(duration: 0.25), value: tools.layout)
                // With the bar on the bottom edge, a first swipe up only reveals
                // the home indicator, so tapping tools never leaves the app.
                .defersSystemGestures(on: tools.layout.placement == .bottom ? .bottom : [])
        }
        // The keyboard (text boxes) shouldn't shove the bar around; the
        // canvas scrolls the box being typed in above it instead.
        .ignoresSafeArea(.keyboard)
        .coordinateSpace(.named(ToolbarSpace.name))
    }

    // MARK: Docked

    @ViewBuilder
    private func docked(_ edge: ToolbarPlacement) -> some View {
        if tools.layout.placement == edge {
            bar(axis: edge.isVertical ? .vertical : .horizontal, style: .docked)
                .overlay(alignment: hairlineAlignment(edge)) { hairline(edge) }
                .opacity(dragLocation == nil ? 1 : 0.35)
        }
    }

    private func hairlineAlignment(_ edge: ToolbarPlacement) -> Alignment {
        switch edge {
        case .top: .bottom
        case .bottom: .top
        case .leading: .trailing
        case .trailing, .floating: .leading
        }
    }

    private func hairline(_ edge: ToolbarPlacement) -> some View {
        Rectangle()
            .fill(.separator)
            .frame(width: edge.isVertical ? 0.5 : nil, height: edge.isVertical ? nil : 0.5)
    }

    // MARK: Floating

    @ViewBuilder
    private func floating(in size: CGSize) -> some View {
        if tools.layout.placement == .floating || dragLocation != nil {
            bar(axis: tools.layout.floatingVertical ? .vertical : .horizontal, style: .floating)
                // Never longer than the editor: past that the bar scrolls.
                .frame(maxWidth: tools.layout.floatingVertical ? nil : max(size.width - 16, 100),
                       maxHeight: tools.layout.floatingVertical ? max(size.height - 16, 100) : nil)
                .fixedSize(horizontal: tools.layout.floatingVertical, vertical: !tools.layout.floatingVertical)
                .onGeometryChange(for: CGSize.self, of: \.size) { floatingSize = $0 }
                .position(clamped(barCenter(in: size), in: size))
        }
    }

    /// While dragging, the handle (at the bar's leading or top end) stays under the finger.
    private func barCenter(in size: CGSize) -> CGPoint {
        if let dragLocation {
            let handleInset: CGFloat = 22
            if tools.layout.floatingVertical {
                return CGPoint(x: dragLocation.x, y: dragLocation.y + max(floatingSize.height / 2 - handleInset, 0))
            }
            return CGPoint(x: dragLocation.x + max(floatingSize.width / 2 - handleInset, 0), y: dragLocation.y)
        }
        let unit = tools.layout.floatingCenter
        return CGPoint(x: unit.x * size.width, y: unit.y * size.height)
    }

    /// Keeps the whole floating bar on screen.
    private func clamped(_ point: CGPoint, in size: CGSize) -> CGPoint {
        let halfW = min(floatingSize.width / 2, size.width / 2)
        let halfH = min(floatingSize.height / 2, size.height / 2)
        let margin: CGFloat = 8
        return CGPoint(
            x: min(max(point.x, halfW + margin), size.width - halfW - margin),
            y: min(max(point.y, halfH + margin), size.height - halfH - margin)
        )
    }

    // MARK: Dragging

    private func bar(axis: Axis, style: ToolBarView.Style) -> some View {
        ToolBarView(
            tools: tools,
            paper: paper,
            axis: axis,
            style: style,
            onDragChanged: { dragLocation = $0 },
            onDragEnded: { location in drop(at: location) }
        )
    }

    private func drop(at location: CGPoint) {
        let size = lastSize
        if let edge = dockTarget(for: location, in: size) {
            tools.layout.placement = edge
        } else {
            // Float where the bar was dropped (barCenter reads dragLocation).
            dragLocation = location
            let center = clamped(barCenter(in: size), in: size)
            tools.layout.floatingCenter = CGPoint(x: center.x / max(size.width, 1), y: center.y / max(size.height, 1))
            tools.layout.placement = .floating
        }
        dragLocation = nil
    }

    /// Editor size from the last layout, for the drop computation.
    @State private var lastSize: CGSize = .zero

    private func dockTarget(for point: CGPoint, in size: CGSize) -> ToolbarPlacement? {
        let distances: [(ToolbarPlacement, CGFloat)] = [
            (.top, point.y),
            (.bottom, size.height - point.y),
            (.leading, point.x),
            (.trailing, size.width - point.x),
        ]
        guard let nearest = distances.min(by: { $0.1 < $1.1 }), nearest.1 < dockThreshold else { return nil }
        return nearest.0
    }

    /// While dragging, marks the edge the bar will dock to if released now.
    @ViewBuilder
    private func dockHighlight(in size: CGSize) -> some View {
        Color.clear
            .onAppear { lastSize = size }
            .onChange(of: size) { _, new in lastSize = new }
            .overlay {
                if let dragLocation, let edge = dockTarget(for: dragLocation, in: size) {
                    let thickness: CGFloat = 8
                    RoundedRectangle(cornerRadius: thickness / 2)
                        .fill(Color.accentColor.opacity(0.55))
                        .frame(width: edge.isVertical ? thickness : size.width - 16,
                               height: edge.isVertical ? size.height - 16 : thickness)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: highlightAlignment(edge))
                        .padding(4)
                        .transition(.opacity)
                }
            }
            .allowsHitTesting(false)
            .animation(.snappy(duration: 0.15), value: dragLocation.flatMap { dockTarget(for: $0, in: size) })
    }

    private func highlightAlignment(_ edge: ToolbarPlacement) -> Alignment {
        switch edge {
        case .top: .top
        case .bottom: .bottom
        case .leading: .leading
        case .trailing, .floating: .trailing
        }
    }
}

enum ToolbarSpace {
    static let name = "editorToolbarSpace"
}
