import OpenInkCore
import SwiftUI
import UIKit

/// Edits a function graph: its functions (each with a color), the visible
/// ranges and the grid, with a live preview. Applies on Done, as one undo step.
struct GraphEditorView: View {
    @State var graph: GraphContent
    let dark: Bool
    let onDone: (GraphContent) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    GraphPreview(graph: graph, dark: dark)
                        .frame(height: 260)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                Section {
                    ForEach(graph.functions.indices, id: \.self) { index in
                        functionRow(index)
                    }
                    .onDelete { graph.functions.remove(atOffsets: $0) }
                    Button {
                        let color = GraphContent.colors[graph.functions.count % GraphContent.colors.count]
                        graph.functions.append(.init(expression: "", color: color))
                    } label: {
                        Label("함수 추가", systemImage: "plus")
                    }
                } header: {
                    Text("함수")
                } footer: {
                    Text("x에 대한 식: x^2 - 3x + 1, 2sin(x), sqrt(x), 1/x, e^x, ln(x), abs(x) …")
                }
                Section("범위") {
                    rangeRow("x", min: $graph.xMin, max: $graph.xMax)
                    rangeRow("y", min: $graph.yMin, max: $graph.yMax)
                    Toggle("격자", isOn: $graph.showsGrid)
                }
                Section {
                    Button("그래프 삭제", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .navigationTitle("함수 그래프")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        graph.functions.removeAll { $0.expression.trimmingCharacters(in: .whitespaces).isEmpty }
                        onDone(graph)
                        dismiss()
                    }
                    .disabled(graph.xMin >= graph.xMax || graph.yMin >= graph.yMax)
                }
            }
        }
    }

    private func functionRow(_ index: Int) -> some View {
        let function = graph.functions[index]
        let valid = function.expression.trimmingCharacters(in: .whitespaces).isEmpty || (try? MathExpression(function.expression)) != nil
        return HStack(spacing: 10) {
            Menu {
                ForEach(GraphContent.colors, id: \.self) { hex in
                    Button {
                        graph.functions[index].color = hex
                    } label: {
                        Label(hex, systemImage: hex == function.color ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
            } label: {
                Circle()
                    .fill(Color(uiColor: UIColor(hexRGBA: function.color) ?? .label))
                    .frame(width: 22, height: 22)
            }
            .accessibilityLabel("색")
            Text("y =")
                .foregroundStyle(.secondary)
            TextField("sin(x)", text: $graph.functions[index].expression)
                .font(.body.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !valid {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("식을 읽을 수 없습니다")
            }
        }
    }

    private func rangeRow(_ axis: String, min: Binding<Double>, max: Binding<Double>) -> some View {
        HStack {
            Text(verbatim: axis)
                .font(.body.monospaced())
                .frame(width: 20)
            TextField("최소", value: min, format: .number)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
            Text(verbatim: "…")
                .foregroundStyle(.secondary)
            TextField("최대", value: max, format: .number)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// A live function graph.
struct GraphPreview: View {
    let graph: GraphContent
    let dark: Bool

    var body: some View {
        Canvas { context, size in
            var shown = graph
            shown.width = size.width
            shown.height = size.height
            context.withCGContext { cg in GraphDrawing.draw(shown, size: size, dark: dark, in: cg) }
        }
        .background(Color(white: dark ? 0.12 : 1), in: .rect(cornerRadius: 10))
        .accessibilityLabel(graph.searchText)
    }
}
