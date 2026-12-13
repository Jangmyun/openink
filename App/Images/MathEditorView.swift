import OpenInkCore
import SwiftUI
import UIKit

/// Edits a formula: LaTeX with a live preview, buttons for common
/// structures, size and color. Changes apply on Done, as one undo step.
struct MathEditorView: View {
    @State var content: MathContent
    let dark: Bool
    let onDone: (MathContent) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selection: TextSelection?
    @FocusState private var typing: Bool

    /// A structure to insert: what it shows and the LaTeX it adds; `|` marks
    /// where the cursor goes after inserting.
    private struct Snippet: Identifiable {
        let label: String
        let latex: String
        var id: String { latex }
    }

    private static let structures: [Snippet] = [
        Snippet(label: #"\frac{a}{b}"#, latex: #"\frac{|}{}"#),
        Snippet(label: #"\sqrt{x}"#, latex: #"\sqrt{|}"#),
        Snippet(label: #"x^{n}"#, latex: #"^{|}"#),
        Snippet(label: #"x_{i}"#, latex: #"_{|}"#),
        Snippet(label: #"\sum_{i=1}^{n}"#, latex: #"\sum_{i=1}^{n} |"#),
        Snippet(label: #"\int_{a}^{b}"#, latex: #"\int_{|}^{} \, dx"#),
        Snippet(label: #"\lim_{x\to 0}"#, latex: #"\lim_{x \to |}"#),
        Snippet(label: #"\begin{pmatrix}a&b\\c&d\end{pmatrix}"#, latex: #"\begin{pmatrix} | & \\ & \end{pmatrix}"#),
        Snippet(label: #"\left( x \right)"#, latex: #"\left( | \right)"#),
        Snippet(label: #"\vec{v}"#, latex: #"\vec{|}"#),
    ]

    private static let symbols = [#"\alpha"#, #"\beta"#, #"\gamma"#, #"\delta"#, #"\theta"#, #"\lambda"#, #"\mu"#, #"\pi"#,
                                  #"\sigma"#, #"\phi"#, #"\omega"#, #"\Delta"#, #"\Sigma"#, #"\infty"#, #"\pm"#, #"\times"#,
                                  #"\cdot"#, #"\leq"#, #"\geq"#, #"\neq"#, #"\approx"#, #"\to"#, #"\in"#, #"\partial"#]

    private static let sizes: [(name: String, size: Double)] = [
        (String(localized: "작게"), 20), (String(localized: "보통"), 28), (String(localized: "크게"), 40),
    ]
    private static let colors: [String?] = [nil, "#1E5AD6FF", "#D7263DFF", "#2B8A3EFF"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    preview
                    TextField("LaTeX", text: $content.latex, selection: $selection, axis: .vertical)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .lineLimit(2...6)
                        .padding(10)
                        .background(.quaternary, in: .rect(cornerRadius: 10))
                        .focused($typing)
                    section("구조") {
                        ForEach(Self.structures) { snippet in
                            Button { insert(snippet.latex) } label: {
                                MathPreview(content: MathContent(latex: snippet.label, fontSize: 16), dark: false)
                                    .frame(minWidth: 44, minHeight: 36)
                                    .padding(.horizontal, 6)
                                    .background(Color.white, in: .rect(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(snippet.label)
                        }
                    }
                    section("기호") {
                        ForEach(Self.symbols, id: \.self) { symbol in
                            Button { insert(symbol + " |") } label: {
                                MathPreview(content: MathContent(latex: symbol, fontSize: 18), dark: false)
                                    .frame(width: 40, height: 36)
                                    .background(Color.white, in: .rect(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(symbol)
                        }
                    }
                    HStack(spacing: 18) {
                        Picker("크기", selection: $content.fontSize) {
                            ForEach(Self.sizes, id: \.size) { Text($0.name).tag($0.size) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 260)
                        HStack(spacing: 8) {
                            ForEach(Self.colors, id: \.self) { hex in
                                Button { content.color = hex } label: {
                                    Circle()
                                        // The default follows the paper: black, or white on dark paper.
                                        .fill(Color(uiColor: hex.flatMap { UIColor(hexRGBA: $0) } ?? (dark ? .white : .black)))
                                        .overlay(Circle().strokeBorder(.separator, lineWidth: 0.5))
                                        .frame(width: 26, height: 26)
                                        .overlay { if content.color == hex { Circle().strokeBorder(Color.accentColor, lineWidth: 2).padding(-3) } }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(hex == nil ? String(localized: "기본 색") : hex!)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("수식")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onDone(content)
                        dismiss()
                    }
                    .disabled(content.latex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Label("수식 삭제", systemImage: "trash")
                    }
                }
            }
            .onAppear {
                typing = true
                // The cursor after the formula, where typing usually continues.
                DispatchQueue.main.async { selection = TextSelection(insertionPoint: content.latex.endIndex) }
            }
        }
    }

    private var preview: some View {
        let rendered = MathRenderer.render(content, dark: dark)
        return VStack(alignment: .leading, spacing: 6) {
            MathPreview(content: content, dark: dark)
                .frame(maxWidth: .infinity, minHeight: 90)
                .padding(12)
                .background(Color(white: dark ? 0.12 : 0.97), in: .rect(cornerRadius: 12))
            if let error = rendered.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { content() }
            }
        }
    }

    /// Inserts LaTeX at the cursor (or the end); `|` marks where the cursor goes next.
    private func insert(_ snippet: String) {
        let parts = snippet.components(separatedBy: "|")
        let before = parts[0], after = parts.dropFirst().joined()
        var latex = content.latex
        var at = latex.endIndex
        if case .selection(let range) = selection?.indices, range.lowerBound <= latex.endIndex {
            at = range.lowerBound
            latex.removeSubrange(range.clamped(to: latex.startIndex..<latex.endIndex))
        }
        let offset = latex.distance(from: latex.startIndex, to: at)
        latex.insert(contentsOf: before + after, at: at)
        content.latex = latex
        let cursor = latex.index(latex.startIndex, offsetBy: offset + before.count)
        selection = TextSelection(insertionPoint: cursor)
        typing = true
    }
}

/// A typeset formula as a SwiftUI view.
struct MathPreview: View {
    let content: MathContent
    let dark: Bool

    var body: some View {
        let rendered = MathRenderer.render(content, dark: dark)
        Canvas { context, size in
            let scale = min(1, size.width / max(rendered.size.width, 1), size.height / max(rendered.size.height, 1))
            let drawn = CGSize(width: rendered.size.width * scale, height: rendered.size.height * scale)
            let rect = CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height)
            context.withCGContext { cg in MathRenderer.draw(rendered, in: rect, context: cg) }
        }
        .accessibilityLabel(content.latex)
    }
}
