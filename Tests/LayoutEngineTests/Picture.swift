import XCTest
@testable import LayoutEngine

// MARK: - Short ways to write a graph

func box(_ id: String, _ width: Double = 80, _ height: Double = 40) -> LayoutNode {
    LayoutNode(id: id, width: width, height: height, shape: .rectangle)
}

func group(
    _ id: String, title: LabelSize? = nil, options: NodeOptions? = nil,
    _ children: [LayoutNode], _ arrows: [LayoutEdge] = []
) -> LayoutNode {
    LayoutNode(id: id, width: 0, height: 0, shape: .rectangle, label: title, children: children, edges: arrows, options: options)
}

/// An arrow from a text such as "A>B". The text is also its id.
func arrow(
    _ text: String, id: String? = nil, label: LabelSize? = nil, from: String? = nil, to: String? = nil, start: LabelSize? = nil, end: LabelSize? = nil
) -> LayoutEdge {
    let ends = text.split(separator: ">").map(String.init)
    return LayoutEdge(
        id: id ?? text, source: ends[0], target: ends[1], label: label, sourceKind: from, targetKind: to, sourceLabel: start, targetLabel: end
    )
}

func draw(_ nodes: [LayoutNode], _ arrows: [LayoutEdge], _ options: LayoutOptions = .default) -> Picture {
    Picture(LayoutGraph(nodes: nodes, edges: arrows, options: options))
}

/// Plain boxes and arrows from texts. An arrow with a star has a text. The ids of the arrows are their numbers.
/// `boxes` names boxes without an arrow, one letter for each.
func draw(texts arrows: [String], boxes: String = "") -> Picture {
    let plain = arrows.map { $0.filter { $0 != "*" } }
    let ends = Set(plain.flatMap { $0.split(separator: ">").map(String.init) } + boxes.map(String.init))
    return draw(ends.sorted().map { box($0) }, arrows.indices.map { number in
        arrow(plain[number], id: "\(number)", label: arrows[number].hasSuffix("*") ? LabelSize(width: 60, height: 16) : nil)
    })
}

// MARK: - Picture

/// A laid out graph, with checks on what a person would see.
struct Picture {
    let result: LayoutResult
    /// All boxes and groups by id, nested ones too.
    private(set) var boxes: [String: PositionedNode] = [:]
    /// The groups around each box, by id.
    private(set) var groups: [String: [String]] = [:]
    /// All ids in the order of the picture.
    private(set) var ids: [String] = []
    /// The arrows of the graph by id.
    private var arrows: [String: LayoutEdge] = [:]
    /// Whether the graph asks for level and upright lines only.
    private var isOrthogonal = false

    init(_ graph: LayoutGraph) {
        self.init(LayoutEngine().layout(graph))
        var all = graph.edges, open = graph.nodes
        while let node = open.popLast() {
            all += node.edges
            open += node.children
        }
        arrows = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        isOrthogonal = graph.options.edgeRouting == .orthogonal
    }

    init(_ result: LayoutResult) {
        self.result = result
        collect(result.nodes, inside: [])
    }

    private mutating func collect(_ nodes: [PositionedNode], inside: [String]) {
        for node in nodes {
            ids.append(node.id)
            boxes[node.id] = node
            groups[node.id] = inside
            collect(node.children, inside: inside + [node.id])
        }
    }

    func frame(_ id: String) -> CGRect { boxes[id]!.frame }
    func line(_ id: String) -> [Point] { result.edges.first { $0.id == id }!.points }
    func text(_ id: String) -> CGRect { result.edges.first { $0.id == id }!.label!.frame }
    func startText(_ id: String) -> CGRect { result.edges.first { $0.id == id }!.sourceLabel?.frame ?? .null }
    func endText(_ id: String) -> CGRect { result.edges.first { $0.id == id }!.targetLabel?.frame ?? .null }

    /// How often two arrows cross.
    func crossings(_ a: String, _ b: String) -> Int {
        let other = result.edges.first { $0.id == b }!.segments
        return result.edges.first { $0.id == a }!.segments.reduce(0) { sum, segment in sum + other.count { segment.crosses($0) } }
    }

    /// How often these arrows cross each other.
    func crossings(among ids: [String]) -> Int {
        ids.enumerated().reduce(0) { sum, first in ids[(first.offset + 1)...].reduce(sum) { $0 + crossings(first.element, $1) } }
    }

    // MARK: Problems

    /// Everything that is wrong with the picture, in words.
    var problems: [String] {
        overlaps + lostLines + slantedLines + crossings + lostTexts + hiddenTexts + strayTexts + sharedLines + outside
    }

    /// What is wrong with a picture whose lines run straight from box to box. They can run through boxes and cross each
    /// other there, and nothing makes room for texts between the boxes.
    var roughProblems: [String] { overlaps + lostLines + lostTexts + doubleLines + outside }

    /// Boxes on top of each other, and boxes that stick out of their group.
    private var overlaps: [String] {
        var found: [String] = []
        for (n, a) in ids.enumerated() {
            for b in ids[(n + 1)...] where groups[a] == groups[b] && frame(a).covers(frame(b)) {
                found.append("\(a) and \(b) overlap")
            }
            if let around = groups[a]?.last, !frame(around).insetBy(dx: -0.01, dy: -0.01).contains(frame(a)) {
                found.append("\(a) sticks out of \(around)")
            }
        }
        return found
    }

    /// Arrows without a line, or with a line that does not reach from box to box.
    private var lostLines: [String] {
        result.edges.compactMap { edge in
            guard let source = boxes[edge.source], let target = boxes[edge.target] else { return nil }
            guard edge.points.count >= 2 else { return "\(edge.id) has no line" }
            if !source.hasOnOutline(edge.points.first!) { return "\(edge.id) does not start at \(edge.source)" }
            if !target.hasOnOutline(edge.points.last!) { return "\(edge.id) does not end at \(edge.target)" }
            return nil
        }
    }

    private var slantedLines: [String] {
        guard isOrthogonal else { return [] }
        return result.edges.filter { edge in
            edge.segments.contains { abs($0.from.x - $0.to.x) > 0.01 && abs($0.from.y - $0.to.y) > 0.01 }
        }.map { "\($0.id) is slanted" }
    }

    /// Arrows that run through a box. Groups around one of its ends do not count, and neither does the space that an arrow
    /// passes between the frame and the outline of its own box.
    private var crossings: [String] {
        var found: [String] = []
        for edge in result.edges {
            guard let source = groups[edge.source], let target = groups[edge.target] else { continue }
            let around = Set(source + target)
            for id in ids where !around.contains(id) && (boxes[id]!.shape == .rectangle || ![edge.source, edge.target].contains(id)) {
                let frame = frame(id).insetBy(dx: 0.5, dy: 0.5)
                if edge.segments.contains(where: { frame.isCrossed(by: $0) }) { found.append("\(edge.id) runs through \(id)") }
            }
        }
        return found
    }

    private var lostTexts: [String] {
        result.edges.filter { groups[$0.source] != nil && groups[$0.target] != nil }.compactMap { edge in
            guard let arrow = arrows[edge.id] else { return nil }
            let wanted = [arrow.sourceLabel, arrow.label, arrow.targetLabel], found = [edge.sourceLabel, edge.label, edge.targetLabel]
            let isRight = zip(wanted, found).allSatisfy { $0?.width == $1?.width && $0?.height == $1?.height }
            return isRight ? nil : "a text of \(edge.id) is lost"
        }
    }

    /// Texts that lie on a box, on another text or on an arrow. Only the text in the middle lies on its own arrow.
    private var hiddenTexts: [String] {
        var found: [String] = []
        let texts = result.edges.enumerated().flatMap { number, edge in edge.texts.map { (number: number, edge: edge, name: $0.name, frame: $0.frame) } }
        for (n, text) in texts.enumerated() {
            guard let source = groups[text.edge.source], let target = groups[text.edge.target] else { continue }
            let around = Set(source + target)
            for id in ids where !around.contains(id) && text.frame.covers(frame(id)) { found.append("\(text.name) lies on \(id)") }
            for other in texts[(n + 1)...] where text.frame.covers(other.frame) { found.append("\(text.name) and \(other.name) overlap") }
            let inner = text.frame.insetBy(dx: 0.5, dy: 0.5)
            for (number, edge) in result.edges.enumerated() where number != text.number || text.frame != edge.label?.frame {
                if edge.segments.contains(where: { inner.isCrossed(by: $0) }) { found.append("\(edge.id) runs through \(text.name)") }
            }
        }
        return found
    }

    /// Texts at an end that stand nearer to another line than to their own, or nearer to the other box.
    private var strayTexts: [String] {
        var found: [String] = []
        for edge in result.edges where edge.source != edge.target && edge.points.count >= 2 {
            let ends = [(edge.sourceLabel, "start", edge.source, edge.target), (edge.targetLabel, "end", edge.target, edge.source)]
            for (label, name, box, otherBox) in ends {
                guard let text = label?.frame else { continue }
                func distance(_ edge: PositionedEdge) -> Double { edge.segments.map { text.distance(to: $0) }.min() ?? .infinity }
                let own = distance(edge)
                if own > 8.01 { found.append("the text at the \(name) of \(edge.id) is \(own) away from its line") }
                for other in result.edges where other.id != edge.id && distance(other) < own - 0.01 && !isBehindABorder(other, from: text) {
                    found.append("the text at the \(name) of \(edge.id) is nearer to \(other.id)")
                }
                // Inside of a group the title can stand between its border and the text.
                let isInside = groups[edge.source]!.contains(edge.target) || groups[edge.target]!.contains(edge.source)
                if !isInside, text.distance(toBorderOf: frame(box)) > text.distance(toBorderOf: frame(otherBox)) {
                    found.append("the text at the \(name) of \(edge.id) is at the other end")
                }
            }
        }
        return found
    }

    /// Whether an arrow runs inside a group and the text stands outside of it.
    private func isBehindABorder(_ edge: PositionedEdge, from text: CGRect) -> Bool {
        let around = groups[edge.source]!.contains(edge.target) ? edge.target : groups[edge.target]!.contains(edge.source) ? edge.source : nil
        return around.map { !frame($0).intersects(text) } ?? false
    }

    /// Two arrows on one line that neither leave the same box nor enter the same box, or do not look the same there.
    private var sharedLines: [String] {
        var found: [String] = []
        for (n, a) in result.edges.enumerated() {
            for b in result.edges[(n + 1)...] {
                if a.source == b.source, arrows[a.id]?.sourceKind == arrows[b.id]?.sourceKind { continue }
                if a.target == b.target, arrows[a.id]?.targetKind == arrows[b.id]?.targetKind { continue }
                if a.segments.contains(where: { s in b.segments.contains { s.shares($0) } }) { found.append("\(a.id) and \(b.id) share a line") }
            }
        }
        return found
    }

    /// Arrows between the same two boxes that lie on each other.
    private var doubleLines: [String] {
        var found: [String] = []
        for (n, a) in result.edges.enumerated() {
            for b in result.edges[(n + 1)...] where Set([a.source, a.target]) == [b.source, b.target] {
                if a.segments.contains(where: { s in b.segments.contains { s.shares($0) } }) { found.append("\(a.id) and \(b.id) lie on each other") }
            }
        }
        return found
    }

    /// Anything beyond the size of the picture.
    private var outside: [String] {
        let page = CGRect(x: 0, y: 0, width: result.size.width, height: result.size.height).insetBy(dx: -0.01, dy: -0.01)
        var found = ids.filter { !page.contains(frame($0)) }.map { "\($0) is outside of the picture" }
        for edge in result.edges {
            if edge.points.contains(where: { !page.contains(CGPoint(x: $0.x, y: $0.y)) }) { found.append("\(edge.id) is outside of the picture") }
            for text in edge.texts where !page.contains(text.frame) { found.append("\(text.name) is outside of the picture") }
        }
        return found
    }
}

// MARK: - Geometry

struct Segment {
    var from: Point
    var to: Point

    /// Whether both lie on one line and cover each other for more than half a point.
    func shares(_ other: Segment) -> Bool {
        let length = from.distance(to: to)
        guard length > 0.5, other.from.distance(to: other.to) > 0.5 else { return false }
        let ux = (to.x - from.x) / length, uy = (to.y - from.y) / length
        func place(_ p: Point) -> (along: Double, beside: Double) {
            let dx = p.x - from.x, dy = p.y - from.y
            return (dx * ux + dy * uy, abs(dx * uy - dy * ux))
        }
        let a = place(other.from), b = place(other.to)
        guard a.beside < 0.1, b.beside < 0.1 else { return false }
        return min(length, max(a.along, b.along)) - max(0, min(a.along, b.along)) > 0.5
    }

    func crosses(_ other: Segment) -> Bool {
        func side(_ p: Point, of line: Segment) -> Double {
            (line.to.x - line.from.x) * (p.y - line.from.y) - (line.to.y - line.from.y) * (p.x - line.from.x)
        }
        return side(from, of: other) * side(to, of: other) < 0 && side(other.from, of: self) * side(other.to, of: self) < 0
    }
}

extension PositionedNode {
    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    /// Whether the point is where a line from the middle of the shape leaves it.
    func hasOnOutline(_ point: Point) -> Bool {
        let middle = Point(x: frame.midX, y: frame.midY)
        let beyond = Point(x: middle.x + (point.x - middle.x) * 100, y: middle.y + (point.y - middle.y) * 100)
        let border = shape.geometry.intersect(center: middle, size: Size(width: width, height: height), outsidePoint: beyond)
        return border.distance(to: point) < 0.5
    }
}

extension PositionedLabel {
    var frame: CGRect { CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height) }
}

extension Point {
    func distance(to line: Segment) -> Double {
        let dx = line.to.x - line.from.x, dy = line.to.y - line.from.y, square = dx * dx + dy * dy
        let share = square > 0 ? max(0, min(1, ((x - line.from.x) * dx + (y - line.from.y) * dy) / square)) : 0
        return distance(to: Point(x: line.from.x + share * dx, y: line.from.y + share * dy))
    }
}

extension PositionedEdge {
    var segments: [Segment] { zip(points, points.dropFirst()).map { Segment(from: $0, to: $1) } }

    var texts: [(name: String, frame: CGRect)] {
        [(sourceLabel, "the text at the start of \(id)"), (label, "the text of \(id)"), (targetLabel, "the text at the end of \(id)")]
            .compactMap { label, name in label.map { (name, $0.frame) } }
    }
}

extension CGRect {
    /// Whether both share an area, not only a border.
    func covers(_ other: CGRect) -> Bool {
        let common = intersection(other)
        return !common.isNull && common.width > 0.01 && common.height > 0.01
    }

    func distance(to other: CGRect) -> Double {
        let dx = max(other.minX - maxX, minX - other.maxX, 0), dy = max(other.minY - maxY, minY - other.maxY, 0)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// How far the outline of a box is away, from inside or from outside.
    func distance(toBorderOf box: CGRect) -> Double {
        box.contains(self) ? min(minX - box.minX, box.maxX - maxX, minY - box.minY, box.maxY - maxY) : distance(to: box)
    }

    /// How far a line is away.
    func distance(to line: Segment) -> Double {
        if isCrossed(by: line) { return 0 }
        let corners = [Point(x: minX, y: minY), Point(x: maxX, y: minY), Point(x: minX, y: maxY), Point(x: maxX, y: maxY)]
        let ends = [line.from, line.to].map { distance(to: CGRect(x: $0.x, y: $0.y, width: 0, height: 0)) }
        return (corners.map { $0.distance(to: line) } + ends).min()!
    }

    /// Whether a line passes through the inside (Liang and Barsky).
    func isCrossed(by segment: Segment) -> Bool {
        guard width > 0, height > 0 else { return false }
        let dx = segment.to.x - segment.from.x, dy = segment.to.y - segment.from.y
        var enter = 0.0, leave = 1.0
        for (step, room) in [(-dx, segment.from.x - minX), (dx, maxX - segment.from.x), (-dy, segment.from.y - minY), (dy, maxY - segment.from.y)] {
            if step == 0 {
                if room <= 0 { return false }
            } else if step < 0 {
                enter = max(enter, room / step)
            } else {
                leave = min(leave, room / step)
            }
        }
        return enter < leave
    }
}

// MARK: - Random graphs

let allShapes: [NodeShape] = [
    .rectangle, .roundedRect, .stadium, .circle, .ellipse, .diamond, .hexagon, .parallelogram, .parallelogramAlt,
    .trapezoid, .trapezoidAlt, .subroutine, .cylindrical, .doubleCircle, .asymmetric, .bar, .person,
]

/// Random numbers that are the same in each run (SplitMix64).
struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &self) < percent }

    mutating func options() -> LayoutOptions {
        LayoutOptions(
            direction: [.topToBottom, .bottomToTop, .leftToRight, .rightToLeft].randomElement(using: &self)!,
            edgeRouting: chance(50) ? .orthogonal : .polyline,
            layeredOptions: LayeredOptions(
                nodePlacement: chance(80) ? .brandesKoepf : .simple,
                crossingMinimization: chance(80) ? .barycenter : .median,
                cycleBreaking: chance(80) ? .depthFirst : .greedy
            )
        )
    }

    mutating func box(_ id: String) -> LayoutNode {
        LayoutNode(
            id: id, width: .random(in: 30...260, using: &self).rounded(), height: .random(in: 30...200, using: &self).rounded(),
            shape: allShapes.randomElement(using: &self)!
        )
    }

    /// - Parameter endTexts: how many ends of a hundred have a text.
    mutating func arrows(_ count: Int, between ids: [String], loops: Int = 5, endTexts: Int = 0) -> [LayoutEdge] {
        let kinds: [String?] = chance(50) ? [nil] : [nil, "a", "b"]
        return (0..<count).map { n in
            let source = ids.randomElement(using: &self)!
            var target = ids.randomElement(using: &self)!
            while target == source && !chance(loops) && ids.count > 1 { target = ids.randomElement(using: &self)! }
            let label = chance(40) ? LabelSize(width: .random(in: 10...180, using: &self).rounded(), height: 16) : nil
            var arrow = LayoutEdge(
                id: "\(n):\(source)>\(target)", source: source, target: target, label: label,
                sourceKind: kinds.randomElement(using: &self)!, targetKind: kinds.randomElement(using: &self)!
            )
            if endTexts > 0 {
                if chance(endTexts) { arrow.sourceLabel = LabelSize(width: .random(in: 6...50, using: &self).rounded(), height: 15) }
                if chance(endTexts) { arrow.targetLabel = LabelSize(width: .random(in: 6...50, using: &self).rounded(), height: 15) }
            }
            return arrow
        }
    }
}
