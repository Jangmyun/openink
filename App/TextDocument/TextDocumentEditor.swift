import OpenInkCore
import SwiftUI
import UIKit

/// What a paragraph of the text view is: its block id and style. Stored as an
/// attribute over the whole paragraph, its line break included.
final class ParagraphInfo: NSObject {
    let id: BlockID
    let style: TextStyle
    let indent: Int
    let checked: Bool

    init(id: BlockID = BlockID(), style: TextStyle = .paragraph, indent: Int = 0, checked: Bool = false) {
        self.id = id
        self.style = style
        self.indent = indent
        self.checked = checked
    }

    func with(id: BlockID? = nil, style: TextStyle? = nil, indent: Int? = nil, checked: Bool? = nil) -> ParagraphInfo {
        ParagraphInfo(id: id ?? self.id, style: style ?? self.style, indent: indent ?? self.indent, checked: checked ?? self.checked)
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? ParagraphInfo else { return false }
        return id == other.id && style == other.style && indent == other.indent && checked == other.checked
    }

    override var hash: Int { id.hashValue }
}

extension NSAttributedString.Key {
    static let openInkParagraph = NSAttributedString.Key("OpenInkParagraph")
    /// The run's marks, as a sorted, comma-separated list of `TextMark` names.
    static let openInkMarks = NSAttributedString.Key("OpenInkMarks")
    /// A list item's marker ("•", "2.", "☐"), drawn by `ListMarkerFragment`, not part of the text.
    static let openInkMarker = NSAttributedString.Key("OpenInkMarker")
}

/// Converts between a document's text blocks and the text view's attributed text.
@MainActor
enum DocumentText {
    static func baseFont(_ style: TextStyle) -> UIFont {
        func bold(_ textStyle: UIFont.TextStyle) -> UIFont {
            let font = UIFont.preferredFont(forTextStyle: textStyle)
            return UIFont(descriptor: font.fontDescriptor.withSymbolicTraits(.traitBold) ?? font.fontDescriptor, size: 0)
        }
        switch style {
        case .heading1: return bold(.title1)
        case .heading2: return bold(.title2)
        case .heading3: return bold(.title3)
        case .code: return UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: 15, weight: .regular))
        default: return UIFont.preferredFont(forTextStyle: .body)
        }
    }

    static func font(_ style: TextStyle, marks: Set<TextMark>) -> UIFont {
        var font = baseFont(style)
        if marks.contains(.code) {
            font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: font.pointSize * 0.9, weight: .regular))
        }
        var traits = font.fontDescriptor.symbolicTraits
        if marks.contains(.bold) { traits.insert(.traitBold) }
        if marks.contains(.italic) || style == .quote { traits.insert(.traitItalic) }
        if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) { font = UIFont(descriptor: descriptor, size: 0) }
        return font
    }

    /// The marker drawn before each list item ("•", "3.", "☐"), counted per level; nil for other paragraphs.
    /// UIKit's `NSTextList` isn't used: on Return it inserts marker text into the paragraph.
    static func markers(_ infos: [ParagraphInfo]) -> [String?] {
        var counters: [Int: Int] = [:]
        return infos.map { info in
            guard info.style.isListItem else { counters = [:]; return nil }
            counters = counters.filter { $0.key <= info.indent }
            switch info.style {
            case .bullet: counters[info.indent] = nil; return info.indent % 2 == 0 ? "•" : "◦"
            case .checklist: counters[info.indent] = nil; return info.checked ? "☑" : "☐"
            case .numbered:
                let number = (counters[info.indent] ?? 0) + 1
                counters[info.indent] = number
                return "\(number)."
            default: return nil
            }
        }
    }

    /// Puts each list item's marker on its paragraph (line break included), changing only what differs.
    static func stampMarkers(_ text: NSMutableAttributedString, _ paragraphs: [(range: NSRange, info: ParagraphInfo, fresh: Bool)]) {
        for (paragraph, marker) in zip(paragraphs, markers(paragraphs.map(\.info))) {
            let full = NSRange(location: paragraph.range.location,
                               length: min(paragraph.range.length + 1, text.length - paragraph.range.location))
            guard full.length > 0 else { continue }
            var effective = NSRange()
            let current = text.attribute(.openInkMarker, at: full.location, effectiveRange: &effective) as? String
            if current == marker, NSLocationInRange(NSMaxRange(full) - 1, effective) { continue }
            if let marker { text.addAttribute(.openInkMarker, value: marker, range: full) }
            else { text.removeAttribute(.openInkMarker, range: full) }
        }
    }

    static func paragraphStyle(_ info: ParagraphInfo) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let indent = CGFloat(info.indent) * 24
        if info.style.isListItem {
            style.headIndent = indent + 28
            style.firstLineHeadIndent = indent + 28
        } else if info.style == .quote {
            style.headIndent = 20
            style.firstLineHeadIndent = 20
        }
        switch info.style {
        case .heading1, .heading2, .heading3: style.paragraphSpacingBefore = 10; style.paragraphSpacing = 4
        default: style.paragraphSpacing = 6
        }
        return style
    }

    static func attributes(_ info: ParagraphInfo, marks: Set<TextMark>, link: String?) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .openInkParagraph: info,
            .font: font(info.style, marks: marks),
            .paragraphStyle: paragraphStyle(info),
            .foregroundColor: info.style == .quote ? UIColor.secondaryLabel
                : (info.style == .checklist && info.checked ? UIColor.secondaryLabel : UIColor.label),
        ]
        if !marks.isEmpty { attributes[.openInkMarks] = marks.map(\.rawValue).sorted().joined(separator: ",") }
        if marks.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if marks.contains(.strike) || (info.style == .checklist && info.checked) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if marks.contains(.highlight) { attributes[.backgroundColor] = UIColor.systemYellow.withAlphaComponent(0.35) }
        if info.style == .code || marks.contains(.code) { attributes[.backgroundColor] = UIColor.secondarySystemFill }
        if let link, let url = URL(string: link) { attributes[.link] = url }
        return attributes
    }

    static func marks(in attributes: [NSAttributedString.Key: Any]) -> Set<TextMark> {
        guard let names = attributes[.openInkMarks] as? String else { return [] }
        return Set(names.split(separator: ",").compactMap { TextMark(rawValue: String($0)) })
    }

    /// The text blocks as attributed text, one paragraph per block.
    static func attributedText(_ items: [DocumentItem]) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let blocks = items.filter {
            switch $0.content {
            case .textBlock, .sketch, .table: true
            default: false
            }
        }
        for (index, item) in blocks.enumerated() {
            let info: ParagraphInfo
            switch item.content {
            case .textBlock(let block):
                info = ParagraphInfo(id: item.id, style: block.style, indent: block.indent, checked: block.checked)
                for run in block.runs {
                    text.append(NSAttributedString(string: run.text, attributes: attributes(info, marks: run.marks, link: run.link)))
                }
            case .sketch, .table:
                info = ParagraphInfo(id: item.id)
                let attachment: NSTextAttachment = if case .sketch(let sketch) = item.content {
                    SketchAttachment(blockID: item.id, sketch: sketch)
                } else if case .table(let table) = item.content {
                    TableAttachment(blockID: item.id, table: table)
                } else {
                    NSTextAttachment()
                }
                let strip = NSMutableAttributedString(attachment: attachment)
                strip.addAttributes(attributes(info, marks: [], link: nil), range: NSRange(location: 0, length: strip.length))
                text.append(strip)
            default:
                continue
            }
            if index < blocks.count - 1 {
                text.append(NSAttributedString(string: "\n", attributes: attributes(info, marks: [], link: nil)))
            }
        }
        return text
    }

    /// Makes `storage` hold `text`, replacing only the characters that differ and then
    /// setting every attribute run.
    static func replaceContents(of storage: NSTextStorage, with text: NSAttributedString) {
        let old = storage.string as NSString, new = text.string as NSString
        let shorter = min(old.length, new.length)
        var prefix = 0
        while prefix < shorter, old.character(at: prefix) == new.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < shorter - prefix, old.character(at: old.length - 1 - suffix) == new.character(at: new.length - 1 - suffix) { suffix += 1 }
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: prefix, length: old.length - prefix - suffix),
                                  with: text.attributedSubstring(from: NSRange(location: prefix, length: new.length - prefix - suffix)))
        text.enumerateAttributes(in: NSRange(location: 0, length: new.length)) { attributes, range, _ in
            storage.setAttributes(attributes, range: range)
        }
        storage.endEditing()
    }

    /// The paragraphs touching `range`, with two more paragraphs on each side: where an edit
    /// there can change paragraph attributes (a split, a join, a restyle).
    static func window(in text: NSAttributedString, around range: NSRange) -> NSRange {
        let string = text.string as NSString
        let length = string.length
        guard length > 0 else { return NSRange(location: 0, length: 0) }
        let clamped = NSRange(location: min(range.location, length), length: min(range.length, length - min(range.location, length)))
        var window = string.paragraphRange(for: clamped)
        for _ in 0..<2 {
            if window.location > 0 { window = NSUnionRange(window, string.paragraphRange(for: NSRange(location: window.location - 1, length: 0))) }
            if NSMaxRange(window) < length { window = NSUnionRange(window, string.paragraphRange(for: NSRange(location: NSMaxRange(window), length: 0))) }
        }
        return window
    }

    /// The smallest range outside which `a` and `b` (the same characters) have the same
    /// attributes; nil when they have the same attributes everywhere.
    static func attributeDifference(_ a: NSAttributedString, _ b: NSAttributedString) -> NSRange? {
        let length = a.length
        guard length == b.length else { return NSRange(location: 0, length: length) }
        func differ(_ index: Int) -> (Bool, NSRange, NSRange) {
            var ra = NSRange(), rb = NSRange()
            let x = a.attributes(at: index, effectiveRange: &ra) as NSDictionary
            let y = b.attributes(at: index, effectiveRange: &rb)
            return (!x.isEqual(to: y), ra, rb)
        }
        var first = -1, index = 0
        while index < length {
            let (different, ra, rb) = differ(index)
            if different { first = index; break }
            index = min(NSMaxRange(ra), NSMaxRange(rb))
        }
        guard first >= 0 else { return nil }
        var last = first
        index = length - 1
        while index > first {
            let (different, ra, rb) = differ(index)
            if different { last = index; break }
            index = max(ra.location, rb.location) - 1
        }
        return NSRange(location: first, length: last - first + 1)
    }

    /// The override that keeps a trailing empty paragraph's id and style when `items` are
    /// loaded into the text view (`text` being their attributed text): it has no characters
    /// of its own, and would otherwise get a new id from the line break before it.
    static func trailingOverride(_ items: [DocumentItem], in text: NSAttributedString) -> (location: Int, info: ParagraphInfo)? {
        let blocks = items.filter {
            switch $0.content {
            case .textBlock, .sketch, .table: true
            default: false
            }
        }
        guard let last = blocks.last, case .textBlock(let block) = last.content, block.text.isEmpty else { return nil }
        return (text.length, ParagraphInfo(id: last.id, style: block.style, indent: block.indent, checked: block.checked))
    }

    /// The paragraphs of `text`: range (without the line break) and info. A paragraph
    /// with no info, or one repeating an earlier paragraph's id (split by Return), gets a new id.
    static func paragraphs(of text: NSAttributedString, typing: ParagraphInfo?,
                           override: (location: Int, info: ParagraphInfo)? = nil) -> [(range: NSRange, info: ParagraphInfo, fresh: Bool)] {
        let string = text.string as NSString
        var result: [(NSRange, ParagraphInfo, Bool)] = []
        var seen: Set<BlockID> = []
        var location = 0
        let length = string.length
        // Where each strip or table is: only the paragraph holding it may have its id.
        var blockAt: [BlockID: Int] = [:]
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: length)) { value, range, _ in
            guard let block = value as? DocumentBlockAttachment else { return }
            for index in range.location..<NSMaxRange(range) where string.character(at: index) == 0xFFFC { blockAt[block.blockID] = index }
        }
        while location <= length {
            // The text ends in a paragraph only when it is empty or ends with a line break.
            if location == length, length > 0, string.character(at: length - 1) != 10 { break }
            let full = location < length ? string.paragraphRange(for: NSRange(location: location, length: 0))
                                         : NSRange(location: length, length: 0)
            var range = full
            if range.length > 0, string.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
            // Characters typed at the start of a paragraph (or none yet) may carry no info:
            // then the paragraph continues the one before it (its line break holds that info).
            func infoAt(_ index: Int) -> ParagraphInfo? {
                index >= 0 && index < text.length ? text.attribute(.openInkParagraph, at: index, effectiveRange: nil) as? ParagraphInfo : nil
            }
            // Composed text (marked, then committed) can come with no info at all: then the
            // paragraph's own line break, unless that is the one before's (a split), says which.
            var lineBreakInfo: ParagraphInfo?
            if full.length > 1, string.character(at: NSMaxRange(full) - 1) == 10, let own = infoAt(NSMaxRange(full) - 1),
               !seen.contains(own.id) { lineBreakInfo = own }
            var info = infoAt(full.location) ?? lineBreakInfo ?? infoAt(full.location - 1) ?? typing ?? ParagraphInfo()
            if let override, override.location == full.location { info = override.info }
            // Text typed at a paragraph's start takes the paragraph before's attributes; its
            // line break (or last character) still says which paragraph it is.
            // Text typed or put back next to a strip can take its paragraph attributes, id
            // included: a paragraph without the strip is another block.
            // Likewise the empty last paragraph's id, kept in the override, is that paragraph's only.
            func taken(_ id: BlockID) -> Bool {
                seen.contains(id) || blockAt[id].map { !NSLocationInRange($0, full) } ?? false
                    || (override.map { $0.info.id == id && $0.location != full.location } ?? false)
            }
            if taken(info.id), full.length > 1, let own = infoAt(NSMaxRange(full) - 1), !taken(own.id) {
                info = own
            }
            var fresh = false
            if taken(info.id) {
                // The second half of a split: a new block; after a heading, a plain paragraph.
                let style: TextStyle = [.heading1, .heading2, .heading3].contains(info.style) ? .paragraph : info.style
                info = info.with(id: BlockID(), style: style, checked: false)
                fresh = true
            }
            seen.insert(info.id)
            result.append((range, info, fresh))
            if full.length == 0 { break }
            location = NSMaxRange(full)
        }
        return result
    }

    /// The text view's content as document items.
    static func items(of text: NSAttributedString, typing: ParagraphInfo?,
                      override: (location: Int, info: ParagraphInfo)? = nil) -> [DocumentItem] {
        paragraphs(of: text, typing: typing, override: override).flatMap { paragraph -> [DocumentItem] in
            // Sketch strips become their own blocks; text typed beside one stays a paragraph after it.
            var sketches: [DocumentItem] = []
            var runs: [TextRun] = []
            if paragraph.range.length > 0 {
                text.enumerateAttributes(in: paragraph.range) { attributes, range, _ in
                    if let block = attributes[.attachment] as? DocumentBlockAttachment {
                        sketches.append(DocumentItem(id: block.blockID, content: block.blockContent))
                        return
                    }
                    let link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
                    let string = text.attributedSubstring(from: range).string.replacingOccurrences(of: "\u{FFFC}", with: "")
                    runs.append(TextRun(string, marks: marks(in: attributes), link: link))
                }
            }
            let info = paragraph.info
            let paragraphItem = DocumentItem(id: info.id, content: .textBlock(TextBlockContent(info.style, runs: runs, indent: info.indent, checked: info.checked)))
            if sketches.isEmpty { return [paragraphItem] }
            let rest = TextBlockContent(info.style, runs: runs, indent: info.indent, checked: info.checked)
            let restID = sketches.contains { $0.id == info.id } ? info.id.companion : info.id
            return sketches + (rest.text.isEmpty ? [] : [DocumentItem(id: restID, content: .textBlock(rest))])
        }
    }
}

/// The attributes of part of the text (its characters too, to check), which undo puts back
/// in place: only the paragraphs an edit touched, not the whole document.
@MainActor
final class AttributeSnapshot {
    /// Where, in a text of `length` characters.
    let range: NSRange
    let length: Int
    let text: NSAttributedString

    init(of source: NSAttributedString, range: NSRange) {
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: source.length))
        self.range = NSRange(location: min(range.location, source.length), length: clamped.length)
        length = source.length
        text = source.attributedSubstring(from: self.range)
        #if DEBUG
        var bytes = text.length * 2 + 64
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in bytes += attributes.count * 48 }
        self.bytes = bytes
        Self.liveBytes += bytes
        #endif
    }

    /// Where the snapshot's characters are in `storage`: in place, or (when the text view's
    /// own step changed the length, e.g. merged typing) as far from the end; nil when not there.
    func location(in storage: NSTextStorage) -> Int? {
        let at = storage.length == length ? range.location : storage.length - (length - range.location)
        guard at >= 0, at + range.length <= storage.length,
              (storage.string as NSString).substring(with: NSRange(location: at, length: range.length)) == text.string else { return nil }
        return at
    }

    /// The attributes in the same place now (for redo).
    func counterpart(in storage: NSTextStorage) -> AttributeSnapshot {
        let at = location(in: storage) ?? min(range.location, storage.length)
        return AttributeSnapshot(of: storage, range: NSRange(location: at, length: range.length))
    }

    /// Puts the attributes back, changing no characters — unless the text view's own step
    /// didn't put back what it changed (composed text driven without the keyboard): then the
    /// part between the unchanged start and end is put back as the snapshot has it.
    func restore(in storage: NSTextStorage) {
        guard let at = location(in: storage) else {
            let tail = length - NSMaxRange(range)
            let middle = NSRange(location: range.location, length: storage.length - tail - range.location)
            guard storage.length != length, middle.length >= 0, range.location <= storage.length else { return }
            storage.replaceCharacters(in: middle, with: text)
            return
        }
        guard range.length > 0 else { return }
        storage.beginEditing()
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, run, _ in
            storage.setAttributes(attributes, range: NSRange(location: at + run.location, length: run.length))
        }
        storage.endEditing()
    }

    #if DEBUG
    /// Bytes kept by live snapshots (debug measure), roughly.
    nonisolated(unsafe) static var liveBytes = 0
    static let wholeForDebug = ProcessInfo.processInfo.arguments.contains("-debugUndoWholeSnapshots")
    private nonisolated let bytes: Int
    deinit { Self.liveBytes -= bytes }
    #endif
}

/// The text view of a document (TextKit 2), bridged to SwiftUI.
struct DocumentTextView: UIViewRepresentable {
    let model: TextDocumentModel
    /// Gives the debug check and the format menu the coordinator.
    var onReady: (DocumentTextView.Coordinator) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> UITextView {
        let view = DocumentUITextView(usingTextLayoutManager: true)
        view.delegate = context.coordinator
        view.backgroundColor = .systemBackground
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.textContainerInset = UIEdgeInsets(top: 24, left: 32, bottom: 200, right: 32)
        view.allowsEditingTextAttributes = false
        view.adjustsFontForContentSizeCategory = true
        // Apple's Writing Tools (0033): a system feature, on-device; absent where Apple
        // Intelligence isn't available, where this setting does nothing. Plain-text results
        // only, so a rewrite can't bring fonts the document model doesn't have.
        view.writingToolsBehavior = .complete
        view.allowedWritingToolsResultOptions = [.plainText]
        view.textLayoutManager?.delegate = context.coordinator.markerLayout
        context.coordinator.textView = view
        // Undo steps keep attributes of the paragraphs they touched: a bounded history.
        if let undoManager = view.undoManager, undoManager.levelsOfUndo == 0 { undoManager.levelsOfUndo = 200 }
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.storageDidProcessEditing(_:)),
                                               name: NSTextStorage.didProcessEditingNotification, object: view.textStorage)
        context.coordinator.load()
        model.flushEditor = { [weak coordinator = context.coordinator] in coordinator?.flush() }
        onReady(context.coordinator)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if context.coordinator.loadedRevision != model.revision { context.coordinator.load() }
        Task { @MainActor [coordinator = context.coordinator] in coordinator.layoutSketches() }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        let model: TextDocumentModel
        weak var textView: UITextView?
        let markerLayout = ListMarkerLayout()
        var loadedRevision = -1

        init(model: TextDocumentModel) {
            self.model = model
        }

        func load() {
            guard let textView else { return }
            let selection = textView.selectedRange
            defer {
                // A reload after a merge keeps the cursor where it was.
                let length = textView.textStorage.length
                textView.selectedRange = NSRange(location: min(selection.location, length),
                                                 length: max(0, min(selection.length, length - min(selection.location, length))))
            }
            loadedRevision = model.revision
            let items = model.note.documentItems
            let text = NSMutableAttributedString(attributedString: DocumentText.attributedText(items))
            DocumentText.stampMarkers(text, DocumentText.paragraphs(of: text, typing: nil))
            textView.attributedText = text
            emptyOverride = DocumentText.trailingOverride(items, in: text)
            watchSketches()
            Task { @MainActor [weak self] in self?.layoutSketches() }
            let lastInfo = items.last.map { item -> ParagraphInfo in
                if case .textBlock(let block) = item.content {
                    return ParagraphInfo(id: item.id, style: block.style, indent: block.indent, checked: block.checked)
                }
                return ParagraphInfo()
            } ?? ParagraphInfo()
            textView.typingAttributes = DocumentText.attributes(lastInfo, marks: [], link: nil)
        }

        /// The style given to an empty paragraph (it has no characters to hold it yet),
        /// by where it starts. The text view gives the next typed characters the previous
        /// paragraph's attributes, so this wins until the paragraph has text.
        private var emptyOverride: (location: Int, info: ParagraphInfo)?

        /// Keeps `emptyOverride` on its paragraph when text before it changes (typing, undo,
        /// a merge), and drops it when its paragraph is edited away.
        @objc func storageDidProcessEditing(_ notification: Notification) {
            guard let storage = notification.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters),
                  let override = emptyOverride else { return }
            let start = storage.editedRange.location
            let oldEnd = NSMaxRange(storage.editedRange) - storage.changeInLength
            if start < override.location, oldEnd <= override.location {
                emptyOverride = (override.location + storage.changeInLength, override.info)
            } else if start < override.location || (start == override.location && oldEnd > start) {
                emptyOverride = nil
            }
        }

        private var typingInfo: ParagraphInfo? { textView?.typingAttributes[.openInkParagraph] as? ParagraphInfo }

        /// The paragraph holding the cursor.
        private func currentParagraph() -> (range: NSRange, info: ParagraphInfo, fresh: Bool)? {
            guard let textView else { return nil }
            let cursor = textView.selectedRange.location
            return DocumentText.paragraphs(of: textView.attributedText, typing: typingInfo, override: emptyOverride)
                .last { $0.range.location <= cursor }
        }

        // MARK: Typing

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // Undo and redo put back text as it was: never refuse or rewrite it (a Return put
            // back on an empty list item would end the list instead, and the text stay short).
            if performing || textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true { return true }
            // Paragraphs end in "\n" only: pasted "\r\n", "\r" and U+2029 would stay inside a
            // block's text and split it into new paragraphs on the next load.
            if text.contains(where: { $0 == "\r" || $0 == "\r\n" || $0 == "\u{2029}" }),
               let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
               let end = textView.position(from: start, offset: range.length),
               let textRange = textView.textRange(from: start, to: end) {
                let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
                // The text view doesn't ask again for its own `replace`: keep the attributes here.
                keepAttributes(around: range, inserting: normalized)
                textView.replace(textRange, withText: normalized)
                return false
            }
            // Return on an empty list item or quote ends the list.
            if text == "\n", range.length == 0, let paragraph = currentParagraph(), paragraph.range.length == 0,
               paragraph.info.style.isListItem || paragraph.info.style == .quote {
                apply(paragraph.info.with(style: .paragraph, indent: 0, checked: false), to: paragraph.range, undoName: nil)
                return false
            }
            // The text view's undo and redo put characters back without their paragraph style
            // and marks (and typing can restyle its whole paragraph): keep the attributes
            // around the edit (see `textDidChange`); while composing, before its first step only.
            keepAttributes(around: range, inserting: text)
            return true
        }

        /// Before the text view changes `range` to `text`: keeps the attributes around it for
        /// undo, and marks the edit so the attributes after it are kept too.
        private func keepAttributes(around range: NSRange, inserting text: String) {
            guard let textView, textView.undoManager?.isUndoing == false, textView.undoManager?.isRedoing == false else { return }
            let inserted = (text as NSString).length
            if !attributesAfterEdit || textView.markedTextRange == nil {
                registerUndo(restoring: AttributeSnapshot(of: textView.textStorage, range: DocumentText.window(in: textView.textStorage, around: range)),
                             selection: textView.selectedRange, override: emptyOverride, name: nil)
                editedRange = NSRange(location: range.location, length: inserted)
            } else {
                editedRange = NSUnionRange(editedRange, NSRange(location: range.location, length: inserted))
            }
            attributesAfterEdit = true
        }

        /// Set when the text view is about to edit the text, the attributes before it
        /// registered; the attributes after it are registered once the edit is done. Undo
        /// then runs: the attributes after (as they were), the text view's own step (the
        /// characters), the attributes before — and redo the reverse.
        private var attributesAfterEdit = false
        /// Where that edit put its characters (the attributes after it are kept around there).
        private var editedRange = NSRange()

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            if case .textAttachment(let attachment) = textItem.content, let table = attachment as? TableAttachment {
                return UIAction { [weak self] _ in self?.onEditTable?(table.blockID, table.table) }
            }
            return defaultAction
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            flush()
        }

        /// Commits text still being composed (Korean input) and hands everything to the model.
        func flush() {
            guard let textView else { return }
            if textView.markedTextRange != nil { textView.unmarkText() }
            textDidChange()
        }

        // MARK: Writing Tools

        /// True while a Writing Tools session edits the text: its edits are taken in at the end,
        /// like composed text, and nothing is saved halfway.
        private(set) var writingToolsActive = false
        private var itemsBeforeWritingTools: [DocumentItem] = []

        func textViewWritingToolsWillBegin(_ textView: UITextView) {
            textDidChange()
            writingToolsActive = true
            itemsBeforeWritingTools = model.note.documentItems
        }

        func textViewWritingToolsDidEnd(_ textView: UITextView) {
            writingToolsActive = false
            finishWritingTools()
        }

        /// Sketch strips and tables are left out of what Writing Tools reads and rewrites.
        func textView(_ textView: UITextView, writingToolsIgnoredRangesInEnclosingRange enclosingRange: NSRange) -> [NSValue] {
            var ranges: [NSValue] = []
            textView.textStorage.enumerateAttribute(.attachment, in: enclosingRange) { value, range, _ in
                if value is DocumentBlockAttachment { ranges.append(NSValue(range: range)) }
            }
            return ranges
        }

        /// Takes in the rewritten text; a strip or table the rewrite dropped anyway is put
        /// back after the block it followed, and the text view is rebuilt from the model.
        private func finishWritingTools() {
            guard let textView else { return }
            let before = itemsBeforeWritingTools
            itemsBeforeWritingTools = []
            // A rewrite over a strip's place takes its attributes: drop the attachment from it,
            // so the strip counts as dropped and is put back.
            dropStrayAttachments()
            var items = DocumentText.items(of: textView.attributedText, typing: typingInfo, override: emptyOverride)
            var restored = false
            func isBlock(_ item: DocumentItem) -> Bool {
                switch item.content {
                case .sketch, .table: true
                default: false
                }
            }
            for (index, item) in before.enumerated() where isBlock(item) {
                guard !items.contains(where: { $0.id == item.id && isBlock($0) }) else { continue }
                // A rewrite over the strip's place takes its paragraph attributes, its id
                // included: that text is another block.
                if let taken = items.firstIndex(where: { $0.id == item.id }) {
                    items[taken] = DocumentItem(id: BlockID(), content: items[taken].content)
                }
                let anchor = before[..<index].reversed().first { previous in items.contains { $0.id == previous.id } }
                let at = anchor.flatMap { previous in items.firstIndex { $0.id == previous.id } }.map { $0 + 1 } ?? 0
                items.insert(item, at: at)
                restored = true
            }
            if restored {
                model.update(items)
                load()
            } else {
                textDidChange()
            }
            model.saveNow()
        }

        func textViewDidChange(_ textView: UITextView) {
            textDidChange()
        }

        /// After an edit: typed shortcuts, consistent paragraph attributes, the model updated.
        func textDidChange() {
            guard let textView, textView.markedTextRange == nil, !writingToolsActive, !performing else { return }
            let storage = textView.textStorage
            // Undo and redo put back text as it was: no shortcuts or new line breaks then,
            // which would also change the text in the middle of an undo.
            let replaying = textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true
            if !replaying { separateBlocks() }
            var paragraphs = DocumentText.paragraphs(of: textView.attributedText, typing: typingInfo, override: emptyOverride)
            let cursor = textView.selectedRange.location
            // An empty last paragraph has no characters to hold its id and style: keep them here.
            // (Any other empty paragraph has its line break; taking the one override from the
            // last paragraph would give that one a new id.)
            if let empty = paragraphs.last(where: { $0.range.location <= cursor }), empty.range.length == 0,
               empty.range.location == storage.length, emptyOverride?.location != empty.range.location || empty.fresh {
                emptyOverride = (empty.range.location, empty.info)
                paragraphs = DocumentText.paragraphs(of: textView.attributedText, typing: typingInfo, override: emptyOverride)
            }
            if !replaying, let current = paragraphs.last(where: { $0.range.location <= cursor }), current.info.style == .paragraph {
                let text = (textView.text as NSString).substring(with: current.range)
                if let shortcut = TextBlockContent.shortcut(in: text),
                   cursor - current.range.location == text.utf16.count - shortcut.rest.utf16.count {
                    let prefix = NSRange(location: current.range.location, length: text.utf16.count - shortcut.rest.utf16.count)
                    let info = current.info.with(style: shortcut.style, checked: shortcut.checked)
                    perform(undoName: String(localized: "스타일"), characters: { edit(prefix, "") }) {
                        let range = NSRange(location: current.range.location, length: current.range.length - prefix.length)
                        restyle(range, info: info)
                        textView.selectedRange = NSRange(location: current.range.location, length: 0)
                        textView.typingAttributes = DocumentText.attributes(info, marks: [], link: nil)
                    }
                    if current.range.length == prefix.length { emptyOverride = (current.range.location, info) }
                    sync()
                    return
                }
            }
            // Paragraphs split by Return or joined by Backspace take one id and style each.
            storage.beginEditing()
            for paragraph in paragraphs {
                let full = NSRange(location: paragraph.range.location,
                                   length: min(paragraph.range.length + 1, storage.length - paragraph.range.location))
                guard full.length > 0 else { continue }
                var consistent = !paragraph.fresh
                if consistent {
                    storage.enumerateAttribute(.openInkParagraph, in: full) { value, _, stop in
                        if (value as? ParagraphInfo) !== paragraph.info { consistent = false; stop.pointee = true }
                    }
                }
                if !consistent { restyle(full, info: paragraph.info) }
            }
            storage.endEditing()
            if let override = emptyOverride, override.location > storage.length
                || paragraphs.contains(where: { $0.range.location == override.location && $0.range.length > 0 }) {
                emptyOverride = nil
            }
            if let current = paragraphs.last(where: { $0.range.location <= cursor }) {
                var typing = textView.typingAttributes
                for (key, value) in DocumentText.attributes(current.info, marks: DocumentText.marks(in: typing), link: nil) where key != .link {
                    typing[key] = value
                }
                typing[.openInkParagraph] = current.info
                textView.typingAttributes = typing
            }
            sync()
            if attributesAfterEdit {
                attributesAfterEdit = false
                let edited = NSIntersectionRange(editedRange, NSRange(location: 0, length: storage.length))
                let around = NSRange(location: min(editedRange.location, storage.length), length: edited.length)
                registerUndo(restoring: AttributeSnapshot(of: storage, range: DocumentText.window(in: storage, around: around)),
                             selection: textView.selectedRange, override: emptyOverride, name: nil)
            }
        }

        /// Text typed or rewritten next to a strip can take its attributes, the attachment
        /// included: only the placeholder character may hold it.
        private func dropStrayAttachments() {
            guard let storage = textView?.textStorage else { return }
            let string = storage.string as NSString
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard value != nil else { return }
                for index in range.location..<NSMaxRange(range) where string.character(at: index) != 0xFFFC {
                    storage.removeAttribute(.attachment, range: NSRange(location: index, length: 1))
                }
            }
        }

        /// Keeps each strip and table alone in its paragraph: text typed or pasted right
        /// before or after one (or joined to it by Backspace) gets a line break of its own,
        /// as one undo step. Otherwise the model would put that text after the block, in
        /// another order than the view shows.
        private func separateBlocks() {
            guard let textView else { return }
            let storage = textView.textStorage
            let string = storage.string as NSString
            dropStrayAttachments()
            var breaks: [(location: Int, attributes: [NSAttributedString.Key: Any])] = []
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard value is DocumentBlockAttachment else { return }
                let info = storage.attribute(.openInkParagraph, at: range.location, effectiveRange: nil) as? ParagraphInfo ?? ParagraphInfo()
                if range.location > 0, string.character(at: range.location - 1) != 10 {
                    let before = storage.attribute(.openInkParagraph, at: range.location - 1, effectiveRange: nil) as? ParagraphInfo ?? ParagraphInfo()
                    breaks.append((range.location, DocumentText.attributes(before, marks: [], link: nil)))
                }
                if NSMaxRange(range) < string.length, string.character(at: NSMaxRange(range)) != 10 {
                    breaks.append((NSMaxRange(range), DocumentText.attributes(info, marks: [], link: nil)))
                }
            }
            guard !breaks.isEmpty else { return }
            var selection = textView.selectedRange
            for item in breaks {
                if item.location < selection.location { selection.location += 1 }
                else if item.location < NSMaxRange(selection) { selection.length += 1 }
            }
            perform(undoName: nil, characters: {
                for item in breaks.reversed() { edit(NSRange(location: item.location, length: 0), "\n") }
            }) {
                for (index, item) in breaks.enumerated() {
                    storage.setAttributes(item.attributes, range: NSRange(location: item.location + index, length: 1))
                }
                textView.selectedRange = selection
            }
        }

        /// Saves a sketch's ink when it is drawn on.
        func watchSketches() {
            guard let storage = textView?.textStorage else { return }
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                (value as? SketchAttachment)?.onChange = { [weak self] _ in self?.sync() }
            }
        }

        /// Inserts an empty sketch strip after the paragraph holding the cursor, with an
        /// empty paragraph after it when it ends the document.
        func insertSketch(height: Double = SketchContent.defaultHeight) {
            let attachment = SketchAttachment(blockID: BlockID(), sketch: SketchContent(height: height))
            attachment.onChange = { [weak self] _ in self?.sync() }
            insertBlock(attachment, undoName: String(localized: "스케치"))
        }

        /// Inserts an empty 3 × 3 table with a header row after the paragraph holding the cursor.
        func insertTable() {
            var table = TableContent.empty(rows: 3, columns: 3, columnWidth: 160)
            table.hasHeader = true
            insertBlock(TableAttachment(blockID: BlockID(), table: table), undoName: String(localized: "표 삽입"))
        }

        /// Opens the table editor for the table at or next to the cursor.
        var onEditTable: ((BlockID, TableContent) -> Void)?

        func tableAtCursor() -> TableAttachment? {
            guard let textView else { return nil }
            let storage = textView.textStorage
            let selection = textView.selectedRange
            for index in [selection.location, selection.location - 1] where index >= 0 && index < storage.length {
                if let table = storage.attribute(.attachment, at: index, effectiveRange: nil) as? TableAttachment { return table }
            }
            var found: TableAttachment?
            if selection.length > 0 {
                storage.enumerateAttribute(.attachment, in: selection) { value, _, stop in
                    if let table = value as? TableAttachment { found = table; stop.pointee = true }
                }
            }
            return found
        }

        func editTable() {
            if let table = tableAtCursor() { onEditTable?(table.blockID, table.table) }
        }

        /// Puts the edited table in place of the old one (nil deletes it), as one undo step.
        func setTable(_ id: BlockID, _ table: TableContent?) {
            guard let textView else { return }
            let storage = textView.textStorage
            var found: NSRange?
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
                if (value as? TableAttachment)?.blockID == id { found = range; stop.pointee = true }
            }
            guard let range = found else { return }
            let string = storage.string as NSString
            var remove = range
            if NSMaxRange(range) < string.length, string.character(at: NSMaxRange(range)) == 10 {
                remove.length += 1
            } else if range.location > 0, string.character(at: range.location - 1) == 10 {
                remove.location -= 1
                remove.length += 1
            }
            perform(undoName: String(localized: table == nil ? "표 삭제" : "표 편집"), characters: {
                if table == nil { edit(remove, "") }
            }) {
                if let table {
                    storage.addAttribute(.attachment, value: TableAttachment(blockID: id, table: table), range: range)
                } else {
                    textView.selectedRange = NSRange(location: min(remove.location, storage.length), length: 0)
                }
            }
            sync()
        }

        /// Puts a block attachment in a paragraph of its own after the cursor's paragraph,
        /// with an empty paragraph after it when it ends the document. One undo step.
        private func insertBlock(_ attachment: NSTextAttachment & DocumentBlockAttachment, undoName: String) {
            guard let textView, let paragraph = currentParagraph() else { return }
            let storage = textView.textStorage
            let info = ParagraphInfo(id: attachment.blockID)
            let strip = NSMutableAttributedString(string: "\n", attributes: DocumentText.attributes(paragraph.info, marks: [], link: nil))
            let picture = NSMutableAttributedString(attachment: attachment)
            picture.addAttributes(DocumentText.attributes(info, marks: [], link: nil), range: NSRange(location: 0, length: picture.length))
            strip.append(picture)
            let end = NSMaxRange(paragraph.range)
            let atEnd = end >= storage.length
            if atEnd {
                strip.append(NSAttributedString(string: "\n", attributes: DocumentText.attributes(info, marks: [], link: nil)))
            }
            perform(undoName: undoName, characters: { edit(NSRange(location: end, length: 0), strip.string) }) {
                strip.enumerateAttributes(in: NSRange(location: 0, length: strip.length)) { attributes, range, _ in
                    storage.setAttributes(attributes, range: NSRange(location: end + range.location, length: range.length))
                }
                // Otherwise the paragraph's line break now ends the strip's paragraph: it takes
                // the strip's id here, in this undo step (later, outside it, undo would miss it).
                if !atEnd, end + strip.length < storage.length {
                    storage.setAttributes(DocumentText.attributes(info, marks: [], link: nil), range: NSRange(location: end + strip.length, length: 1))
                }
                if atEnd { emptyOverride = (end + strip.length, ParagraphInfo()) }
                textView.selectedRange = NSRange(location: min(end + strip.length + (atEnd ? 0 : 1), storage.length), length: 0)
            }
            sync()
        }

        /// A trailing empty paragraph has no characters to keep a new id in: pins it in the
        /// override, or every pass would give it another one.
        private func pinLastParagraph() {
            guard let storage = textView?.textStorage else { return }
            if let last = DocumentText.paragraphs(of: storage, typing: typingInfo, override: emptyOverride).last,
               last.range.length == 0, last.range.location == storage.length, emptyOverride?.location != storage.length {
                emptyOverride = (storage.length, last.info)
            }
        }

        /// Refreshes list markers and hands the paragraphs to the model.
        private func sync() {
            guard let textView else { return }
            let storage = textView.textStorage
            pinLastParagraph()
            storage.beginEditing()
            DocumentText.stampMarkers(storage, DocumentText.paragraphs(of: storage, typing: typingInfo, override: emptyOverride))
            storage.endEditing()
            model.update(DocumentText.items(of: textView.attributedText, typing: typingInfo, override: emptyOverride))
            // Canvases follow their strips once the text view has laid out the change.
            Task { @MainActor [weak self] in self?.layoutSketches() }
        }

        /// Sets a paragraph's info and its attributes, keeping each run's marks.
        private func restyle(_ range: NSRange, info: ParagraphInfo) {
            guard let storage = textView?.textStorage, range.length > 0 else { return }
            var runs: [(NSRange, Set<TextMark>, String?, NSTextAttachment?)] = []
            storage.enumerateAttributes(in: range) { attributes, range, _ in
                let link = (attributes[.link] as? URL)?.absoluteString
                runs.append((range, DocumentText.marks(in: attributes), link, attributes[.attachment] as? NSTextAttachment))
            }
            for (range, marks, link, attachment) in runs {
                var attributes = DocumentText.attributes(info, marks: marks, link: link)
                attributes[.attachment] = attachment       // a sketch strip stays one
                storage.setAttributes(attributes, range: range)
            }
        }

        // MARK: Commands (format menu, debug check)

        /// True while a command edits the text: the text view's change callbacks wait.
        private var performing = false

        /// Runs a command as one undo step. `characters` changes characters only through
        /// `edit` — the text view records those itself, and clears its whole undo stack
        /// (typing included) when characters change behind its back. `change` then sets
        /// attributes, the selection and such, undone by putting the attributes back.
        private func perform(undoName: String?, characters: () -> Void = {}, _ change: () -> Void) {
            guard let textView else { return }
            let undoManager = textView.undoManager
            undoManager?.beginUndoGrouping()
            performing = true
            characters()
            let before = NSAttributedString(attributedString: textView.attributedText)
            let selection = textView.selectedRange
            let override = emptyOverride
            change()
            performing = false
            // Only what the command changed is kept (the characters are the same).
            let changed = DocumentText.attributeDifference(before, textView.textStorage)
                ?? NSRange(location: min(selection.location, before.length), length: 0)
            registerUndo(restoring: AttributeSnapshot(of: before, range: changed), selection: selection, override: override, name: undoName)
            undoManager?.endUndoGrouping()
        }

        /// Replaces characters as typing would, so the text view keeps its undo stack.
        private func edit(_ range: NSRange, _ text: String) {
            guard let textView, let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let end = textView.position(from: start, offset: range.length),
                  let textRange = textView.textRange(from: start, to: end) else { return }
            textView.replace(textRange, withText: text)
        }

        private func registerUndo(restoring snapshot: AttributeSnapshot, selection: NSRange,
                                  override: (location: Int, info: ParagraphInfo)?, name: String?) {
            guard let textView, let undoManager = textView.undoManager else { return }
            let nowSelection = textView.selectedRange
            let nowOverride = emptyOverride
            #if DEBUG
            // `-debugUndoWholeSnapshots`: the whole text twice per step, as before (to measure).
            let all = NSRange(location: 0, length: textView.textStorage.length)
            let whole = AttributeSnapshot.wholeForDebug ? [AttributeSnapshot(of: textView.textStorage, range: all), AttributeSnapshot(of: textView.textStorage, range: all)] : []
            #endif
            undoManager.registerUndo(withTarget: self) { coordinator in
                MainActor.assumeIsolated {
                    #if DEBUG
                    _ = whole
                    #endif
                    guard let storage = coordinator.textView?.textStorage else { return }
                    // Redo puts back the attributes there as they are now.
                    let now = snapshot.counterpart(in: storage)
                    // Attributes only: the characters are back to what they were when this step was made.
                    snapshot.restore(in: storage)
                    coordinator.textView?.selectedRange = NSRange(location: min(selection.location, storage.length),
                                                                  length: min(selection.length, storage.length - min(selection.location, storage.length)))
                    // An empty paragraph's id and style come back with the text.
                    coordinator.emptyOverride = override
                    coordinator.pinLastParagraph()
                    storage.beginEditing()
                    DocumentText.stampMarkers(storage, DocumentText.paragraphs(of: storage, typing: coordinator.typingInfo, override: coordinator.emptyOverride))
                    storage.endEditing()
                    coordinator.registerUndo(restoring: now, selection: nowSelection, override: nowOverride, name: name)
                    coordinator.model.update(DocumentText.items(of: storage, typing: coordinator.typingInfo, override: coordinator.emptyOverride))
                    coordinator.watchSketches()
                    coordinator.layoutSketches()
                }
            }
            if let name { undoManager.setActionName(name) }
        }

        private func apply(_ info: ParagraphInfo, to range: NSRange, undoName: String?) {
            guard let textView else { return }
            perform(undoName: undoName) {
                let full = NSRange(location: range.location, length: min(range.length + 1, textView.textStorage.length - range.location))
                if full.length > 0 { restyle(full, info: info) }
                textView.typingAttributes = DocumentText.attributes(info, marks: [], link: nil)
            }
            sync()
            // An empty paragraph exists only as typing attributes, which the text view
            // resets after a refused edit (Return on an empty list item): set them again.
            if range.length == 0 {
                emptyOverride = (range.location, info)
                sync()
                Task { @MainActor [weak textView] in
                    textView?.typingAttributes = DocumentText.attributes(info, marks: [], link: nil)
                }
            }
        }

        /// Gives the paragraphs touched by the selection a style.
        func setStyle(_ style: TextStyle) {
            guard let textView else { return }
            let selection = textView.selectedRange
            let paragraphs = DocumentText.paragraphs(of: textView.attributedText, typing: typingInfo, override: emptyOverride).filter {
                NSMaxRange($0.range) >= selection.location && $0.range.location <= NSMaxRange(selection)
            }
            perform(undoName: String(localized: "스타일")) {
                for paragraph in paragraphs {
                    let info = paragraph.info.with(style: style, checked: style == .checklist ? paragraph.info.checked : false)
                    let full = NSRange(location: paragraph.range.location,
                                       length: min(paragraph.range.length + 1, textView.textStorage.length - paragraph.range.location))
                    if full.length > 0 { restyle(full, info: info) } else {
                        // The empty last paragraph has no characters: its style is the override.
                        emptyOverride = (paragraph.range.location, info)
                    }
                    if paragraph.range.location <= selection.location { textView.typingAttributes = DocumentText.attributes(info, marks: [], link: nil) }
                }
            }
            sync()
        }

        /// Ticks or unticks the checklist item at the cursor.
        func toggleChecked() {
            guard let paragraph = currentParagraph(), paragraph.info.style == .checklist else { return }
            apply(paragraph.info.with(checked: !paragraph.info.checked), to: paragraph.range, undoName: String(localized: "체크"))
        }

        /// Indents or outdents the list item at the cursor.
        func indent(by delta: Int) {
            guard let paragraph = currentParagraph() else { return }
            let indent = min(max(paragraph.info.indent + delta, 0), TextBlockContent.maxIndent)
            apply(paragraph.info.with(indent: indent), to: paragraph.range, undoName: String(localized: "들여쓰기"))
        }

        /// Turns a mark on or off over the selection.
        func toggle(_ mark: TextMark) {
            guard let textView, textView.selectedRange.length > 0 else { return }
            let range = textView.selectedRange
            let storage = textView.textStorage
            var all = true
            storage.enumerateAttribute(.openInkMarks, in: range) { value, _, _ in
                if !DocumentText.marks(in: [.openInkMarks: value as Any]).contains(mark) { all = false }
            }
            perform(undoName: String(localized: "서식")) {
                var runs: [(NSRange, ParagraphInfo, Set<TextMark>, String?)] = []
                storage.enumerateAttributes(in: range) { attributes, range, _ in
                    // A sketch strip takes no marks and keeps its attachment.
                    guard attributes[.attachment] == nil else { return }
                    var marks = DocumentText.marks(in: attributes)
                    if all { marks.remove(mark) } else { marks.insert(mark) }
                    runs.append((range, attributes[.openInkParagraph] as? ParagraphInfo ?? ParagraphInfo(), marks,
                                 (attributes[.link] as? URL)?.absoluteString))
                }
                storage.beginEditing()
                for (range, info, marks, link) in runs {
                    storage.setAttributes(DocumentText.attributes(info, marks: marks, link: link), range: range)
                }
                storage.endEditing()
                textView.selectedRange = range
            }
            sync()
        }

        #if DEBUG
        /// The view's paragraphs as the model should hold them (debug fuzz check).
        func debugItems() -> [DocumentItem] {
            guard let textView else { return [] }
            return DocumentText.items(of: textView.attributedText, typing: typingInfo, override: emptyOverride)
        }
        #endif

        /// Types `text` at the cursor as the keyboard would (debug check).
        func type(_ text: String) {
            guard let textView else { return }
            for character in text {
                let piece = String(character)
                if textView.delegate?.textView?(textView, shouldChangeTextIn: textView.selectedRange, replacementText: piece) == false {
                    continue
                }
                textView.insertText(piece)
                textDidChange()
            }
        }
    }
}

/// The editor of a text document: title, the text and a format menu.
struct TextDocumentEditorView: View {
    @Bindable var model: TextDocumentModel
    let library: Library
    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator: DocumentTextView.Coordinator?
    @State private var tableEdit: TableEdit?

    var body: some View {
        DocumentTextView(model: model) { coordinator in
            Task { @MainActor in
                self.coordinator = coordinator
                coordinator.onEditTable = { id, table in tableEdit = TableEdit(id: id, table: table) }
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .sheet(item: $tableEdit) { edit in
            TableEditorView(table: edit.table) { table in
                coordinator?.setTable(edit.id, table)
            } onDelete: {
                coordinator?.setTable(edit.id, nil)
            }
        }
        .navigationTitle($model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    let note: @MainActor @Sendable () -> Note = { [model] in
                        model.saveEverything()
                        return model.note
                    }
                    ShareLink(item: DocumentPDFExport(title: model.title, note: note),
                              preview: SharePreview(model.title, image: Image(systemName: "doc.richtext"))) {
                        Label("PDF로 내보내기", systemImage: "doc.richtext")
                    }
                    ShareLink(item: DocumentMarkdownExport(title: model.title, note: note),
                              preview: SharePreview(model.title, image: Image(systemName: "number"))) {
                        Label("Markdown으로 내보내기", systemImage: "number")
                    }
                    ShareLink(item: DocumentTextExport(title: model.title, note: note),
                              preview: SharePreview(model.title, image: Image(systemName: "doc.plaintext"))) {
                        Label("텍스트로 내보내기", systemImage: "doc.plaintext")
                    }
                } label: {
                    Label("내보내기", systemImage: "square.and.arrow.up")
                }
                Menu {
                    Section("문단") {
                        styleButton("본문", .paragraph, "text.alignleft")
                        styleButton("제목 1", .heading1, "textformat.size.larger")
                        styleButton("제목 2", .heading2, "textformat.size")
                        styleButton("제목 3", .heading3, "textformat.size.smaller")
                        styleButton("글머리 기호 목록", .bullet, "list.bullet")
                        styleButton("번호 목록", .numbered, "list.number")
                        styleButton("체크리스트", .checklist, "checklist")
                        styleButton("인용", .quote, "text.quote")
                        styleButton("코드", .code, "chevron.left.forwardslash.chevron.right")
                    }
                    Section("서식") {
                        Button("굵게", systemImage: "bold") { coordinator?.toggle(.bold) }
                        Button("기울임꼴", systemImage: "italic") { coordinator?.toggle(.italic) }
                        Button("밑줄", systemImage: "underline") { coordinator?.toggle(.underline) }
                        Button("취소선", systemImage: "strikethrough") { coordinator?.toggle(.strike) }
                    }
                    Section {
                        Button("스케치 추가", systemImage: "scribble") { coordinator?.insertSketch() }
                        Button("표 삽입", systemImage: "tablecells") { coordinator?.insertTable() }
                        Button("표 편집", systemImage: "tablecells.badge.ellipsis") { coordinator?.editTable() }
                        Button("체크 표시", systemImage: "checkmark.square") { coordinator?.toggleChecked() }
                        Button("들여쓰기", systemImage: "increase.indent") { coordinator?.indent(by: 1) }
                        Button("내어쓰기", systemImage: "decrease.indent") { coordinator?.indent(by: -1) }
                    }
                } label: {
                    Label("서식", systemImage: "textformat")
                }
            }
        }
        .task {
            #if DEBUG
            if DebugLaunch.ui == "textDocument" {
                try? await Task.sleep(for: .milliseconds(800))
                if let coordinator { await DebugTextDocument.run(model: model, coordinator: coordinator, library: library) }
            }
            #endif
        }
        .onAppear { library.didOpen(model.note.id) }
        .onDisappear {
            model.saveEverything()
            let id = model.note.id
            Task { [model, library] in
                await model.waitForWrites()
                library.didClose(id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.saveEverything() }
        }
    }

    private func styleButton(_ title: LocalizedStringKey, _ style: TextStyle, _ symbol: String) -> some View {
        Button(title, systemImage: symbol) { coordinator?.setStyle(style) }
    }
}

/// Lays out paragraphs with `ListMarkerFragment`, which draws list markers.
final class ListMarkerLayout: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation,
                           in textElement: NSTextElement) -> NSTextLayoutFragment {
        // A sketch strip's paragraph keeps the plain fragment, which hosts attachment views.
        if let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0,
           paragraph.attributedString.attribute(.attachment, at: 0, effectiveRange: nil) is DocumentBlockAttachment {
            return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
        }
        return ListMarkerFragment(textElement: textElement, range: textElement.elementRange)
    }
}

/// A paragraph's layout that also draws its list marker in the indent before the first line.
final class ListMarkerFragment: NSTextLayoutFragment {
    override var renderingSurfaceBounds: CGRect {
        super.renderingSurfaceBounds.union(CGRect(x: -48, y: 0, width: 48, height: layoutFragmentFrame.height))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: point, in: context)
        guard let paragraph = textElement as? NSTextParagraph else { return }
        let text = paragraph.attributedString
        guard text.length > 0, let marker = text.attribute(.openInkMarker, at: 0, effectiveRange: nil) as? String,
              let line = textLineFragments.first else { return }
        let source = text.attributes(at: 0, effectiveRange: nil)
        let indent = (source[.paragraphStyle] as? NSParagraphStyle)?.firstLineHeadIndent ?? 28
        let attributes: [NSAttributedString.Key: Any] = [
            .font: source[.font] as? UIFont ?? UIFont.preferredFont(forTextStyle: .body),
            .foregroundColor: UIColor.secondaryLabel,
        ]
        let size = (marker as NSString).size(withAttributes: attributes)
        let bounds = line.typographicBounds
        let origin = CGPoint(x: point.x + indent - 8 - size.width, y: point.y + bounds.minY + (bounds.height - size.height) / 2)
        UIGraphicsPushContext(context)
        (marker as NSString).draw(at: origin, withAttributes: attributes)
        UIGraphicsPopContext()
    }
}

/// The document's text view. Cut is unavailable while the selection holds a sketch strip:
/// the pasteboard can't carry a strip, so cutting one would lose its ink. Delete (undoable) still works.
final class DocumentUITextView: UITextView {
    var selectionHoldsSketch: Bool {
        let range = selectedRange
        guard range.length > 0 else { return false }
        var found = false
        textStorage.enumerateAttribute(.attachment, in: range) { value, _, stop in
            if value is DocumentBlockAttachment { found = true; stop.pointee = true }
        }
        return found
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(cut(_:)), selectionHoldsSketch { return false }
        return super.canPerformAction(action, withSender: sender)
    }

    override func cut(_ sender: Any?) {
        guard !selectionHoldsSketch else { return }
        super.cut(sender)
    }
}

/// The table whose editor sheet is open.
struct TableEdit: Identifiable {
    let id: BlockID
    let table: TableContent
}
