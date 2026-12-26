import MermaidCore
import ParserCore
import XCTest

/// What stands in `@{ … }` behind the name of a node or of an edge.
final class FlowchartPropertiesTests: XCTestCase {

    /// The names of Mermaid 11.4, as far as one of the shapes in brackets looks the same.
    func test_FP06_shapeNames() {
        let shapes: [FlowchartNodeShape: String] = [
            .rectangle: "rect proc process rectangle", .roundedRect: "rounded event", .stadium: "stadium terminal pill",
            .subroutine: "fr-rect subprocess subproc framed-rectangle subroutine", .cylinder: "cyl db database cylinder",
            .circle: "circle circ", .doubleCircle: "dbl-circ double-circle", .rhombus: "diam decision diamond question",
            .hexagon: "hex hexagon prepare", .asymmetric: "odd", .parallelogram: "lean-r lean-right in-out",
            .parallelogramAlt: "lean-l lean-left out-in", .trapezoid: "trap-b priority trapezoid-bottom trapezoid",
            .trapezoidAlt: "trap-t manual trapezoid-top inv-trapezoid",
        ]
        for (shape, names) in shapes {
            for name in names.split(separator: " ") {
                XCTAssertEqual(nodes("A@{ shape: \(name) } --> B"), ["A \(shape)", "B"], "\(name)")
            }
        }
    }

    func test_FP07_unknownShapeIsARectangle() {
        let (diagram, diagnostics) = parseFlowchart("A@{ shape: docs, label: \"Files\" } --> B")
        XCTAssertEqual(diagram?.nodes.map(\.shape), [.rectangle, .default])
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagnostics.all.map(\.message), ["Shape 'docs' is not supported; a rectangle takes its place"])
        XCTAssertFalse(diagnostics.hasErrors)
    }

    func test_FP14_shapeAndLabel() {
        XCTAssertEqual(nodes("A@{ shape: diam, label: \"Ready?\" } --> B@{label: Some text,shape: circle}"), ["A rhombus: Ready?", "B circle: Some text"])
        XCTAssertEqual(arrows("A@{ shape: diam, label: \"Ready?\" } --> B@{label: Some text,shape: circle}").count, 1)
        XCTAssertEqual(nodes("A@{ label: \"a } b, c: d\" } & B[b]@{ shape: circle } --> C"), ["A: a } b, c: d", "B circle: b", "C"])
        XCTAssertEqual(nodes("A@{} --> B"), ["A", "B"])
    }

    /// The entries can stand on lines of their own, with or without a comma. A text can go over several lines.
    func test_FP14_entriesOnSeveralLines() {
        let (diagram, diagnostics) = parseFlowchart("A@{\n  shape: circle\n  label: \"One\n  two\"\n} --> B@{ shape: hex,\n label: \"B\" }\nB --> C")
        XCTAssertEqual(diagram?.nodes.map(\.shape), [.circle, .hexagon, .default])
        XCTAssertEqual(diagram?.nodes.map(\.label), ["One\n  two", "B", nil])
        XCTAssertEqual(diagram?.edges.count, 2)
        XCTAssertTrue(diagnostics.isEmpty)
    }

    /// A missing `}` costs its own line, and not the lines behind it.
    func test_FP14_blockWithoutItsEnd() {
        for block in ["a@{ shape: diam", "a@{ shape: diam,", "a@{ shape: diam, x: {"] {
            for rest in ["b --> c", "b --> c\nd@{ shape: cyl }", "b --> c{c}"] {
                let (diagram, diagnostics) = parseFlowchart("\(block)\n\(rest)")
                XCTAssertEqual(diagram?.nodes.first?.shape, .rhombus, block + rest)
                XCTAssertEqual(diagram?.edges.map(\.to), ["c"], block + rest)
                XCTAssertEqual(diagnostics.errors.map(\.message), ["The '@{' of 'a' is not closed; expected '}'"], block + rest)
                XCTAssertEqual(diagnostics.errors.first?.range.start.line, 1, block + rest)
            }
        }
        XCTAssertEqual(nodes("a@{ shape: diam }}\nb"), ["a rhombus", "b"])
        XCTAssertEqual(nodes("a@{ label: |\n  one\n  two\n}\nb"), ["a: |", "b"])
    }

    /// The entries change only what they name.
    func test_FP14_entriesOfAKnownNode() {
        XCTAssertEqual(nodes("A{a}:::red --> B[b]\nA@{ label: \"new\" }\nB@{ shape: circle }"), ["A rhombus: new", "B circle: b"])
        let classes = parseFlowchart("A:::red\nA@{ label: \"new\" }:::blue").diagram?.nodes.first?.styleClasses
        XCTAssertEqual(classes, ["red", "blue"])
    }

    func test_FP15_otherEntriesAreReported() {
        let (diagram, diagnostics) = parseFlowchart("A@{ icon: \"fa:user\", label: \"User\", w: 60 }")
        XCTAssertEqual(diagram?.nodes.map(\.label), ["User"])
        XCTAssertEqual(diagnostics.all.map(\.message), [
            "Unrecognized text 'icon: \"fa:user\"' is left out of the diagram", "Unrecognized text 'w: 60' is left out of the diagram",
        ])
    }

    /// Behind the name of an edge they are about the edge.
    func test_FP35_entriesOfAnEdge() {
        let (diagram, diagnostics) = parseFlowchart("A e1@--> B\ne1@{ animate: true }")
        XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B"])
        XCTAssertEqual(diagnostics.all.map(\.message), ["Unrecognized text 'animate: true' is left out of the diagram"])
    }

    /// An edge never ends at a node that the diagram does not have.
    func test_FP35_nodeWithTheNameOfAnEdge() {
        XCTAssertEqual(nodes("A e1@--> B\ne1 --> C"), ["A", "B", "e1", "C"])
        XCTAssertEqual(arrows("A e1@--> B\nC --> e1@{ animate: true }").count, 1)
    }
}
