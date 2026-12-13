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
        CGRect(x: origin.x, y: origin.y, width: CGFloat(content.width), height: rowHeight * CGFloat(max(content.shownRows.count, 1)))
    }

    /// Draws the grid and cells into the current UIKit context, whose origin is `region`'s corner.
    nonisolated func draw(in region: CGRect, scale: CGFloat, color: UIColor) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let box = CGRect(x: (origin.x - region.minX) * scale, y: (origin.y - region.minY) * scale,
                         width: frame.width * scale, height: frame.height * scale)
        let row = rowHeight * scale
        // Sorted and filtered when the table is a database view.
        let shown = content.shownRows
        if content.hasHeader {
            color.withAlphaComponent(0.08).setFill()
            context.fill(CGRect(x: box.minX, y: box.minY, width: box.width, height: row))
        }
        color.withAlphaComponent(0.45).setStroke()
        context.setLineWidth(max(scale, 0.5))
        context.stroke(box)
        for r in 1..<max(shown.count, 1) {
            let y = box.minY + CGFloat(r) * row
            context.strokeLineSegments(between: [CGPoint(x: box.minX, y: y), CGPoint(x: box.maxX, y: y)])
        }
        var x = box.minX
        for (c, width) in content.columnWidths.enumerated() {
            if c > 0 { context.strokeLineSegments(between: [CGPoint(x: x, y: box.minY), CGPoint(x: x, y: box.maxY)]) }
            let kind = content.type(of: c)
            for (r, index) in shown.enumerated() where c < content.rows[index].count {
                let header = index == 0 && content.hasHeader
                var text = content.rows[index][c]
                if !header, kind == .checkbox { text = text == TableContent.checked ? "☑" : "☐" }
                guard !text.isEmpty else { continue }
                let font = header
                    ? UIFont.systemFont(ofSize: CGFloat(content.fontSize) * scale, weight: .semibold)
                    : UIFont.systemFont(ofSize: CGFloat(content.fontSize) * scale)
                let cell = CGRect(x: x + 8 * scale, y: box.minY + CGFloat(r) * row + (row - font.lineHeight) / 2,
                                  width: CGFloat(width) * scale - 16 * scale, height: font.lineHeight)
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                style.alignment = header ? .natural : (kind == .number ? .right : (kind == .checkbox ? .center : .natural))
                var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
                if !header, kind == .number { attributes[.font] = UIFont.monospacedDigitSystemFont(ofSize: CGFloat(content.fontSize) * scale, weight: .regular) }
                (text as NSString).draw(in: cell, withAttributes: attributes)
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

/// Edits a table's cells, rows and columns, and its database options: a
/// type per column (text, number, date, checkbox, choice), sorting and
/// filtering, from each column's menu. Changes apply on Done, as one undo step.
struct TableEditorView: View {
    @State var table: TableContent
    let onDone: (TableContent) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editingChoices: Int?
    @State private var choicesText = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let column = table.filterColumn {
                    filterBar(column)
                }
                ScrollView([.horizontal, .vertical]) {
                    Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                        GridRow {
                            ForEach(0..<table.columnCount, id: \.self) { c in
                                columnMenu(c)
                                    .frame(width: max(table.columnWidths[c], 100))
                            }
                        }
                        ForEach(table.rows.indices, id: \.self) { r in
                            GridRow {
                                ForEach(0..<table.columnCount, id: \.self) { c in
                                    cell(r, c)
                                        .frame(width: max(table.columnWidths[c], 100))
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle(table.isDatabase ? "데이터베이스" : "표")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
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
            .alert("선택지", isPresented: Binding(get: { editingChoices != nil }, set: { if !$0 { editingChoices = nil } })) {
                TextField("쉼표로 구분", text: $choicesText)
                Button("취소", role: .cancel) {}
                Button("확인") {
                    if let column = editingChoices {
                        let options = choicesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        table.setChoices(options, of: column)
                    }
                }
            }
        }
    }

    private static let typeNames: [(TableContent.ColumnType, String, String)] = [
        (.text, String(localized: "글자"), "textformat"), (.number, String(localized: "숫자"), "number"),
        (.date, String(localized: "날짜"), "calendar"), (.checkbox, String(localized: "체크박스"), "checkmark.square"),
        (.choice, String(localized: "선택지"), "list.bullet"),
    ]

    /// A column's type, sort and filter.
    private func columnMenu(_ c: Int) -> some View {
        let kind = table.type(of: c)
        let symbol = Self.typeNames.first { $0.0 == kind }?.2 ?? "textformat"
        let sorted = table.sortColumn == c
        return Menu {
            Picker("종류", selection: Binding(get: { table.type(of: c) }, set: { table.setType($0, of: c) })) {
                ForEach(Self.typeNames, id: \.0) { Label($0.1, systemImage: $0.2).tag($0.0) }
            }
            if kind == .choice {
                Button {
                    choicesText = table.choices(of: c).joined(separator: ", ")
                    editingChoices = c
                } label: { Label("선택지 편집…", systemImage: "list.bullet") }
            }
            Divider()
            Button { table.sort(by: c, ascending: true) } label: { Label("오름차순 정렬", systemImage: "arrow.up") }
            Button { table.sort(by: c, ascending: false) } label: { Label("내림차순 정렬", systemImage: "arrow.down") }
            if sorted {
                Button { table.sort(by: nil) } label: { Label("정렬 해제", systemImage: "xmark") }
            }
            Divider()
            Button {
                table.filter(column: c, text: kind == .checkbox ? nil : "")
            } label: { Label(kind == .checkbox ? "체크된 행만 보기" : "필터…", systemImage: "line.3.horizontal.decrease") }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                if sorted { Image(systemName: table.sortAscending == false ? "arrow.down" : "arrow.up") }
                if table.filterColumn == c { Image(systemName: "line.3.horizontal.decrease") }
                Spacer()
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary, in: .rect(cornerRadius: 6))
        }
    }

    private func filterBar(_ column: Int) -> some View {
        HStack {
            Image(systemName: "line.3.horizontal.decrease.circle")
            if table.type(of: column) == .checkbox {
                Text("체크된 행만 보는 중")
            } else {
                TextField("이 열에 포함된 글자", text: Binding(get: { table.filterText ?? "" }, set: { table.filter(column: column, text: $0) }))
                    .textFieldStyle(.roundedBorder)
            }
            Spacer()
            Button("필터 해제") { table.filter(column: nil, text: nil) }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private func cell(_ r: Int, _ c: Int) -> some View {
        let header = r == 0 && table.hasHeader
        let text = Binding(get: { table.rows[r][c] }, set: { table.rows[r][c] = $0 })
        switch header ? .text : table.type(of: c) {
        case .checkbox:
            Button {
                table.rows[r][c] = table.rows[r][c] == TableContent.checked ? "" : TableContent.checked
            } label: {
                Image(systemName: table.rows[r][c] == TableContent.checked ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.plain)
        case .date:
            DatePicker("", selection: Binding(get: { Self.date(table.rows[r][c]) ?? .now },
                                              set: { table.rows[r][c] = Self.dateText($0) }), displayedComponents: .date)
                .labelsHidden()
        case .choice:
            Menu {
                ForEach(table.choices(of: c), id: \.self) { option in
                    Button(option) { table.rows[r][c] = option }
                }
                Button("비우기", role: .destructive) { table.rows[r][c] = "" }
            } label: {
                Text(table.rows[r][c].isEmpty ? "—" : table.rows[r][c])
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(.quaternary, in: .rect(cornerRadius: 6))
            }
        case .number:
            TextField("", text: text)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .textFieldStyle(.roundedBorder)
        case .text:
            TextField("", text: text)
                .font(header ? .body.weight(.semibold) : .body)
                .textFieldStyle(.roundedBorder)
        }
    }

    private static func date(_ text: String) -> Date? {
        try? Date(text, strategy: .iso8601.year().month().day())
    }

    private static func dateText(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }
}
