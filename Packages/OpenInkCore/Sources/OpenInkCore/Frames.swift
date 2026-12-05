import Foundation

/// A frame on an infinite note: a titled rectangle (decision 0018).
/// Frames don't nest. What belongs to a frame isn't stored: it is whatever
/// has its center inside the frame when the frame is moved or exported, so
/// frames stay independent of how ink is split into tiles (0015).
public struct CanvasFrame: Hashable, Sendable, Identifiable {
    public let id: BlockID
    public var title: String
    /// In canvas coordinates.
    public var rect: Rect

    public init(id: BlockID = BlockID(), title: String, rect: Rect) {
        self.id = id
        self.title = title
        self.rect = rect
    }

    public func contains(_ point: Point) -> Bool {
        point.x >= rect.minX && point.x < rect.maxX && point.y >= rect.minY && point.y < rect.maxY
    }
}

extension Note {
    /// The frames of an infinite note, in the order they were added.
    public var canvasFrames: [CanvasFrame] {
        children(of: rootID).compactMap { block in
            guard case .canvas(let origin) = block.placement, case .frame(let title, let size) = block.content else { return nil }
            return CanvasFrame(id: block.id, title: title, rect: Rect(x: origin.x, y: origin.y, width: size.width, height: size.height))
        }
    }

    /// Replaces the note's canvas frames with `frames`, keeping their ids.
    /// Frames whose value didn't change aren't touched.
    public mutating func setCanvasFrames(_ frames: [CanvasFrame]) throws {
        let current = Dictionary(uniqueKeysWithValues: canvasFrames.map { ($0.id, $0) })
        let wanted = Set(frames.map(\.id))
        for id in current.keys where !wanted.contains(id) { try remove(id) }
        for frame in frames {
            let placement = Placement.canvas(origin: frame.rect.origin)
            let content = BlockContent.frame(title: frame.title, size: Rect(x: 0, y: 0, width: frame.rect.width, height: frame.rect.height))
            if let old = current[frame.id] {
                if old != frame {
                    try update(frame.id) {
                        $0.placement = placement
                        $0.content = content
                    }
                }
            } else {
                try insert(Block(id: frame.id, placement: placement, content: content))
            }
        }
    }

}

extension CanvasFrame {
    /// A title for a new frame: "<base> N" with the next unused number.
    public static func nextTitle(base: String, existing: [CanvasFrame]) -> String {
        let used = Set(existing.map(\.title))
        var n = existing.count + 1
        while used.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }
}
