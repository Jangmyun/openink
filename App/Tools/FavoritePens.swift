import OpenInkCore
import PencilKit
import SwiftUI

/// A favorite pen drawn as its pen in its color, with a dot for its width.
struct FavoriteChip: View {
    let favorite: FavoritePen
    let color: Color
    var selected = false

    var body: some View {
        VStack(spacing: 2) {
            Group {
                if favorite.tool == .highlighter {
                    Image(systemName: "highlighter")
                        .font(.system(size: 17, weight: .medium))
                } else {
                    PenIcon(type: favorite.inkType)
                        .frame(width: 12, height: 22)
                }
            }
            .foregroundStyle(color)
            Circle()
                .fill(.secondary)
                .frame(width: [3, 4.5, 6][min(favorite.widthIndex, 2)])
        }
        .frame(width: 34, height: 36)
        .contentShape(.rect)
        .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
    }
}

/// Quick palette shown where Apple Pencil is when it is squeezed: the tools
/// and favorite pens in one floating panel.
struct QuickPalette: View {
    @Bindable var tools: ToolController
    let displayColor: (String) -> UIColor

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(ToolKind.allCases) { tool in
                    Button {
                        tools.select(tool)
                        tools.paletteLocation = nil
                    } label: {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 40, height: 36)
                            .contentShape(.rect)
                            .background(tools.current == tool ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                            .foregroundStyle(tools.current == tool ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tool.label)
                }
            }
            if !tools.settings.favorites.isEmpty {
                Divider()
                HStack(spacing: 4) {
                    ForEach(tools.settings.favorites) { favorite in
                        Button {
                            tools.apply(favorite)
                            tools.paletteLocation = nil
                        } label: {
                            FavoriteChip(favorite: favorite, color: Color(uiColor: displayColor(favorite.color)),
                                         selected: tools.isCurrent(favorite))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(10)
        .fixedSize()
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 4)
    }
}
