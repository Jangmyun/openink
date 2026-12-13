import OpenInkCore
import SwiftUI
import UIKit

/// Draws a diagram (mind map or flowchart) into a UIKit-style context.
enum DiagramDrawing {
    nonisolated static func draw(_ diagram: DiagramContent, dark: Bool, highlight: UUID? = nil, in context: CGContext) {
        let ink = dark ? UIColor.white : UIColor.black
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        // Lines first, under the boxes.
        for edge in diagram.edges {
            guard let a = diagram.node(edge.from), let b = diagram.node(edge.to) else { continue }
            let from = rect(a), to = rect(b)
            context.setStrokeColor(ink.withAlphaComponent(0.55).cgColor)
            context.setLineWidth(1.6)
            context.setLineCap(.round)
            if edge.arrow {
                let start = boundaryPoint(of: from, toward: CGPoint(x: to.midX, y: to.midY))
                let end = boundaryPoint(of: to, toward: CGPoint(x: from.midX, y: from.midY))
                context.move(to: start)
                context.addLine(to: end)
                context.strokePath()
                arrowhead(at: end, from: start, in: context, color: ink.withAlphaComponent(0.55))
                label(edge.label, at: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2), ink: ink)
            } else {
                // Mind map branch: a smooth curve from the parent's side to the child's.
                let rightward = to.midX >= from.midX
                let start = CGPoint(x: rightward ? from.maxX : from.minX, y: from.midY)
                let end = CGPoint(x: rightward ? to.minX : to.maxX, y: to.midY)
                let bend = (end.x - start.x) / 2
                context.move(to: start)
                context.addCurve(to: end, control1: CGPoint(x: start.x + bend, y: start.y), control2: CGPoint(x: end.x - bend, y: end.y))
                context.strokePath()
                label(edge.label, at: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2), ink: ink)
            }
        }

        for node in diagram.nodes {
            let frame = rect(node)
            let color = UIColor(hexRGBA: node.color) ?? .systemBlue
            let path = shapePath(node.shape, in: frame)
            context.addPath(path)
            context.setFillColor(color.withAlphaComponent(dark ? 0.35 : 0.18).cgColor)
            context.fillPath()
            context.addPath(path)
            context.setStrokeColor((node.id == highlight ? UIColor.tintColor : color).cgColor)
            context.setLineWidth(node.id == highlight ? 3 : 1.5)
            context.strokePath()
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byWordWrapping
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: ink, .paragraphStyle: style,
            ]
            let inset = node.shape == .diamond ? frame.insetBy(dx: frame.width * 0.18, dy: frame.height * 0.18) : frame.insetBy(dx: 8, dy: 4)
            let text = node.text as NSString
            let bounds = text.boundingRect(with: CGSize(width: inset.width, height: .greatestFiniteMagnitude),
                                           options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
            text.draw(with: CGRect(x: inset.minX, y: inset.midY - min(bounds.height, inset.height) / 2,
                                   width: inset.width, height: min(bounds.height, inset.height) + 1),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes, context: nil)
        }
    }

    nonisolated static func rect(_ node: DiagramContent.Node) -> CGRect {
        CGRect(x: node.x, y: node.y, width: node.width, height: node.height)
    }

    nonisolated static func shapePath(_ shape: DiagramContent.Shape, in frame: CGRect) -> CGPath {
        switch shape {
        case .rectangle: CGPath(rect: frame, transform: nil)
        case .rounded: CGPath(roundedRect: frame, cornerWidth: 12, cornerHeight: 12, transform: nil)
        case .ellipse: CGPath(ellipseIn: frame, transform: nil)
        case .diamond: {
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: frame.midX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.midY),
                                    CGPoint(x: frame.midX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.midY)])
            path.closeSubpath()
            return path
        }()
        }
    }

    /// Where the line from the box's center toward `target` leaves the box.
    nonisolated private static func boundaryPoint(of frame: CGRect, toward target: CGPoint) -> CGPoint {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let dx = target.x - center.x, dy = target.y - center.y
        guard dx != 0 || dy != 0 else { return center }
        let scale = min(abs(dx) > 0 ? (frame.width / 2) / abs(dx) : .infinity, abs(dy) > 0 ? (frame.height / 2) / abs(dy) : .infinity)
        return CGPoint(x: center.x + dx * scale, y: center.y + dy * scale)
    }

    nonisolated private static func arrowhead(at tip: CGPoint, from start: CGPoint, in context: CGContext, color: UIColor) {
        let angle = atan2(tip.y - start.y, tip.x - start.x)
        let length: CGFloat = 11, spread: CGFloat = .pi / 7
        context.move(to: tip)
        context.addLine(to: CGPoint(x: tip.x - length * cos(angle - spread), y: tip.y - length * sin(angle - spread)))
        context.addLine(to: CGPoint(x: tip.x - length * cos(angle + spread), y: tip.y - length * sin(angle + spread)))
        context.closePath()
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    nonisolated private static func label(_ text: String, at point: CGPoint, ink: UIColor) {
        guard !text.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: ink.withAlphaComponent(0.75)]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: CGPoint(x: point.x - size.width / 2, y: point.y - size.height - 2), withAttributes: attributes)
    }
}

/// Edits a diagram: drag boxes, tap one to select it, then change its text,
/// shape and color, add a child (mind map) or next step (flowchart), connect
/// it to another box, or delete it. "Tidy" lays the tree out again.
struct DiagramEditorView: View {
    @State var diagram: DiagramContent
    let dark: Bool
    /// The edited diagram and how far its boxes shifted when normalized (the
    /// block moves the other way so nothing jumps on the page).
    let onDone: (DiagramContent, CGPoint) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: UUID?
    @State private var connecting = false
    @State private var dragStart: (id: UUID, x: Double, y: Double)?

    private var isMindMap: Bool { diagram.edges.allSatisfy { !$0.arrow } && !diagram.edges.isEmpty }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView([.horizontal, .vertical]) {
                    board
                        .padding(40)
                }
                .background(Color(white: dark ? 0.1 : 0.97))
                Divider()
                inspector
                    .padding()
            }
            .navigationTitle(isMindMap ? "마인드맵" : "다이어그램")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        var result = diagram
                        let shift = result.normalize()
                        onDone(result, CGPoint(x: shift.x, y: shift.y))
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        let id = UUID()
                        let bottom = diagram.nodes.map { $0.y + $0.height }.max() ?? 0
                        diagram.nodes.append(.init(id: id, text: "", x: DiagramContent.padding, y: bottom + 40,
                                                   shape: isMindMap ? .rounded : .rectangle))
                        selected = id
                    } label: {
                        Label("상자 추가", systemImage: "plus.square")
                    }
                    Button {
                        withAnimation { diagram.layOutTree() }
                    } label: {
                        Label("자동 정렬", systemImage: "wand.and.stars")
                    }
                }
            }
        }
    }

    private var board: some View {
        let size = diagram.size
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.withCGContext { cg in DiagramDrawing.draw(diagram, dark: dark, highlight: selected, in: cg) }
            }
            .frame(width: size.width + 200, height: size.height + 200)
            ForEach(diagram.nodes) { node in
                Color.clear
                    .contentShape(.rect)
                    .frame(width: node.width, height: node.height)
                    .offset(x: node.x, y: node.y)
                    .onTapGesture { tap(node.id) }
                    .gesture(DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            guard let index = diagram.nodes.firstIndex(where: { $0.id == node.id }) else { return }
                            if dragStart?.id != node.id { dragStart = (node.id, node.x, node.y) }
                            guard let start = dragStart else { return }
                            diagram.nodes[index].x = max(0, start.x + value.translation.width)
                            diagram.nodes[index].y = max(0, start.y + value.translation.height)
                            selected = node.id
                        }
                        .onEnded { _ in dragStart = nil })
                    .accessibilityElement()
                    .accessibilityLabel(node.text)
                    .accessibilityAddTraits(node.id == selected ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private func tap(_ id: UUID) {
        if connecting, let from = selected {
            diagram.connect(from, id, arrow: !isMindMap)
            connecting = false
        }
        selected = id
    }

    @ViewBuilder
    private var inspector: some View {
        if let id = selected, let index = diagram.nodes.firstIndex(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("내용", text: $diagram.nodes[index].text)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 14) {
                    Picker("모양", selection: $diagram.nodes[index].shape) {
                        Image(systemName: "rectangle").tag(DiagramContent.Shape.rectangle)
                        Image(systemName: "capsule").tag(DiagramContent.Shape.rounded)
                        Image(systemName: "oval").tag(DiagramContent.Shape.ellipse)
                        Image(systemName: "diamond").tag(DiagramContent.Shape.diamond)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                    ForEach(DiagramContent.colors, id: \.self) { hex in
                        Button { diagram.nodes[index].color = hex } label: {
                            Circle()
                                .fill(Color(uiColor: UIColor(hexRGBA: hex) ?? .systemBlue))
                                .frame(width: 24, height: 24)
                                .overlay { if diagram.nodes[index].color == hex { Circle().strokeBorder(Color.primary, lineWidth: 2).padding(-3) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hex)
                    }
                }
                HStack {
                    Button {
                        if let child = diagram.addChild(of: id) {
                            // Keep branches apart: lay the map out again.
                            withAnimation { diagram.layOutTree() }
                            selected = child
                        }
                    } label: { Label("가지 추가", systemImage: "arrow.turn.down.right") }
                    Button {
                        if let next = diagram.addNext(after: id) { selected = next }
                    } label: { Label("다음 단계", systemImage: "arrow.down") }
                    Button {
                        connecting.toggle()
                    } label: { Label(connecting ? "연결할 상자를 누르세요" : "연결", systemImage: "link") }
                        .tint(connecting ? .orange : .accentColor)
                    Spacer()
                    Button(role: .destructive) {
                        diagram.remove(id)
                        selected = nil
                    } label: { Label("상자 삭제", systemImage: "trash") }
                        .disabled(diagram.nodes.count <= 1)
                }
                .buttonStyle(.bordered)
            }
        } else {
            HStack {
                Text("상자를 누르면 고칠 수 있고, 끌면 옮겨집니다.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("다이어그램 삭제", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            }
        }
    }
}
