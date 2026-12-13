import OpenInkCore
import SwiftUI

struct NoteCard: View {
    let note: NoteMetadata
    let thumbnailURL: URL
    /// Handwriting or PDF text that matched a search, shown under the title.
    var match: Match? = nil
    /// In selection mode: whether the card is picked (nil outside it).
    var selected: Bool? = nil

    struct Match {
        let text: String
        let symbol: String
    }

    @State private var thumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                } else {
                    // Not saved with a thumbnail yet: show a patch of its paper.
                    Image(uiImage: PaperRenderer.swatch(note.paper ?? .default, size: CGSize(width: 240, height: 180), scale: 0.5))
                        .resizable()
                        .scaledToFit()
                }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            .overlay(alignment: .topTrailing) {
                if note.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.yellow)
                        .padding(6)
                        .background(.thinMaterial, in: .circle)
                        .padding(8)
                        .accessibilityLabel("즐겨찾기")
                }
            }
            .overlay {
                if selected == true {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let selected { SelectionMark(isSelected: selected) }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(note.title)
                    .font(.headline)
                    .lineLimit(1)
                if let match {
                    Label(match.text, systemImage: match.symbol)
                        .font(.caption)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                } else {
                    Text(note.updatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !note.tags.isEmpty {
                        Text(note.tags.map { "#\($0)" }.joined(separator: " "))
                            .font(.caption)
                            .foregroundStyle(.tint)
                            .lineLimit(1)
                    }
                }
            }
        }
        .contentShape(.rect)
        // Re-read the thumbnail whenever the note is saved.
        .task(id: note.updatedAt) {
            let url = thumbnailURL
            thumbnail = await Task.detached { UIImage(contentsOfFile: url.path(percentEncoded: false)) }.value
        }
    }
}
