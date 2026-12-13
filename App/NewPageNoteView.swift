import OpenInkCore
import SwiftUI

/// Size, orientation and template for a new page note.
struct NewPageNoteView: View {
    var onCreate: (Size, PaperStyle) -> Void
    @Environment(\.dismiss) private var dismiss

    enum PageFormat: String, CaseIterable, Identifiable {
        case a4, letter
        var id: Self { self }
        var label: String { self == .a4 ? "A4" : String(localized: "레터") }
        /// Portrait size at the editor's page width.
        var portrait: Size { self == .a4 ? PageLayout.a4 : Size(width: 820, height: 1061) }
    }

    @State private var format: PageFormat = .a4
    @State private var landscape = false
    @State private var paper = PaperStyle(color: .white, pattern: .lines, spacing: .medium)

    private var size: Size {
        let portrait = format.portrait
        return landscape ? Size(width: portrait.height, height: portrait.width) : portrait
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        preview
                        Spacer()
                    }
                }

                Section("크기") {
                    Picker("크기", selection: $format) {
                        ForEach(PageFormat.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("방향", selection: $landscape) {
                        Label("세로", systemImage: "rectangle.portrait").tag(false)
                        Label("가로", systemImage: "rectangle").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                Section("종이") {
                    PaperSettingsView(paper: $paper, isDefault: true, makeDefault: {}, showsDefaultButton: false, isPaged: true)
                        .frame(maxWidth: .infinity)
                }

            }
            .navigationTitle("새 페이지 노트")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("만들기") {
                        dismiss()
                        onCreate(size, paper)
                    }
                }
            }
        }
    }

    /// The first page as it will look, scaled down.
    private var preview: some View {
        let scale = 180 / max(size.width, size.height)
        let previewSize = CGSize(width: size.width * scale, height: size.height * scale)
        return Image(uiImage: UIGraphicsImageRenderer(size: previewSize).image { context in
            PaperRenderer.draw(paper, visible: CGRect(x: 0, y: 0, width: size.width, height: size.height), scale: scale,
                               size: previewSize, in: context.cgContext, pageSize: size)
        })
        .clipShape(.rect(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        .padding(.vertical, 8)
    }
}
