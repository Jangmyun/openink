import OpenInkCore
import SwiftUI

/// Popover for choosing a note's sheet color, pattern and spacing.
struct PaperSettingsView: View {
    @Binding var paper: PaperStyle
    var isDefault: Bool
    var makeDefault: () -> Void
    /// Hidden when this view edits the default itself.
    var showsDefaultButton = true
    /// Offer page-only patterns (Cornell).
    var isPaged = false

    private var patterns: [PaperPatternOption] { PaperPatternOption.options(paged: isPaged) }

    /// Six page patterns fit the popover's width at 42 points each.
    private var swatchWidth: CGFloat { patterns.count > 5 ? 42 : patterns.count > 4 ? 50 : 60 }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            section(String(localized: "종이 색")) {
                HStack(spacing: 8) {
                    ForEach(PaperColor.allCases) { color in
                        let selected = paper.customColor == nil && paper.color == color
                        Button {
                            paper.color = color
                            paper.customColor = nil
                        } label: {
                            colorCircle(Color(uiColor: color.uiColor), selected: selected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.label)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }

                    // Any other color; ringed while a custom color is in use.
                    ColorPicker(
                        "직접 고르기",
                        selection: Binding(
                            get: { Color(uiColor: paper.uiColor) },
                            set: { paper.customColor = UIColor($0).hexRGBA }
                        ),
                        supportsOpacity: false
                    )
                    .labelsHidden()
                    .frame(width: 34, height: 34)
                    .padding(3)
                    .overlay {
                        if paper.customColor != nil {
                            Circle().strokeBorder(Color.accentColor, lineWidth: 2.5).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("종이 색 직접 고르기")
                }
            }

            section(String(localized: "패턴")) {
                HStack(spacing: patterns.count > 4 ? 5 : 12) {
                    ForEach(patterns) { option in
                        let selected = option.matches(paper)
                        Button {
                            paper = option.applied(to: paper)
                        } label: {
                            VStack(spacing: 6) {
                                Image(uiImage: PaperRenderer.swatch(
                                    option.applied(to: PaperStyle(color: paper.color, pattern: .blank, spacing: .narrow,
                                                                  customColor: paper.customColor)),
                                    size: CGSize(width: swatchWidth, height: 60), scale: 0.7))
                                    .clipShape(.rect(cornerRadius: 8))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(selected ? Color.accentColor : Color(uiColor: .separator),
                                                          lineWidth: selected ? 2.5 : 1)
                                    }
                                Text(option.label)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            section(String(localized: "간격")) {
                Picker("간격", selection: $paper.spacing) {
                    ForEach(PaperSpacing.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(paper.pattern == .blank)
            }

            if showsDefaultButton {
                Divider()

                Button(action: makeDefault) {
                    Label(isDefault ? String(localized: "새 노트 기본값과 같음") : String(localized: "새 노트 기본값으로 지정"),
                          systemImage: isDefault ? "checkmark.circle" : "star")
                }
                .disabled(isDefault)
            }
        }
        .padding(20)
        .frame(width: 320)
    }

    private func colorCircle(_ fill: Color, selected: Bool) -> some View {
        Circle()
            .fill(fill)
            .frame(width: 34, height: 34)
            .overlay(Circle().strokeBorder(.separator, lineWidth: 1))
            .padding(3)
            .overlay {
                if selected { Circle().strokeBorder(Color.accentColor, lineWidth: 2.5) }
            }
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
        case .white: String(localized: "흰색")
        case .ivory: String(localized: "아이보리")
        case .mist: String(localized: "연회색")
        case .slate: String(localized: "슬레이트")
        case .black: String(localized: "검정")
        }
    }
}

/// A choice in the pattern row: a pattern, or ruled pages with a margin line
/// (stored as `.lines` with `marginLine`, decision 0026).
enum PaperPatternOption: Hashable, Identifiable {
    case pattern(PaperPattern)
    case marginLines

    var id: Self { self }

    /// Page-only choices (margin line, Cornell) only for page notes.
    static func options(paged: Bool) -> [PaperPatternOption] {
        var options: [PaperPatternOption] = [.pattern(.blank), .pattern(.dots), .pattern(.grid), .pattern(.lines)]
        if paged { options += [.marginLines, .pattern(.cornell)] }
        return options
    }

    var label: String {
        switch self {
        case .pattern(let pattern): pattern.label
        case .marginLines: String(localized: "여백 줄")
        }
    }

    func matches(_ paper: PaperStyle) -> Bool {
        switch self {
        case .pattern(let pattern): paper.pattern == pattern && !paper.hasMarginLine
        case .marginLines: paper.hasMarginLine
        }
    }

    func applied(to paper: PaperStyle) -> PaperStyle {
        var paper = paper
        switch self {
        case .pattern(let pattern):
            paper.pattern = pattern
            paper.marginLine = nil
        case .marginLines:
            paper.pattern = .lines
            paper.marginLine = true
        }
        return paper
    }
}

extension PaperPattern {
    var label: String {
        switch self {
        case .blank: String(localized: "없음")
        case .dots: String(localized: "점")
        case .grid: String(localized: "모눈")
        case .lines: String(localized: "줄")
        case .cornell: String(localized: "코넬")
        }
    }
}

extension PaperSpacing {
    var label: String {
        switch self {
        case .narrow: String(localized: "좁게")
        case .medium: String(localized: "보통")
        case .wide: String(localized: "넓게")
        }
    }
}
