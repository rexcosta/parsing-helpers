import DiagramRenderer
import LayoutEngine
import ParserCore
import SwiftUI
import XCTest
@testable import MermaidRenderer

/// State diagrams: what the text says must be in the drawing.
final class StateDrawingTests: XCTestCase {

    private func draw(_ lines: String..., file: StaticString = #filePath, line: UInt = #line) -> MermaidDrawing {
        let drawing = MermaidDrawing((["stateDiagram-v2"] + lines).joined(separator: "\n"))
        XCTAssertEqual(drawing.diagnostics.map(\.message), [], file: file, line: line)
        return drawing
    }

    private let line = Color.black

    // MARK: - States

    func test_MR40_statesHaveTheirDescriptionOrName() throws {
        let drawing = draw("A", "state \"Long name\" as B", "C : first", "C : 1 #lt; 2", "state \"\" as D")
        XCTAssertEqual(drawing.tree, "A B C D")
        XCTAssertEqual(drawing.nodeLabels, ["A": "A", "B": "Long name", "C": "first\n1 < 2"])
        XCTAssertEqual(Set(drawing.nodes.map(\.shape)), [.roundedRect])
        XCTAssertGreaterThan(try drawing.node("C").height, try drawing.node("A").height)
    }

    func test_MR41_startAndEnd() throws {
        let drawing = draw("[*] --> A", "A --> [*]", "[*] --> B", "B --> [*]", "A --> B")
        XCTAssertEqual(drawing.nodes.count, 4)
        let start = try drawing.node(drawing.edge("0").source), end = try drawing.node(drawing.edge("1").target)
        XCTAssertEqual(drawing.arrows, ["\(start.id)>A", "A>\(end.id)", "\(start.id)>B", "B>\(end.id)", "A>B"])
        XCTAssertEqual(start.shape, .circle)
        XCTAssertEqual(end.shape, .doubleCircle)
        XCTAssertEqual(drawing.style.nodeStyles, [start.id: .init(fillColor: line), end.id: .init(innerFillColor: line)])
        XCTAssertEqual(drawing.nodeLabels, ["A": "A", "B": "B"])
        XCTAssertLessThan(max(start.width, start.height, end.width, end.height), 20)
        XCTAssertLessThan(start.frame.maxY, try drawing.node("A").frame.minY)
        XCTAssertGreaterThan(end.frame.minY, try drawing.node("B").frame.maxY)
    }

    func test_MR41_startToEnd() throws {
        let drawing = MermaidDrawing("stateDiagram-v2\n[*] --> [*]")
        XCTAssertEqual(drawing.nodes.map(\.shape), [.circle, .doubleCircle])
        XCTAssertEqual(try drawing.edge("0").points.count, 2)
    }

    // MARK: - Composite states

    func test_MR42_compositeState() throws {
        let drawing = draw(
            "[*] --> First", "state First {", "[*] --> a", "a --> Second", "state \"The second\" as Second {", "direction LR", "b --> c", "}", "}",
            "First --> [*]"
        )
        let first = try drawing.node("First"), second = try drawing.node("Second")
        XCTAssertEqual(first.children.map(\.shape), [.circle, .roundedRect, .rectangle])
        XCTAssertEqual(second.children.map(\.id), ["b", "c"])
        XCTAssertEqual(drawing.nodeLabels["First"], "First")
        XCTAssertEqual(drawing.nodeLabels["Second"], "The second")
        XCTAssertNil(drawing.style.nodeStyles["First"])
        XCTAssertLessThan(try drawing.node("b").frame.maxX, try drawing.node("c").frame.minX)
        // The diagram and the state have a start point each
        XCTAssertNotEqual(try drawing.edge("0").source, try drawing.edge("1").source)
        XCTAssertEqual(drawing.nodes.filter { $0.shape == .circle }.count, 2)
    }

    func test_MR42_emptyCompositeState() throws {
        let drawing = draw("state A {", "}", "A --> B")
        XCTAssertEqual(drawing.tree, "A B")
        XCTAssertEqual(drawing.style.nodeStyles["A"]?.fillColor, DiagramStyle.mermaid.groupFillColor)
        XCTAssertEqual(drawing.nodeLabels["A"], "A")
    }

    func test_MR43_regions() throws {
        for (direction, isLevel) in [("TB", true), ("LR", false)] {
            let drawing = draw(
                "direction \(direction)", "state A {", "[*] --> a", "a --> b", "--", "[*] --> c", "--", "direction \(isLevel ? "LR" : "TB")", "d --> e", "}"
            )
            let regions = try drawing.node("A").children
            XCTAssertEqual(regions.map { $0.children.map(\.id).suffix(2).joined(separator: " ") }.first, "a b")
            XCTAssertEqual(regions.map(\.children.count), [3, 2, 2])
            for region in regions {
                XCTAssertNil(drawing.nodeLabels[region.id])
                XCTAssertEqual(drawing.style.nodeStyles[region.id], .init(strokePattern: .dashed()))
            }
            for (one, next) in zip(regions, regions.dropFirst()) {
                XCTAssertLessThan(isLevel ? one.frame.maxX : one.frame.maxY, isLevel ? next.frame.minX : next.frame.minY)
            }
            // A region has its own direction
            let d = try drawing.node("d").frame, e = try drawing.node("e").frame
            XCTAssertLessThan(isLevel ? d.maxX : d.maxY, isLevel ? e.minX : e.minY)
        }
    }

    func test_MR43_emptyRegionIsNotDrawn() throws {
        let drawing = MermaidDrawing("stateDiagram-v2\nstate A {\na\n--\n}\nstate B {\n--\n}")
        XCTAssertEqual(try drawing.node("A").children.count, 1)
        XCTAssertEqual(try drawing.node("B").children.count, 0)
    }

    // MARK: - Signs

    func test_MR44_choice() throws {
        let drawing = draw("state if_state <<choice>>", "A --> if_state", "if_state --> B : yes", "if_state --> C : no")
        let choice = try drawing.node("if_state")
        XCTAssertEqual(choice.shape, .diamond)
        XCTAssertNil(drawing.nodeLabels["if_state"])
        XCTAssertLessThan(max(choice.width, choice.height), 40)
        XCTAssertEqual(drawing.edgeLabels, ["1": "yes", "2": "no"])
    }

    func test_MR44_forkAndJoinLieAcrossTheFlow() throws {
        for (direction, isLying) in [("TB", true), ("LR", false)] {
            let drawing = draw(
                "direction \(direction)", "state f <<fork>>", "state j <<join>>", "[*] --> f", "f --> A", "f --> B", "A --> j", "B --> j", "j --> C"
            )
            for id in ["f", "j"] {
                let bar = try drawing.node(id)
                XCTAssertEqual(bar.width > 4 * bar.height, isLying, id)
                XCTAssertEqual(bar.height > 4 * bar.width, !isLying, id)
                XCTAssertNil(drawing.nodeLabels[id])
                XCTAssertEqual(drawing.style.nodeStyles[id], .init(fillColor: line))
            }
        }
    }

    // MARK: - Notes

    func test_MR45_notes() throws {
        let drawing = draw("A --> B", "note right of A", "  Two lines:", "  this one, too", "end note", "note left of B : Before B")
        XCTAssertEqual(drawing.arrows.first, "A>B")
        XCTAssertEqual(drawing.edges.count, 3)
        XCTAssertEqual(drawing.nodes.count, 4)
        let behind = try drawing.node(drawing.edges[1].target), before = try drawing.node(drawing.edges[2].source)
        XCTAssertEqual(drawing.arrows.dropFirst(), ["A>\(behind.id)", "\(before.id)>B"])
        XCTAssertEqual(drawing.nodeLabels[behind.id], "Two lines:\nthis one, too")
        XCTAssertEqual(drawing.nodeLabels[before.id], "Before B")
        for note in [behind, before] { XCTAssertEqual(note.shape, .rectangle) }
        for edge in drawing.edges.dropFirst() {
            XCTAssertEqual(drawing.style.edgeStyles[edge.id], .init(arrowStyle: ArrowStyle.none, strokePattern: .dashed(lengths: [3, 3])))
        }
        XCTAssertGreaterThan(behind.frame.minY, try drawing.node("A").frame.maxY)
        XCTAssertLessThan(before.frame.maxY, try drawing.node("B").frame.minY)
    }

    func test_MR45_noteIsWhereItsStateIs() throws {
        let drawing = draw("state A {", "a --> b", "}", "note right of b : inside", "note left of A : outside")
        XCTAssertEqual(try drawing.node("A").children.map { drawing.nodeLabels[$0.id] }, ["a", "b", "inside"])
        XCTAssertEqual(drawing.layout?.nodes.map { drawing.nodeLabels[$0.id] }, ["outside", "A"])
    }

    /// It is not clear which point it means, but its text must not get lost.
    func test_MR45_noteOfAStartPoint() {
        let drawing = draw("[*] --> A", "note right of [*] : text")
        XCTAssertEqual(drawing.nodes.compactMap { drawing.nodeLabels[$0.id] }, ["A", "text"])
        XCTAssertEqual(drawing.edges.count, 1)
    }

    // MARK: - One state for each id

    func test_MR46_stateNamedInsideAndOutside() throws {
        var drawing = draw("B --> x", "B : From outside", "state A {", "B --> C", "B : From inside", "}", "C --> x")
        XCTAssertEqual(drawing.tree, "x A(B C)")
        XCTAssertEqual(drawing.nodeLabels["B"], "From outside\nFrom inside")
        XCTAssertEqual(drawing.arrows, ["B>x", "B>C", "C>x"])
        // The last composite state that names it counts
        drawing = draw("state A {", "S --> a", "}", "state B {", "S --> b", "}")
        XCTAssertEqual(drawing.tree, "A(a) B(S b)")
    }

    func test_MR46_contentGivenElsewhere() {
        XCTAssertEqual(draw("state A {", "B --> x", "}", "state B {", "y", "}").tree, "A(B(y) x)")
        XCTAssertEqual(draw("state B {", "y", "}", "state A {", "B --> x", "}").tree, "A(B(y) x)")
        XCTAssertEqual(draw("state A {", "state S {", "a", "}", "}", "state B {", "state S {", "b", "}", "}").tree, "A B(S(a b))")
        XCTAssertEqual(draw("state A {", "state f", "}", "state f <<fork>>").nodes.map(\.shape), [.rectangle, .bar])
    }

    /// Nothing can be inside of itself.
    func test_MR46_circle() {
        XCTAssertEqual(draw("state A {", "B --> c", "}", "state B {", "A --> d", "}").tree, "A(B(d) c)")
        XCTAssertEqual(draw("state A {", "state B {", "state A {", "c", "}", "}", "}").tree, "A(B c)")
        XCTAssertEqual(draw("state A {", "state A {", "c", "}", "}").tree, "A(c)")
    }

    // MARK: - Transitions

    func test_MR47_transitionsFollowTheText() throws {
        let drawing = draw("state A {", "a --> b : 1", "state B {", "c --> d : 2", "}", "b --> B : 3", "}", "A --> E : 4 <br> four", "b --> E", "E --> E : 6")
        XCTAssertEqual(drawing.arrows, ["a>b", "c>d", "b>B", "A>E", "b>E", "E>E"])
        XCTAssertEqual(drawing.edges.map(\.id), ["0", "1", "2", "3", "4", "5"])
        XCTAssertEqual(drawing.edgeLabels, ["0": "1", "1": "2", "2": "3", "3": "4\nfour", "5": "6"])
        XCTAssertEqual(drawing.style.edgeStyles, [:])
        for edge in drawing.edges { XCTAssertGreaterThanOrEqual(edge.points.count, 2, edge.id) }
    }

    func test_MR47_directionAndTitle() throws {
        var drawing = MermaidDrawing("---\ntitle: Name\n---\nstateDiagram\ndirection RL\nA --> B")
        XCTAssertLessThan(try drawing.node("B").frame.maxX, try drawing.node("A").frame.minX)
        XCTAssertEqual(drawing.nodes.last.map { drawing.nodeLabels[$0.id] }, "Name")
        drawing = draw("A --> B")
        XCTAssertLessThan(try drawing.node("A").frame.maxY, try drawing.node("B").frame.minY)
    }
}
