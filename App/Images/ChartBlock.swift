import Charts
import OpenInkCore
import SwiftUI
import UIKit

/// The chart block's content (Swift Charts has its own `ChartContent`).
typealias NoteChart = OpenInkCore.ChartContent

/// A chart block drawn with Swift Charts (decision 0022).
struct ChartBlockView: View {
    let chart: NoteChart
    let dark: Bool

    private var ink: Color { dark ? .white : .black }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !chart.title.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(chart.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ink)
            }
            chartBody
        }
        .padding(12)
        .frame(width: chart.width, height: chart.height, alignment: .topLeading)
        .background(ink.opacity(0.03))
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    @ViewBuilder
    private var chartBody: some View {
        let entries = chart.entries
        let order = chart.data.rows.dropFirst().map { $0[0].trimmingCharacters(in: .whitespaces) }
        switch chart.kind {
        case .bar:
            Chart(entries, id: \.self) { entry in
                BarMark(x: .value("항목", entry.label), y: .value("값", entry.value))
                    .foregroundStyle(by: .value("계열", entry.series))
                    .position(by: .value("계열", entry.series))
            }
            .chartXScale(domain: order)
            .chartForegroundStyleScale(domain: chart.series, range: Self.palette(chart.series.count))
        case .line:
            Chart(entries, id: \.self) { entry in
                LineMark(x: .value("항목", entry.label), y: .value("값", entry.value))
                    .foregroundStyle(by: .value("계열", entry.series))
                    .symbol(by: .value("계열", entry.series))
            }
            .chartXScale(domain: order)
            .chartForegroundStyleScale(domain: chart.series, range: Self.palette(chart.series.count))
        case .pie:
            // A pie shows the first series.
            let first = chart.series.first
            let slices = entries.filter { $0.series == first && $0.value > 0 }
            Chart(slices, id: \.self) { entry in
                SectorMark(angle: .value("값", entry.value), innerRadius: .ratio(0.0), angularInset: 1)
                    .foregroundStyle(by: .value("항목", entry.label))
            }
            .chartForegroundStyleScale(domain: slices.map(\.label), range: Self.palette(slices.count))
        }
    }

    static func palette(_ count: Int) -> [Color] {
        let base = ["#1E5AD6FF", "#D7263DFF", "#2B8A3EFF", "#E8590CFF", "#7048E8FF", "#0C8599FF", "#E64980FF", "#868E96FF"]
        return (0..<max(count, 1)).map { Color(uiColor: UIColor(hexRGBA: base[$0 % base.count]) ?? .tintColor) }
    }

    /// Draws the chart as vectors into a UIKit-style (y down) context.
    @MainActor static func draw(_ chart: NoteChart, dark: Bool, in context: CGContext) {
        let renderer = ImageRenderer(content: ChartBlockView(chart: chart, dark: dark))
        renderer.proposedSize = ProposedViewSize(width: chart.width, height: chart.height)
        renderer.render { size, render in
            context.saveGState()
            // ImageRenderer draws y up, like a PDF page.
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            render(context)
            context.restoreGState()
        }
    }
}

/// Edits a chart: kind, title and its data table, with a live preview.
struct ChartEditorView: View {
    @State var chart: NoteChart
    let dark: Bool
    let onDone: (NoteChart) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("종류", selection: $chart.kind) {
                        Text("막대").tag(NoteChart.Kind.bar)
                        Text("꺾은선").tag(NoteChart.Kind.line)
                        Text("원").tag(NoteChart.Kind.pie)
                    }
                    .pickerStyle(.segmented)
                    TextField("제목", text: $chart.title)
                        .textFieldStyle(.roundedBorder)
                    ChartBlockView(chart: preview, dark: dark)
                        .frame(maxWidth: .infinity)
                        .background(Color(white: dark ? 0.12 : 1), in: .rect(cornerRadius: 10))
                    Text(chart.kind == .pie ? "첫 행: 계열 이름, 첫 열: 항목. 원 그래프는 첫 계열을 씁니다." : "첫 행: 계열 이름, 첫 열: 항목, 나머지: 숫자")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    dataGrid
                    HStack {
                        Button { chart.data.insertRow(at: chart.data.rows.count) } label: { Label("항목 추가", systemImage: "plus.rectangle") }
                        Button { chart.data.removeRow(at: chart.data.rows.count - 1) } label: { Label("항목 삭제", systemImage: "minus.rectangle") }
                            .disabled(chart.data.rows.count <= 2)
                        Spacer()
                        Button { chart.data.insertColumn(at: chart.data.columnCount) } label: { Label("계열 추가", systemImage: "plus.square") }
                        Button { chart.data.removeColumn(at: chart.data.columnCount - 1) } label: { Label("계열 삭제", systemImage: "minus.square") }
                            .disabled(chart.data.columnCount <= 2)
                    }
                    .buttonStyle(.bordered)
                    Button("차트 삭제", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
                .padding()
            }
            .navigationTitle("차트")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onDone(chart)
                        dismiss()
                    }
                }
            }
        }
    }

    /// The chart as it will look, fitted to the sheet's width.
    private var preview: NoteChart {
        var shown = chart
        shown.width = 520
        shown.height = 300
        return shown
    }

    private var dataGrid: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(chart.data.rows.indices, id: \.self) { r in
                GridRow {
                    ForEach(0..<chart.data.columnCount, id: \.self) { c in
                        TextField(r == 0 ? (c == 0 ? "" : "계열") : (c == 0 ? "항목" : "0"),
                                  text: Binding(get: { chart.data.rows[r][c] }, set: { chart.data.rows[r][c] = $0 }))
                            .font(r == 0 || c == 0 ? .body.weight(.semibold) : .body.monospacedDigit())
                            .keyboardType(r > 0 && c > 0 ? .numbersAndPunctuation : .default)
                            .textFieldStyle(.roundedBorder)
                            .disabled(r == 0 && c == 0)
                            .frame(minWidth: 80)
                    }
                }
            }
        }
    }
}
