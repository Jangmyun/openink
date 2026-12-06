import Foundation

/// A diagram block (decision 0022): boxes joined by lines, for mind maps and
/// flowcharts. Node positions are relative to the block's top-left corner.
public struct DiagramContent: Codable, Hashable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable {
        case rectangle, rounded, ellipse, diamond
    }

    public struct Node: Codable, Hashable, Sendable, Identifiable {
        public var id: UUID
        public var text: String
        /// Frame in points, relative to the diagram's corner.
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public var shape: Shape
        /// sRGB hex "#RRGGBBAA" of the fill tint.
        public var color: String

        public init(id: UUID = UUID(), text: String, x: Double, y: Double, width: Double = 140, height: Double = 56,
                    shape: Shape = .rounded, color: String = DiagramContent.colors[0]) {
            self.id = id
            self.text = text
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.shape = shape
            self.color = color
        }

        public var center: Point { Point(x: x + width / 2, y: y + height / 2) }
    }

    public struct Edge: Codable, Hashable, Sendable, Identifiable {
        public var id: UUID
        public var from: UUID
        public var to: UUID
        /// An arrowhead at `to` (flowcharts); a plain line otherwise (mind maps).
        public var arrow: Bool
        public var label: String

        public init(id: UUID = UUID(), from: UUID, to: UUID, arrow: Bool, label: String = "") {
            self.id = id
            self.from = from
            self.to = to
            self.arrow = arrow
            self.label = label
        }
    }

    public var nodes: [Node]
    public var edges: [Edge]

    public static let colors = ["#4C8DFFFF", "#FF8A3DFF", "#2FB36BFF", "#B06BFFFF", "#FFC233FF", "#9AA1A9FF"]
    public static let padding = 16.0

    public init(nodes: [Node], edges: [Edge]) {
        self.nodes = nodes
        self.edges = edges
    }

    /// A new mind map: a center topic with two branches (labels from the app, localized).
    public static func mindMap(topic: String = "주제", ideas: [String] = ["생각 1", "생각 2"]) -> DiagramContent {
        let root = Node(text: topic, x: 0, y: 0, shape: .ellipse, color: colors[0])
        var diagram = DiagramContent(nodes: [root], edges: [])
        for idea in ideas { diagram.addChild(of: root.id, text: idea) }
        diagram.layOutTree()
        return diagram
    }

    /// A new flowchart: start → step → end (labels from the app, localized).
    public static func flowchart(start startText: String = "시작", step stepText: String = "처리", end endText: String = "끝") -> DiagramContent {
        let start = Node(text: startText, x: 0, y: 0, width: 120, height: 48, shape: .ellipse, color: colors[2])
        let step = Node(text: stepText, x: 0, y: 100, width: 140, height: 56, shape: .rectangle, color: colors[0])
        let end = Node(text: endText, x: 0, y: 200, width: 120, height: 48, shape: .ellipse, color: colors[1])
        var diagram = DiagramContent(nodes: [start, step, end], edges: [
            Edge(from: start.id, to: step.id, arrow: true), Edge(from: step.id, to: end.id, arrow: true),
        ])
        diagram.normalize()
        return diagram
    }

    /// Bounds of all nodes plus padding; the block's size.
    public var size: Size {
        guard let maxX = nodes.map({ $0.x + $0.width }).max(), let maxY = nodes.map({ $0.y + $0.height }).max() else {
            return Size(width: 200, height: 120)
        }
        return Size(width: maxX + Self.padding, height: maxY + Self.padding)
    }

    /// Moves every node so the top-left one sits at the padding; returns how far
    /// they moved (the block's origin moves the other way to stay in place).
    @discardableResult
    public mutating func normalize() -> Point {
        guard let minX = nodes.map(\.x).min(), let minY = nodes.map(\.y).min() else { return Point(x: 0, y: 0) }
        let dx = Self.padding - minX, dy = Self.padding - minY
        for i in nodes.indices {
            nodes[i].x += dx
            nodes[i].y += dy
        }
        return Point(x: dx, y: dy)
    }

    // MARK: Editing

    public func node(_ id: UUID) -> Node? { nodes.first { $0.id == id } }

    /// Adds a node joined to `parent`, to its right (mind maps).
    @discardableResult
    public mutating func addChild(of parent: UUID, text: String = "") -> UUID? {
        guard let p = node(parent) else { return nil }
        let siblings = children(of: parent).compactMap(node)
        let y = (siblings.map { $0.y + $0.height }.max() ?? (p.y - 40)) + 16
        let child = Node(text: text, x: p.x + p.width + 60, y: y, width: 130, height: 44, shape: .rounded,
                         color: Self.colors[(depth(of: parent) + 1) % Self.colors.count])
        nodes.append(child)
        edges.append(Edge(from: parent, to: child.id, arrow: false))
        return child.id
    }

    /// Adds a node below `node`, joined by an arrow (flowcharts), between it
    /// and what followed it. Boxes below that the new one would overlap move
    /// down to make room.
    @discardableResult
    public mutating func addNext(after id: UUID, text: String = "", shape: Shape = .rectangle) -> UUID? {
        guard let n = node(id) else { return nil }
        let gap = 44.0
        let next = Node(text: text, x: n.x, y: n.y + n.height + gap, width: n.width, height: n.height, shape: shape, color: n.color)
        let room = next.height + gap
        for i in nodes.indices where nodes[i].id != id && nodes[i].y >= next.y - gap / 2
            && nodes[i].x < next.x + next.width && nodes[i].x + nodes[i].width > next.x {
            nodes[i].y += room
        }
        nodes.append(next)
        // Inserted into the flow: what came after `node` now comes after the new step.
        for i in edges.indices where edges[i].from == id && edges[i].arrow {
            edges[i].from = next.id
        }
        edges.append(Edge(from: id, to: next.id, arrow: true))
        return next.id
    }

    public mutating func connect(_ from: UUID, _ to: UUID, arrow: Bool) {
        guard from != to, node(from) != nil, node(to) != nil,
              !edges.contains(where: { ($0.from == from && $0.to == to) || ($0.from == to && $0.to == from) }) else { return }
        edges.append(Edge(from: from, to: to, arrow: arrow))
    }

    /// Removes a node and the lines touching it.
    public mutating func remove(_ id: UUID) {
        nodes.removeAll { $0.id == id }
        edges.removeAll { $0.from == id || $0.to == id }
    }

    public func children(of id: UUID) -> [UUID] { edges.filter { $0.from == id }.map(\.to) }

    private func depth(of id: UUID) -> Int {
        var depth = 0
        var current = id
        var seen: Set<UUID> = [id]
        while let parent = edges.first(where: { $0.to == current })?.from, !seen.contains(parent) {
            depth += 1
            seen.insert(parent)
            current = parent
        }
        return depth
    }

    /// Lays nodes out as trees growing to the right: each root (a node no line
    /// points into) with its descendants, children stacked and centered on
    /// their parent. Nodes in cycles keep their place.
    public mutating func layOutTree(horizontalGap: Double = 60, verticalGap: Double = 16) {
        let targets = Set(edges.map(\.to))
        let roots = nodes.filter { !targets.contains($0.id) }.map(\.id)
        var placed: Set<UUID> = []
        var top = 0.0

        /// Places `id`'s subtree with its top at `y`; returns the subtree height.
        func place(_ id: UUID, x: Double, y: Double) -> Double {
            guard let index = nodes.firstIndex(where: { $0.id == id }), !placed.contains(id) else { return 0 }
            placed.insert(id)
            let node = nodes[index]
            let kids = children(of: id).filter { !placed.contains($0) }
            var childY = y
            var heights: [Double] = []
            for kid in kids {
                let h = place(kid, x: x + node.width + horizontalGap, y: childY)
                if h > 0 {
                    heights.append(h)
                    childY += h + verticalGap
                }
            }
            let childrenHeight = heights.isEmpty ? 0 : heights.reduce(0, +) + verticalGap * Double(heights.count - 1)
            let height = max(node.height, childrenHeight)
            nodes[index].x = x
            nodes[index].y = y + (height - node.height) / 2
            return height
        }

        for root in roots {
            let height = place(root, x: 0, y: top)
            top += height + verticalGap * 3
        }
        normalize()
    }

    public var searchText: String {
        (nodes.map(\.text) + edges.map(\.label)).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
