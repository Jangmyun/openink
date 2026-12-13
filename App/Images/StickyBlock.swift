import OpenInkCore
import SwiftUI
import UIKit

/// Draws a sticky note: colored paper with a soft shadow and its text.
enum StickyDrawing {
    nonisolated static func draw(_ sticky: StickyContent, dark: Bool, in context: CGContext) {
        let size = CGSize(width: sticky.width, height: sticky.height)
        let paper = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
        let color = UIColor(hexRGBA: sticky.color) ?? .systemYellow
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3, color: UIColor.black.withAlphaComponent(0.25).cgColor)
        context.setFillColor(color.cgColor)
        context.fill(paper)
        context.restoreGState()
        // A slightly darker band at the top, like the glued edge.
        context.setFillColor(UIColor.black.withAlphaComponent(0.05).cgColor)
        context.fill(CGRect(x: paper.minX, y: paper.minY, width: paper.width, height: min(18, paper.height / 6)))
        UIGraphicsPushContext(context)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        // Sticky paper stays light, so its text is dark on any paper.
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: sticky.fontSize, weight: .medium),
            .foregroundColor: UIColor(white: 0.12, alpha: 1), .paragraphStyle: style,
        ]
        (sticky.text as NSString).draw(with: paper.insetBy(dx: 14, dy: 22), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                       attributes: attributes, context: nil)
        UIGraphicsPopContext()
    }
}

/// Edits a sticky note: its text, color and size.
struct StickyEditorView: View {
    @State var sticky: StickyContent
    let onDone: (StickyContent) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool

    private static let sizes: [(name: String, side: Double)] = [
        (String(localized: "작게"), 160), (String(localized: "보통"), 200), (String(localized: "크게"), 280),
    ]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                TextEditor(text: $sticky.text)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color(white: 0.12))
                    .scrollContentBackground(.hidden)
                    .padding(14)
                    .frame(height: 220)
                    .background(Color(uiColor: UIColor(hexRGBA: sticky.color) ?? .systemYellow), in: .rect(cornerRadius: 6))
                    .focused($typing)
                HStack(spacing: 12) {
                    ForEach(StickyContent.colors, id: \.self) { hex in
                        Button { sticky.color = hex } label: {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(uiColor: UIColor(hexRGBA: hex) ?? .systemYellow))
                                .frame(width: 34, height: 34)
                                .overlay { if sticky.color == hex { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 3) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hex)
                    }
                }
                Picker("크기", selection: Binding(get: { sticky.width }, set: { sticky.width = $0; sticky.height = $0 })) {
                    ForEach(Self.sizes, id: \.side) { Text($0.name).tag($0.side) }
                }
                .pickerStyle(.segmented)
                Spacer()
                Button("메모 삭제", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            }
            .padding()
            .navigationTitle("스티커 메모")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onDone(sticky)
                        dismiss()
                    }
                }
            }
            .onAppear { typing = true }
        }
    }
}
