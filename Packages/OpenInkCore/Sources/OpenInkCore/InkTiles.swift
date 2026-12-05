import Foundation

/// Infinite-note ink is stored in one block per square area tile
/// (decision 0015), so a save, a sync merge or a frame only touches the
/// tiles that changed. A stroke stays whole in the tile holding the center
/// of its bounds. A tile block is placed at its tile's corner and its
/// strokes are relative to that corner.
public enum InkTiles {
    public static let size: Double = 1024

    public struct Key: Hashable, Sendable, Comparable {
        public var x: Int
        public var y: Int

        public init(x: Int, y: Int) {
            self.x = x
            self.y = y
        }

        public var origin: Point { Point(x: Double(x) * InkTiles.size, y: Double(y) * InkTiles.size) }

        public static func < (a: Key, b: Key) -> Bool { (a.y, a.x) < (b.y, b.x) }
    }

    public static func key(of stroke: InkStroke) -> Key {
        guard let b = stroke.bounds else { return Key(x: 0, y: 0) }
        return key(at: Point(x: b.minX + b.width / 2, y: b.minY + b.height / 2))
    }

    public static func key(at point: Point) -> Key {
        Key(x: Int((point.x / size).rounded(.down)), y: Int((point.y / size).rounded(.down)))
    }

    /// Strokes grouped by tile, each in tile coordinates, keeping their order.
    public static func split(_ strokes: [InkStroke]) -> [Key: [InkStroke]] {
        var tiles: [Key: [InkStroke]] = [:]
        for stroke in strokes {
            let key = key(of: stroke)
            let origin = key.origin
            // At stored precision, so an unchanged tile compares equal to what was loaded.
            tiles[key, default: []].append(stroke.offset(by: Point(x: -origin.x, y: -origin.y)).atStoredPrecision)
        }
        return tiles
    }
}

extension Note {
    /// Ink blocks directly under `parent` placed on the canvas.
    private func canvasInkBlocks(under parent: BlockID) -> [(block: Block, origin: Point, content: InkContent)] {
        children(of: parent).compactMap { block in
            guard case .canvas(let origin) = block.placement, case .ink(let content) = block.content else { return nil }
            return (block, origin, content)
        }
    }

    /// All ink on the canvas under `parent` (the root by default), in canvas
    /// coordinates, in drawing order. Tiles don't record the order between
    /// them, so strokes are ordered by when they were drawn; within a tile the
    /// stored order is kept.
    public func canvasInk(under parent: BlockID? = nil) -> [InkStroke] {
        let blocks = canvasInkBlocks(under: parent ?? rootID)
        if blocks.count == 1, let only = blocks.first, only.origin == .zero { return only.content.strokes }
        let all = blocks.flatMap { entry in entry.content.strokes.map { $0.offset(by: entry.origin) } }
        return all.enumerated()
            .sorted { a, b in
                let da = a.element.createdAt ?? .distantPast, db = b.element.createdAt ?? .distantPast
                return da != db ? da < db : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Stores `strokes` (canvas coordinates) as area tiles under `parent`.
    /// Tiles whose strokes didn't change are left as they are, a tile that
    /// becomes empty is removed, and a tile keeps its block id. A single
    /// ink block written before tiles existed becomes tile (0, 0).
    /// - Returns: the ids of blocks added, changed or removed.
    @discardableResult
    public mutating func setCanvasInk(_ strokes: [InkStroke], under parent: BlockID? = nil) throws -> Set<BlockID> {
        let parent = parent ?? rootID
        var tiles = InkTiles.split(strokes)
        var touched: Set<BlockID> = []
        var seen: Set<InkTiles.Key> = []
        for entry in canvasInkBlocks(under: parent) {
            let key = InkTiles.key(at: entry.origin)
            // A block that isn't exactly on a tile corner (or a second block
            // on the same tile) is old or foreign data: its strokes were
            // already read by `canvasInk`, so it is replaced by tiles.
            guard entry.origin == key.origin, seen.insert(key).inserted else {
                try remove(entry.block.id)
                touched.insert(entry.block.id)
                continue
            }
            if let tile = tiles.removeValue(forKey: key) {
                if tile != entry.content.strokes {
                    try update(entry.block.id) { $0.content = .ink(InkContent(strokes: tile)) }
                    touched.insert(entry.block.id)
                }
            } else {
                try remove(entry.block.id)
                touched.insert(entry.block.id)
            }
        }
        for key in tiles.keys.sorted() {
            let block = Block(placement: .canvas(origin: key.origin), content: .ink(InkContent(strokes: tiles[key]!)))
            try insert(block, under: parent)
            touched.insert(block.id)
        }
        return touched
    }
}
