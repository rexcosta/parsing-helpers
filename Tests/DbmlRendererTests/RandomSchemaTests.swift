import DiagramRenderer
import LayoutEngine
import XCTest
@testable import DbmlRenderer

/// Whatever a schema looks like: nothing lies on top of something else, and the picture is always the same.
final class RandomSchemaTests: XCTestCase {

    func test_DB04_randomSchemas() {
        for seed in 0..<300 {
            var dice = Dice(state: UInt64(seed))
            let text = dice.schema(), drawing = DbmlRenderer().render(text)
            XCTAssertFalse(drawing.nodes.isEmpty)
            XCTAssertEqual(drawing.problems, [], "schema \(seed):\n\(text)")
            XCTAssertEqual(DbmlRenderer().render(text), drawing, "schema \(seed)")
        }
    }

    /// Texts with a piece missing: a drawing of what is left, and no crash.
    func test_DB05_randomMistakes() {
        for seed in 0..<300 {
            var dice = Dice(state: UInt64(seed) << 32)
            var pieces = dice.schema().split(separator: " ", omittingEmptySubsequences: false)
            for _ in 0..<Int.random(in: 1...4, using: &dice) { pieces.remove(at: Int.random(in: pieces.indices, using: &dice)) }
            let text = pieces.joined(separator: " "), drawing = DbmlRenderer().render(text)
            XCTAssertEqual(drawing.problems, [], "schema \(seed):\n\(text)")
        }
    }
}

// MARK: - What is wrong with a picture

private extension DbmlDrawing {

    /// What a person would see at once, in words.
    var problems: [String] {
        guard let layout else { return [] }
        // Everything but the thickness of the lines is inside of the margin.
        let page = CGRect(x: 0, y: 0, width: layout.size.width, height: layout.size.height).insetBy(dx: 7.99, dy: 7.99)
        var found: [String] = [], boxes: [String: (frame: CGRect, groups: [String])] = [:], texts: [(name: String, frame: CGRect)] = []

        func check(_ nodes: [PositionedNode], in frame: CGRect, _ groups: [String]) {
            for (number, node) in nodes.enumerated() {
                boxes[node.id] = (node.frame, groups)
                if !node.children.isEmpty {
                    let size = TextSize.of(nodeLabels[node.id] ?? "", fontSize: style.nodeFontSize)
                    let title = CGRect(x: node.frame.midX - size.width / 2, y: node.y + style.groupCornerRadius, width: size.width, height: size.height)
                    for child in node.children where child.frame.covers(title) { found.append("\(child.id) lies on the title of \(node.id)") }
                    texts.append((node.id, title))
                }
                if !frame.contains(node.frame) { found.append("\(node.id) sticks out") }
                for other in nodes[(number + 1)...] where node.frame.covers(other.frame) { found.append("\(node.id) lies on \(other.id)") }
                check(node.children, in: node.frame.insetBy(dx: -0.01, dy: -0.01), groups + [node.id])
            }
        }
        check(layout.nodes, in: page, [])

        let titles = texts
        for edge in layout.edges {
            if edge.points.count < 2 { found.append("line \(edge.id) has no points") }
            if !edge.points.allSatisfy({ page.contains(CGPoint(x: $0.x, y: $0.y)) }) { found.append("line \(edge.id) sticks out") }
            // A line may only lie in the groups that its two tables are in.
            let around = Set([edge.source, edge.target].flatMap { boxes[$0]?.groups ?? [] })
            let labels = [edge.sourceLabel, edge.label, edge.targetLabel].compactMap { $0?.frame }
            // Lines are level or upright, so a piece of a line is a box without a width or a height.
            let pieces = zip(edge.points, edge.points.dropFirst()).map { a, b in
                CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).insetBy(dx: -0.01, dy: -0.01)
            }
            for (id, box) in boxes where !around.contains(id) {
                if pieces.contains(where: { box.frame.insetBy(dx: 0.5, dy: 0.5).covers($0) }) { found.append("line \(edge.id) runs through \(id)") }
                if labels.contains(where: { $0.covers(box.frame) }) { found.append("a text of line \(edge.id) lies on \(id)") }
            }
            for title in titles where pieces.contains(where: { title.frame.covers($0) }) { found.append("line \(edge.id) runs through the title of \(title.name)") }
            for label in labels {
                if !page.contains(label) { found.append("a text of line \(edge.id) sticks out") }
                for other in texts where other.frame.covers(label) { found.append("texts of \(other.name) and \(edge.id) overlap") }
                texts.append((edge.id, label))
            }
        }
        return found.sorted()
    }
}

private extension CGRect {
    /// Whether both share an area, not only a border.
    func covers(_ other: CGRect) -> Bool {
        min(maxX, other.maxX) - max(minX, other.minX) > 0.01 && min(maxY, other.maxY) - max(minY, other.minY) > 0.01
    }
}

// MARK: - Random texts

/// Random numbers that are the same in each run (SplitMix64).
private struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &self) < percent }
    mutating func one<T>(of list: [T]) -> T { list[Int.random(in: list.indices, using: &self)] }

    /// A schema of up to twelve tables. Some names are wrong or there twice, as in real texts.
    mutating func schema() -> String {
        let names = [
            "users", "posts", "core.users", "core.\"log entries\"", "\"order items\"", "orders", "public.tags", "a", "\"a.b\"", "a.b", "countries",
            "\"表\"", "sales.orders", "very_long_name_of_a_table_that_is_hard_to_place",
        ].shuffled(using: &self).prefix(.random(in: 1...12, using: &self))
        let columns = ["id", "name", "user_id", "\"first name\"", "created_at", "x", "parent", "\"a, b\""]
        let signs = ["<", ">", ">", ">", "-", "<>", ">?", "?>", "?<?", "-?"]

        var lines = chance(50) ? ["Project \"A shop\" {", "}"] : []
        for name in names {
            lines.append("Table \(name)\(chance(20) ? " as T\(lines.count)" : "") {")
            for column in columns.shuffled(using: &self).prefix(.random(in: 0...8, using: &self)) {
                let notes = ["What it is for", "One of the values that the shop knows, or nothing as long as nobody has chosen one of them"]
                var settings = ["pk", "not null", "unique", "increment", "note: '\(one(of: notes))'"].filter { _ in chance(20) }
                if chance(20) { settings.append("ref: \(one(of: signs)) \(one(of: Array(names))).\(one(of: columns))") }
                lines.append("  \(column) \(one(of: ["int", "varchar(255)", "decimal(10, 2)", "\"double precision\""]))" + (settings.isEmpty ? "" : " [\(settings.joined(separator: ", "))]"))
            }
            if chance(20) { lines.append("  ~common") }
            lines.append("}")
        }
        for number in 0..<Int.random(in: 0...12, using: &self) {
            let left = one(of: Array(names)), right = chance(5) ? "nobody" : one(of: Array(names))
            let keys = chance(20) ? ("(id, name)", "(user_id, \"a, b\")") : (one(of: columns), one(of: columns))
            lines.append("Ref\(chance(30) ? " line_\(number)" : ""): \(left).\(keys.0) \(one(of: signs)) \(right).\(keys.1)")
        }
        for number in 0..<Int.random(in: 0...3, using: &self) {
            lines += ["TableGroup \"group \(number)\" {"] + names.filter { _ in chance(30) } + ["}"]
            if chance(50) { lines += ["Enum kind_\(number) {", "  first [note: 'The usual one']", "  second", "}"] }
            if chance(30) { lines.append("Note: 'Something about all of it'") }
        }
        return (lines + ["TablePartial common {", "  changed_by int [ref: > \(names[0]).id]", "  changed_at timestamp", "}"]).joined(separator: "\n")
    }
}
