import OpenInkCore
import SwiftUI
import UIKit

// Folder colors and icons (decision 0029): how a folder looks everywhere it
// appears, and the sheet that changes it.

/// The 12 preset folder colors: mid tones that read on light and dark backgrounds.
enum FolderColorPreset: String, CaseIterable, Identifiable {
    case red = "#E5484DFF"
    case orange = "#F2780CFF"
    case yellow = "#E0A800FF"
    case green = "#46A758FF"
    case teal = "#12A594FF"
    case sky = "#1F9ED1FF"
    case blue = "#3E7BFAFF"
    case indigo = "#5B5BD6FF"
    case purple = "#8E4EC6FF"
    case pink = "#D6409FFF"
    case brown = "#A07553FF"
    case gray = "#6F7784FF"

    var id: Self { self }
    var hex: String { rawValue }

    var label: String {
        switch self {
        case .red: String(localized: "빨강")
        case .orange: String(localized: "주황")
        case .yellow: String(localized: "노랑")
        case .green: String(localized: "초록")
        case .teal: String(localized: "청록")
        case .sky: String(localized: "하늘")
        case .blue: String(localized: "파랑")
        case .indigo: String(localized: "남색")
        case .purple: String(localized: "보라")
        case .pink: String(localized: "분홍")
        case .brown: String(localized: "갈색")
        case .gray: String(localized: "회색")
        }
    }
}

extension LibraryIconCatalog.Category {
    var label: String {
        switch self {
        case .school: String(localized: "학교·과목")
        case .work: String(localized: "업무")
        case .home: String(localized: "집·생활")
        case .travel: String(localized: "여행")
        case .hobbies: String(localized: "취미")
        case .health: String(localized: "건강")
        case .money: String(localized: "돈")
        case .symbols: String(localized: "기호")
        }
    }
}

/// What a folder shows: its symbol or emoji and its color. A color or symbol
/// this device can't show (a bad hex, a symbol from a newer system) falls
/// back to the plain folder look.
struct FolderAppearance: Equatable {
    /// The validated "#RRGGBBAA" color, nil for none.
    let color: String?
    /// The chosen symbol, when it exists on this system.
    let symbol: String?
    let emoji: String?

    init(color: String?, icon: LibraryIcon?) {
        self.color = color.flatMap { UIColor(hexRGBA: $0) == nil ? nil : $0 }
        switch icon {
        case .symbol(let name) where UIImage(systemName: name) != nil:
            symbol = name
            emoji = nil
        case .emoji(let text):
            symbol = nil
            emoji = LibraryIcon.emoji(in: text)
        default:
            symbol = nil
            emoji = nil
        }
    }

    init(_ folder: Folder) {
        self.init(color: folder.color, icon: folder.icon)
    }

    /// No color and no icon: drawn exactly like folders before 0029.
    var isPlain: Bool { color == nil && symbol == nil && emoji == nil }

    var uiColor: UIColor? { color.flatMap(UIColor.init(hexRGBA:)) }
    var tint: Color? { uiColor.map(Color.init(uiColor:)) }

    /// The symbol in lists: the chosen one, a filled folder for a colored
    /// folder (so the color shows), else the plain folder outline.
    var listSymbol: String { symbol ?? (color == nil ? "folder" : "folder.fill") }

    /// A picture for menus, which ignore SwiftUI tints: the symbol drawn in
    /// the folder's color or the emoji drawn as an image. Nil for a plain
    /// folder, which keeps the system's folder symbol.
    var menuImage: UIImage? {
        if isPlain { return nil }
        if let emoji {
            let font = UIFont.systemFont(ofSize: 17)
            let text = emoji as NSString
            let size = text.size(withAttributes: [.font: font])
            return UIGraphicsImageRenderer(size: size).image { _ in
                text.draw(at: .zero, withAttributes: [.font: font])
            }.withRenderingMode(.alwaysOriginal)
        }
        let image = UIImage(systemName: listSymbol)
        guard let uiColor else { return image }
        return image?.withTintColor(uiColor, renderingMode: .alwaysOriginal)
    }
}

/// A folder's icon at the size of the surrounding text: its emoji, or its
/// symbol in its color (the tint for an uncolored folder).
struct FolderIcon: View {
    let appearance: FolderAppearance

    var body: some View {
        if let emoji = appearance.emoji {
            Text(verbatim: emoji)
        } else if let tint = appearance.tint {
            Image(systemName: appearance.listSymbol).foregroundStyle(tint)
        } else {
            Image(systemName: appearance.listSymbol)
        }
    }
}

/// A folder's name with its icon, for lists. A plain folder is the same
/// `Label(name, systemImage: "folder")` as before colors and icons.
struct FolderLabel: View {
    let name: String
    let appearance: FolderAppearance

    init(_ folder: Folder) {
        name = folder.name
        appearance = FolderAppearance(folder)
    }

    init(name: String, appearance: FolderAppearance) {
        self.name = name
        self.appearance = appearance
    }

    var body: some View {
        if appearance.isPlain {
            Label(name, systemImage: "folder")
        } else {
            Label {
                Text(verbatim: name)
            } icon: {
                FolderIcon(appearance: appearance)
            }
        }
    }
}

/// The large picture on a folder card: the icon on a rounded tile, tinted in
/// the folder's color. A plain folder is the blue filled folder on gray.
struct FolderTile: View {
    let appearance: FolderAppearance

    var body: some View {
        Group {
            if let emoji = appearance.emoji {
                Text(verbatim: emoji)
                    .font(.system(size: 60))
            } else if let symbol = appearance.symbol {
                Image(systemName: symbol)
                    .symbolVariant(.fill)
                    .font(.system(size: 54))
                    .foregroundStyle(appearance.tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.tint))
            } else {
                Image(systemName: "folder.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(appearance.tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.tint))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .aspectRatio(4 / 3, contentMode: .fit)
        .background(background, in: .rect(cornerRadius: 12))
    }

    private var background: AnyShapeStyle {
        if let tint = appearance.tint { AnyShapeStyle(tint.opacity(0.18)) } else { AnyShapeStyle(.quaternary.opacity(0.5)) }
    }
}

// MARK: - Customize sheet

/// "Customize Folder": a color (12 presets, any other color, or none) and an
/// icon (a searchable symbol, an emoji, or none), with a live preview.
/// Saves once, on Done.
struct FolderStyleEditor: View {
    let folder: Folder
    let onSave: (String?, LibraryIcon?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var color: String?
    @State private var icon: LibraryIcon?
    @State private var query = ""

    init(folder: Folder, onSave: @escaping (String?, LibraryIcon?) -> Void) {
        self.folder = folder
        self.onSave = onSave
        _color = State(initialValue: folder.color)
        _icon = State(initialValue: folder.icon)
    }

    private var appearance: FolderAppearance { FolderAppearance(color: color, icon: icon) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    preview
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("색")
                        colorChoices
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("아이콘")
                        iconChoices
                    }
                }
                .padding(24)
            }
            .navigationTitle("폴더 꾸미기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onSave(appearance.color, icon(for: appearance))
                        dismiss()
                    }
                }
            }
        }
    }

    /// The icon to store: only what the appearance can show.
    private func icon(for appearance: FolderAppearance) -> LibraryIcon? {
        if let emoji = appearance.emoji { return .emoji(emoji) }
        if let symbol = appearance.symbol { return .symbol(symbol) }
        return nil
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.headline)
    }

    // MARK: Preview

    private var preview: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                FolderTile(appearance: appearance)
                    .frame(width: 160)
                Text(verbatim: folder.name)
                    .font(.headline)
                    .lineLimit(1)
                    .frame(width: 160, alignment: .leading)
            }
            FolderLabel(name: folder.name, appearance: appearance)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("미리 보기"))
    }

    // MARK: Color

    private var colorChoices: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40, maximum: 44), spacing: 12)], alignment: .leading, spacing: 12) {
            Button { color = nil } label: {
                swatch(selected: color == nil) {
                    Circle().strokeBorder(.secondary, lineWidth: 1.5)
                        .overlay { Image(systemName: "slash.circle").font(.title3).foregroundStyle(.secondary) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("색 없음"))
            .accessibilityAddTraits(color == nil ? .isSelected : [])

            ForEach(FolderColorPreset.allCases) { preset in
                let selected = color == preset.hex
                Button { color = preset.hex } label: {
                    swatch(selected: selected) {
                        Circle().fill(Color(uiColor: UIColor(hexRGBA: preset.hex) ?? .gray))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }

            // Any other color (eyedropper and hex in the system picker);
            // ringed while a color outside the presets is in use.
            let custom = color != nil && !FolderColorPreset.allCases.contains { $0.hex == color }
            ColorPicker("직접 고르기", selection: Binding(
                get: { Color(uiColor: appearance.uiColor ?? .systemBlue) },
                set: { color = UIColor($0).hexRGBA }
            ), supportsOpacity: false)
            .labelsHidden()
            .frame(width: 34, height: 34)
            .padding(3)
            .overlay {
                if custom { Circle().strokeBorder(Color.accentColor, lineWidth: 2.5).allowsHitTesting(false) }
            }
            .accessibilityLabel(Text("사용자 지정 색"))
        }
    }

    private func swatch(selected: Bool, @ViewBuilder fill: () -> some View) -> some View {
        fill()
            .frame(width: 34, height: 34)
            .padding(3)
            .overlay { if selected { Circle().strokeBorder(Color.accentColor, lineWidth: 2.5) } }
            .contentShape(.circle)
    }

    // MARK: Icon

    private var iconChoices: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Button { icon = nil } label: {
                    Label("기본 아이콘", systemImage: "folder")
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                        .overlay {
                            if appearance.symbol == nil && appearance.emoji == nil {
                                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2.5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(appearance.symbol == nil && appearance.emoji == nil ? .isSelected : [])

                EmojiField(emoji: appearance.emoji) { icon = .emoji($0) }
                    .frame(width: 120, height: 44)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                    .overlay {
                        if appearance.emoji != nil {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2.5)
                                .allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel(Text("이모지"))
            }

            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("아이콘 검색", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("지우기"))
                }
            }
            .padding(10)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))

            let groups = LibraryIconCatalog.search(query)
            if groups.isEmpty {
                Text("일치하는 아이콘이 없습니다")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
            ForEach(groups, id: \.category) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.category.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 48), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(group.items, id: \.symbol) { entry in
                            symbolButton(entry.symbol)
                        }
                    }
                }
            }
        }
    }

    private func symbolButton(_ symbol: String) -> some View {
        let selected = appearance.symbol == symbol
        let tint = appearance.tint ?? .accentColor
        return Button { icon = .symbol(symbol) } label: {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 44, height: 44)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? AnyShapeStyle(tint) : AnyShapeStyle(.quaternary.opacity(0.4)), in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: symbol))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A text field that opens the emoji keyboard and keeps one emoji: typing
/// another replaces it; anything that isn't an emoji is ignored.
private struct EmojiField: UIViewRepresentable {
    let emoji: String?
    let onPick: (String) -> Void

    func makeUIView(context: Context) -> EmojiTextField {
        let field = EmojiTextField()
        field.font = .systemFont(ofSize: 26)
        field.textAlignment = .center
        field.placeholder = String(localized: "이모지")
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = .done
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.text = emoji
        return field
    }

    func updateUIView(_ field: EmojiTextField, context: Context) {
        context.coordinator.onPick = onPick
        if field.text != (emoji ?? "") { field.text = emoji }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var onPick: (String) -> Void

        init(onPick: @escaping (String) -> Void) {
            self.onPick = onPick
        }

        @objc func changed(_ field: UITextField) {
            if let emoji = LibraryIcon.emoji(in: field.text ?? "") {
                field.text = emoji
                onPick(emoji)
            } else {
                field.text = ""
            }
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            return true
        }
    }
}

/// Asks for the emoji keyboard when it's one of the user's keyboards.
final class EmojiTextField: UITextField {
    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
    }
}
