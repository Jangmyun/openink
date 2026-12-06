import OpenInkCore
import SwiftUI
import UIKit

/// A table on the canvas, in canvas coordinates.
struct CanvasTable: Identifiable, Equatable, Sendable {
    let id: BlockID
    var origin: CGPoint
    var content: TableContent

    nonisolated var rowHeight: CGFloat { CGFloat(content.fontSize) * 1.9 }

    nonisolated var frame: CGRect {
        CGRect(x: origin.x, y: origin.y, width: CGFloat(content.width), height: rowHeight * CGFloat(content.rows.count))
    }

    /// Draws the grid and cells into the current UIKit context, whose origin is `region`'s corner.
    nonisolated func draw(in region: CGRect, scale: CGFloat, color: UIColor) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let box = CGRect(x: (origin.x - region.minX) * scale, y: (origin.y - region.minY) * scale,
                         width: frame.width * scale, height: frame.height * scale)
        let row = rowHeight * scale
        if content.hasHeader {
            color.withAlphaComponent(0.08).setFill()
            context.fill(CGRect(x: box.minX, y: box.minY, width: box.width, height: row))
        }
        color.withAlphaComponent(0.45).setStroke()
        context.setLineWidth(max(scale, 0.5))
        context.stroke(box)
        for r in 1..<max(content.rows.count, 1) {
            let y = box.minY + CGFloat(r) * row
            context.strokeLineSegments(between: [CGPoint(x: box.minX, y: y), CGPoint(x: box.maxX, y: y)])
        }
        var x = box.minX
        for (c, width) in content.columnWidths.enumerated() {
            if c > 0 { context.strokeLineSegments(between: [CGPoint(x: x, y: box.minY), CGPoint(x: x, y: box.maxY)]) }
            for (r, cells) in content.rows.enumerated() where c < cells.count && !cells[c].isEmpty {
                let font = r == 0 && content.hasHeader
                    ? UIFont.systemFont(ofSize: CGFloat(content.fontSize) * scale, weight: .semibold)
                    : UIFont.systemFont(ofSize: CGFloat(content.fontSize) * scale)
                let cell = CGRect(x: x + 8 * scale, y: box.minY + CGFloat(r) * row + (row - font.lineHeight) / 2,
                                  width: CGFloat(width) * scale - 16 * scale, height: font.lineHeight)
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                (cells[c] as NSString).draw(in: cell, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            }
            x += CGFloat(width) * scale
        }
    }
}

/// Tables drawn behind the ink, following the canvas.
final class TableLayerView: UIView {
    private var tables: [CanvasTable] = []
    private var color: UIColor = .black
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ tables: [CanvasTable], color: UIColor) {
        guard tables != self.tables || color != self.color else { return }
        self.tables = tables
        self.color = color
        moving = nil
        setNeedsDisplay()
    }

    /// Tables the lasso is dragging and where to: they move (not resize).
    private var moving: (ids: Set<BlockID>, transform: CGAffineTransform)?

    func preview(_ ids: Set<BlockID>, transform: CGAffineTransform?) {
        guard !ids.isEmpty else { return }
        moving = transform.map { (ids, $0) }
        setNeedsDisplay()
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        if !tables.isEmpty { setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        let region = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                            width: bounds.width / zoomScale, height: bounds.height / zoomScale)
        for var table in tables {
            if let moving, moving.ids.contains(table.id) { table.origin = table.origin.applying(moving.transform) }
            guard table.frame.intersects(region) else { continue }
            table.draw(in: region, scale: zoomScale, color: color)
        }
    }
}

/// Edits a table's cells, rows and columns. Changes apply on Done, as one undo step.
struct TableEditorView: View {
    @State var table: TableContent
    let onDone: (TableContent) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(table.rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(0..<table.columnCount, id: \.self) { c in
                                TextField("", text: Binding(get: { table.rows[r][c] }, set: { table.rows[r][c] = $0 }))
                                    .font(r == 0 && table.hasHeader ? .body.weight(.semibold) : .body)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: max(table.columnWidths[c], 100))
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("표")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onDone(table)
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { table.insertRow(at: table.rows.count) } label: { Label("행 추가", systemImage: "plus.rectangle") }
                    Button { table.removeRow(at: table.rows.count - 1) } label: { Label("행 삭제", systemImage: "minus.rectangle") }
                        .disabled(table.rows.count <= 1)
                    Button { table.insertColumn(at: table.columnCount) } label: { Label("열 추가", systemImage: "plus.rectangle.portrait") }
                    Button { table.removeColumn(at: table.columnCount - 1) } label: { Label("열 삭제", systemImage: "minus.rectangle.portrait") }
                        .disabled(table.columnCount <= 1)
                    Toggle(isOn: $table.hasHeader) { Label("머리글 행", systemImage: "tablecells") }
                        .toggleStyle(.button)
                    Spacer()
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: { Label("표 삭제", systemImage: "trash") }
                }
            }
        }
    }
}
