import Foundation

/// How the pages of a page note are laid out on the editing canvas: one
/// column, top to bottom, with a margin around and a gap between pages.
public struct PageLayout: Hashable, Sendable {
    public var pageSize: Size
    public var margin: Double
    public var gap: Double

    public init(pageSize: Size = PageLayout.a4, margin: Double = 40, gap: Double = 32) {
        self.pageSize = pageSize
        self.margin = margin
        self.gap = gap
    }

    /// A4 proportions (1 : √2) at a width that writes comfortably at 100% on iPad.
    public static let a4 = Size(width: 820, height: 1160)

    /// Distance from one page's top to the next.
    public var stride: Double { pageSize.height + gap }

    public func frame(ofPage index: Int) -> Rect {
        Rect(x: margin, y: margin + Double(index) * stride, width: pageSize.width, height: pageSize.height)
    }

    public func contentSize(pageCount: Int) -> Size {
        let count = max(pageCount, 1)
        return Size(width: pageSize.width + 2 * margin,
                    height: 2 * margin + Double(count) * pageSize.height + Double(count - 1) * gap)
    }

    /// The page a canvas y coordinate falls on (or nearest to), clamped to the pages that exist.
    public func pageIndex(atY y: Double, pageCount: Int) -> Int {
        let index = Int(((y - margin + gap / 2) / stride).rounded(.down))
        return min(max(index, 0), max(pageCount - 1, 0))
    }

    /// Splits canvas strokes into per-page strokes in page coordinates.
    /// A stroke belongs to the page under its center.
    public func split(_ strokes: [InkStroke], pageCount: Int) -> [[InkStroke]] {
        var pages = Array(repeating: [InkStroke](), count: max(pageCount, 1))
        for stroke in strokes {
            guard let bounds = stroke.bounds else { continue }
            let index = pageIndex(atY: bounds.minY + bounds.height / 2, pageCount: pages.count)
            let origin = frame(ofPage: index).origin
            pages[index].append(stroke.offset(by: Point(x: -origin.x, y: -origin.y)))
        }
        return pages
    }

    /// Joins per-page strokes back into canvas coordinates.
    public func join(_ pages: [[InkStroke]]) -> [InkStroke] {
        pages.enumerated().flatMap { index, strokes in
            let origin = frame(ofPage: index).origin
            return strokes.map { $0.offset(by: origin) }
        }
    }
}

extension InkStroke {
    public func offset(by delta: Point) -> InkStroke {
        var copy = self
        copy.points = points.map { point in
            var moved = point
            moved.location = Point(x: point.location.x + delta.x, y: point.location.y + delta.y)
            return moved
        }
        return copy
    }
}

extension Note {
    /// Page frames of a page note, in page order.
    public var pages: [Block] {
        children(of: rootID)
            .compactMap { block -> (Int, Block)? in
                guard case .page(let index, _) = block.placement, case .frame = block.content else { return nil }
                return (index, block)
            }
            .sorted { $0.0 < $1.0 }
            .map(\.1)
    }

    /// Ink on each page, in page coordinates.
    public var pageInk: [[InkStroke]] {
        pages.map { page in
            children(of: page.id).flatMap { block -> [InkStroke] in
                if case .ink(let content) = block.content { content.strokes } else { [] }
            }
        }
    }

    /// Replaces the note's pages with `ink.count` pages holding that ink.
    /// Existing page blocks keep their ids, so a future CRDT sees edits, not churn.
    public mutating func setPages(_ ink: [[InkStroke]], size: Size) throws {
        let existing = pages
        for (index, strokes) in ink.enumerated() {
            let pageID: BlockID
            if index < existing.count {
                pageID = existing[index].id
            } else {
                let page = Block(placement: .page(index: index, origin: .zero),
                                 content: .frame(title: "", size: Rect(x: 0, y: 0, width: size.width, height: size.height)))
                try insert(page)
                pageID = page.id
            }
            // At stored precision, like area tiles: the note in memory then
            // equals what a reload reads, so a sync merge whose base is the
            // note just saved doesn't take every stroke for a changed one.
            let content = BlockContent.ink(InkContent(strokes: strokes.map(\.atStoredPrecision)))
            if let inkBlock = children(of: pageID).first(where: { if case .ink = $0.content { true } else { false } }) {
                try update(inkBlock.id) { $0.content = content }
            } else {
                try insert(Block(placement: .page(index: index, origin: .zero), content: content), under: pageID)
            }
        }
        for page in existing.dropFirst(ink.count) {
            try remove(page.id)
        }
    }
}
