import DiagramRenderer
import LayoutEngine
import ParserCore
import SwiftUI
import XCTest
@testable import MermaidRenderer

/// Class diagrams: what the text says must be in the drawing.
final class ClassDrawingTests: XCTestCase {

    private func draw(_ lines: String..., file: StaticString = #filePath, line: UInt = #line) -> MermaidDrawing {
        let drawing = MermaidDrawing((["classDiagram"] + lines).joined(separator: "\n"))
        XCTAssertEqual(drawing.diagnostics.map(\.message), [], file: file, line: line)
        return drawing
    }

    private func table(_ title: String..., blocks: [[String]] = []) -> NodeTable {
        var cells = title.map { NodeTable.Cell($0) }
        cells[cells.count - 1].isBold = true
        return NodeTable(title: cells, blocks: blocks.map { $0.map { [.init($0)] } })
    }

    // MARK: - Classes

    func test_MR50_nameOfAClass() throws {
        let drawing = draw(
            "class A", "class B[\"A label #lt;3\"]", "class List~T~", "class M~K, V~[\"Map\"]", "class `Two words`", "A --> C", "<<interface>> A", "class D {", "<<enumeration>>", "}"
        )
        XCTAssertEqual(drawing.tree, "A B List M Two words C D")
        XCTAssertEqual(drawing.nodeTables, [
            "A": table("«interface»", "A"), "B": table("A label <3"), "List": table("List<T>"), "M": table("Map<K, V>"),
            "Two words": table("Two words"), "C": table("C"), "D": table("«enumeration»", "D"),
        ])
        XCTAssertEqual(drawing.nodeLabels, [:])
        for node in drawing.nodes {
            let size = try XCTUnwrap(drawing.nodeTables[node.id]).size(fontSize: drawing.style.nodeFontSize)
            XCTAssertEqual(node.shape, .rectangle)
            XCTAssertEqual(Size(width: node.width, height: node.height), size, node.id)
        }
    }

    func test_MR51_membersOfAClass() {
        let drawing = draw(
            "class A {", "+String name", "-id : int", "+getName() String", "#List~int~ values", "~run(int a, List~Set~S~~ b, c)", "plain", "+wait()", "}",
            "A : -value : Map~K, V~"
        )
        XCTAssertEqual(drawing.nodeTables, ["A": table("A", blocks: [
            ["+String name", "-id : int", "#List<int> values", "plain", "-value : Map<K, V>"],
            ["+getName() : String", "~run(int a, List<Set<S>> b, c)", "+wait()"],
        ])])
    }

    /// A class with only fields or only methods has one block.
    func test_MR51_onlyOneKindOfMembers() {
        let drawing = draw("class A {", "+int a", "}", "class B {", "+b()", "}", "class C {", "}")
        XCTAssertEqual(drawing.nodeTables, ["A": table("A", blocks: [["+int a"]]), "B": table("B", blocks: [["+b()"]]), "C": table("C")])
    }

    func test_MR51_staticAndAbstractMembers() {
        let cells = draw("class A {", "+int count$", "+int plain", "+draw()*", "+make()$ A", "+both()*$", "}").nodeTables["A"]?.blocks.flatMap { $0.flatMap { $0 } }
        XCTAssertEqual(cells, [
            .init("+int count", isUnderlined: true), .init("+int plain"), .init("+draw()", isItalic: true), .init("+make() : A", isUnderlined: true),
            .init("+both()", isItalic: true, isUnderlined: true),
        ])
    }

    /// The sign is not part of the text: `#lt;` would be a code.
    func test_MR51_signs() {
        let drawing = draw("class A {", "#lt;", "#int a#gt;b", "}")
        XCTAssertEqual(drawing.nodeTables["A"], table("A", blocks: [["#lt;", "#int a>b"]]))
    }

    // MARK: - Relations

    func test_MR52_linesAndHeads() {
        let heads: [(String, ArrowStyle)] = [("", .none), ("<", .arrow), ("<|", .hollowArrow), ("*", .diamond), ("o", .hollowDiamond), ("()", .hollowCircle)]
        let mirrored = ["<": ">", "<|": "|>"]
        for (start, source) in heads {
            for (end, target) in heads {
                for line in ["--", ".."] {
                    let arrow = "\(start)\(line)\(mirrored[end] ?? end)", drawing = draw("A \(arrow) B")
                    XCTAssertEqual(drawing.arrows, ["A>B"], arrow)
                    let look = drawing.style.edgeStyles["0"] ?? .init()
                    XCTAssertEqual(look.arrowStyle ?? drawing.style.arrowStyle, target, arrow)
                    XCTAssertEqual(look.sourceArrowStyle ?? .none, source, arrow)
                    XCTAssertEqual(look.strokePattern, line == ".." ? .dashed(lengths: [3, 3]) : nil, arrow)
                    XCTAssertNil(look.strokeWidth, arrow)
                }
            }
        }
    }

    /// As in flowcharts, the app decides how a plain arrowhead looks.
    func test_MR52_ownArrowhead() {
        var style = DiagramStyle.mermaid
        style.arrowStyle = .openArrow
        let looks = MermaidDrawing("classDiagram\nA <--> B\nA <|-- C", style: style).style.edgeStyles
        XCTAssertEqual(looks["0"], .init(sourceArrowStyle: .openArrow))
        XCTAssertEqual(looks["1"], .init(arrowStyle: ArrowStyle.none, sourceArrowStyle: .hollowArrow))
    }

    func test_MR52_placesAndTexts() throws {
        let drawing = draw("Animal <|-- Dog : is<br>an", "Dog --> Animal", "Dog --> Dog : a \"loop\"")
        XCTAssertLessThan(try drawing.node("Animal").frame.maxY, try drawing.node("Dog").frame.minY)
        XCTAssertEqual(drawing.arrows, ["Animal>Dog", "Dog>Animal", "Dog>Dog"])
        XCTAssertEqual(drawing.edgeLabels, ["0": "is\nan", "2": "a \"loop\""])
        XCTAssertNotNil(try drawing.edge("0").label)
        XCTAssertNil(try drawing.edge("1").label)
    }

    /// All lines of an inheritance leave the parent together, and others beside them.
    func test_MR52_linesWithDifferentHeadsDoNotMeet() throws {
        for parts in [("", ""), ("namespace N {\n", "\n}")] {
            let drawing = draw(parts.0 + "class Animal" + parts.1, "Animal <|-- B", "Animal <|-- C", "Animal *-- D", "Animal <|.. E")
            XCTAssertEqual(try drawing.edge("0").points.first?.x, try drawing.edge("1").points.first?.x)
            let distances = drawing.distancesOfArrows(below: "Animal")
            XCTAssertEqual(distances.count, 2)
            // A triangle is 12 points wide.
            XCTAssertGreaterThan(try XCTUnwrap(distances.min()), 13, parts.0)
        }
        // Not even if a line can be straight that way
        let distances = draw("Animal <|-- Duck", "Animal <|.. Fish", "Animal *-- Leg", "Animal o-- Owner").distancesOfArrows(below: "Animal")
        XCTAssertEqual(distances.count, 3)
        XCTAssertGreaterThan(try XCTUnwrap(distances.min()), 13)
    }

    func test_MR53_textsAtTheEnds() throws {
        let drawing = draw("Customer \"1\" --> \"0..*\" Order : places", "Order --> \"many #gt; 1\" Item", "Item \"\" -- A")
        XCTAssertEqual(drawing.sourceLabels, ["0": "1"])
        XCTAssertEqual(drawing.targetLabels, ["0": "0..*", "1": "many > 1"])
        XCTAssertEqual(drawing.edgeLabels, ["0": "places"])
        let edge = try drawing.edge("0"), start = try XCTUnwrap(edge.sourceLabel), end = try XCTUnwrap(edge.targetLabel)
        XCTAssertEqual(Size(width: end.width, height: end.height), TextSize.of("0..*", fontSize: drawing.style.edgeFontSize))
        XCTAssertLessThan(start.frame.midY, try XCTUnwrap(edge.label).frame.midY)
        XCTAssertGreaterThan(end.frame.midY, try XCTUnwrap(edge.label).frame.midY)
        XCTAssertNil(try drawing.edge("1").sourceLabel)
        XCTAssertNil(try drawing.edge("2").sourceLabel)
    }

    // MARK: - Namespaces

    func test_MR54_namespaces() {
        let drawing = draw("class A", "namespace One.Two {", "class B", "class C", "}", "B --> D", "namespace Three {", "class D", "}", "A --> B")
        XCTAssertEqual(drawing.tree, "A One.Two(B C) Three(D)")
        XCTAssertEqual(drawing.nodeLabels, ["One.Two": "One.Two", "Three": "Three"])
        XCTAssertNil(drawing.style.nodeStyles["Three"])
    }

    func test_MR54_nestedNamespaces() {
        var drawing = draw(
            "namespace Outer {", "class A", "namespace Inner {", "class B", "namespace Innermost {", "class C", "}", "}", "class D", "}", "namespace Other {", "class E", "}"
        )
        XCTAssertEqual(drawing.tree, "Outer(A Inner(B Innermost(C)) D) Other(E)")
        // The order in which the text ends them does not matter, and neither does a block before.
        drawing = draw("namespace A {", "class a", "}", "namespace B {", "class b", "}", "namespace A {", "namespace B {", "class c", "}", "}")
        XCTAssertEqual(drawing.tree, "A(a B(b c))")
    }

    /// The text can end before the namespaces do.
    func test_MR54_openNamespaces() {
        let drawing = MermaidDrawing("classDiagram\nnamespace A {\nclass a\nnamespace B {\nclass b")
        XCTAssertEqual(drawing.tree, "A(a B(b))")
    }

    /// As in Mermaid, the last namespace that names a class has it, but an inner one counts more than those around it.
    func test_MR54_classInSeveralNamespaces() {
        let drawing = draw("namespace A {", "class x", "class a", "}", "namespace B {", "class b", "class x", "}")
        XCTAssertEqual(drawing.tree, "A(a) B(x b)")
    }

    func test_MR54_emptyNamespace() {
        let drawing = draw("namespace Empty {", "}", "class A", "namespace Outer {", "namespace Inner {", "}", "}")
        XCTAssertEqual(drawing.tree, "A Empty Outer(Inner)")
        for id in ["Empty", "Inner"] {
            XCTAssertEqual(drawing.style.nodeStyles[id]?.fillColor, DiagramStyle.mermaid.groupFillColor)
            XCTAssertEqual(drawing.nodeLabels[id], id)
        }
    }

    /// Both are drawn. The class has the name as its ID, because relations mean the class.
    func test_MR54_namespaceWithTheNameOfAClass() throws {
        let drawing = draw("namespace Shape {", "class Shape", "class Circle", "}", "Shape <|-- Circle")
        XCTAssertEqual(drawing.layout?.nodes.map { drawing.nodeLabels[$0.id] }, ["Shape"])
        XCTAssertEqual(drawing.layout?.nodes.first?.children.map(\.id), ["Shape", "Circle"])
        XCTAssertEqual(drawing.nodeTables["Shape"], table("Shape"))
        XCTAssertEqual(try drawing.edge("0").points.count, 2)
    }

    // MARK: - Notes

    func test_MR55_notes() throws {
        let drawing = draw("class A", "note for A \"one\\ntwo\"", "note \"For all\"", "A --> B")
        XCTAssertEqual(drawing.nodes.map { drawing.nodeLabels[$0.id] ?? $0.id }, ["one\ntwo", "A", "B", "For all"])
        let note = try drawing.node(drawing.edges[1].source)
        XCTAssertEqual(drawing.nodeLabels[note.id], "one\ntwo")
        XCTAssertEqual(drawing.arrows, ["A>B", "\(note.id)>A"])
        XCTAssertEqual(drawing.style.edgeStyles[drawing.edges[1].id], .init(arrowStyle: ArrowStyle.none, strokePattern: .dashed(lengths: [3, 3])))
        XCTAssertEqual(drawing.style.nodeStyles[note.id]?.fillColor, DiagramStyle.mermaid.groupFillColor)
        XCTAssertLessThan(note.frame.maxY, try drawing.node("A").frame.minY)
    }

    /// A note stands where its class is, and one without a class where the text has it.
    func test_MR55_notesInNamespaces() {
        let drawing = draw("namespace N {", "class A", "note \"inside\"", "}", "note for A \"for A\"", "note \"outside\"")
        XCTAssertEqual(drawing.layout?.nodes.map { drawing.nodeLabels[$0.id] }, ["N", "outside"])
        XCTAssertEqual(drawing.layout?.nodes.first?.children.map { drawing.nodeLabels[$0.id] ?? $0.id }, ["for A", "A", "inside"])
    }

    // MARK: - The whole diagram

    func test_MR56_directionAndTitle() throws {
        for (direction, isLevel, isForward) in [("TB", false, true), ("BT", false, false), ("LR", true, true), ("RL", true, false)] {
            let drawing = draw("direction \(direction)", "A --> B"), a = try drawing.node("A").middle, b = try drawing.node("B").middle
            XCTAssertEqual(isLevel ? a.y : a.x, isLevel ? b.y : b.x, accuracy: 1e-6, direction)
            XCTAssertEqual(isLevel ? a.x < b.x : a.y < b.y, isForward, direction)
        }
        let titled = MermaidDrawing("---\ntitle: Shapes\n---\nclassDiagram\nclass A")
        XCTAssertEqual(titled.nodes.compactMap { titled.nodeLabels[$0.id] }, ["Shapes"])
    }

    /// The colours of the text are not used yet, and they give no message.
    func test_MR56_colours() {
        let drawing = draw("class A:::red", "classDef red fill:#f00", "style A fill:#0f0", "click A href \"https://example.com\"")
        XCTAssertEqual(drawing.style.nodeStyles, [:])
    }
}
