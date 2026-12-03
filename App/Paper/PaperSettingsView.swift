import OpenInkCore
import SwiftUI

/// Popover for choosing a note's sheet color, pattern and spacing.
struct PaperSettingsView: View {
    @Binding var paper: PaperStyle
    var isDefault: Bool
    var makeDefault: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            section("종이 색") {
                HStack(spacing: 14) {
                    ForEach(PaperColor.allCases) { color in
                        Button {
                            paper.color = color
                        } label: {
                            Circle()
                                .fill(Color(uiColor: color.uiColor))
                                .frame(width: 40, height: 40)
                                .overlay(Circle().strokeBorder(.separator, lineWidth: 1))
                                .padding(3)
                                .overlay {
                                    if paper.color == color {
                                        Circle().strokeBorder(Color.accentColor, lineWidth: 2.5)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.label)
                        .accessibilityAddTraits(paper.color == color ? .isSelected : [])
                    }
                }
            }

            section("패턴") {
                HStack(spacing: 12) {
                    ForEach(PaperPattern.allCases) { pattern in
                        Button {
                            paper.pattern = pattern
                        } label: {
                            VStack(spacing: 6) {
                                Image(uiImage: PaperRenderer.swatch(
                                    PaperStyle(color: paper.color, pattern: pattern, spacing: .narrow),
                                    size: CGSize(width: 60, height: 60), scale: 0.7))
                                    .clipShape(.rect(cornerRadius: 8))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(paper.pattern == pattern ? Color.accentColor : Color(uiColor: .separator),
                                                          lineWidth: paper.pattern == pattern ? 2.5 : 1)
                                    }
                                Text(pattern.label)
                                    .font(.caption)
                                    .foregroundStyle(paper.pattern == pattern ? .primary : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(paper.pattern == pattern ? .isSelected : [])
                    }
                }
            }

            section("간격") {
                Picker("간격", selection: $paper.spacing) {
                    ForEach(PaperSpacing.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(paper.pattern == .blank)
            }

            Divider()

            Button(action: makeDefault) {
                Label(isDefault ? "새 노트 기본값과 같음" : "새 노트 기본값으로 지정",
                      systemImage: isDefault ? "checkmark.circle" : "star")
            }
            .disabled(isDefault)
        }
        .padding(20)
        .frame(width: 320)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

extension PaperColor {
    var label: String {
        switch self {
        case .white: "흰색"
        case .ivory: "아이보리"
        case .mist: "연회색"
        case .slate: "슬레이트"
        case .black: "검정"
        }
    }
}

extension PaperPattern {
    var label: String {
        switch self {
        case .blank: "없음"
        case .dots: "점"
        case .grid: "모눈"
        case .lines: "줄"
        }
    }
}

extension PaperSpacing {
    var label: String {
        switch self {
        case .narrow: "좁게"
        case .medium: "보통"
        case .wide: "넓게"
        }
    }
}
