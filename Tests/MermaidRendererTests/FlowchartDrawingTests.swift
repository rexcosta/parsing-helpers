import LayoutEngine
import MermaidCore
import ParserTestUtilities
import SwiftUI
import XCTest
@testable import DiagramRenderer
@testable import MermaidRenderer

/// What of a flowchart is drawn, compared with its text.
final class FlowchartDrawingTests: XCTestCase {

    /// The text of a box in each shape.
    private let shapes: [(source: (String) -> String, shape: NodeShape)] = [
        ({ "[\($0)]" }, .rectangle), ({ "(\($0))" }, .roundedRect), ({ "([\($0)])" }, .stadium), ({ "[[\($0)]]" }, .subroutine),
        ({ "[(\($0))]" }, .cylindrical), ({ "((\($0)))" }, .circle), ({ "(((\($0))))" }, .doubleCircle), ({ ">\($0)]" }, .asymmetric),
        ({ "{\($0)}" }, .diamond), ({ "{{\($0)}}" }, .hexagon), ({ "[/\($0)/]" }, .parallelogram), ({ "[\\\($0)\\]" }, .parallelogramAlt),
        ({ "[/\($0)\\]" }, .trapezoid), ({ "[\\\($0)/]" }, .trapezoidAlt), ({ "(-\($0)-)" }, .ellipse),
    ]

    // MARK: - Boxes

    func test_MR20_shapes() throws {
        XCTAssertEqual(try MermaidDrawing("flowchart\nA").node("A").shape, .rectangle)
        for (source, shape) in shapes {
            let drawing = MermaidDrawing("flowchart\nA\(source("a b"))")
            XCTAssertEqual(try drawing.node("A").shape, shape)
            XCTAssertEqual(drawing.nodeLabels, ["A": "a b"], "\(shape)")
        }
    }

    /// The four corners of the text, and the points between them, lie inside of the outline.
    func test_MR21_textFitsIntoItsShape() throws {
        for fontSize in [9.0, 14, 30] {
            for text in ["i", "Start", "a much longer text in one line", "one<br>two<br>three<br>four<br>five", "a longer line<br>and<br>another"] {
                for (source, shape) in shapes {
                    let drawing = MermaidDrawing("flowchart\nA\(source("\"\(text)\""))", style: DiagramStyle(nodeFontSize: fontSize))
                    let node = try drawing.node("A"), size = TextSize.of(LabelText.plain(text), fontSize: fontSize)
                    let outline = ShapeDrawing.outline(of: shape, in: node.frame), middle = ShapeDrawing.textMiddle(of: shape, in: node.frame)
                    for (x, y) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1), (0, -1), (0, 1), (-1, 0), (1, 0), (-1, -0.5), (1, 0.5)] {
                        let point = CGPoint(x: middle.x + x * size.width / 2, y: middle.y + y * size.height / 2)
                        XCTAssertTrue(outline.contains(point), "\(shape), '\(text)' in \(fontSize): \(x) \(y)")
                    }
                    XCTAssertLessThan(max(node.width, node.height), 2.1 * max(size.width, size.height) + 5 * fontSize, "\(shape), '\(text)' in \(fontSize)")
                }
            }
        }
    }

    /// The text of a cylinder stands below its lid.
    func test_MR21_lidOfACylinder() throws {
        let node = try MermaidDrawing("flowchart\nA[(one<br>two<br>three)]").node("A"), size = TextSize.of("one\ntwo\nthree", fontSize: 14)
        let middle = ShapeDrawing.textMiddle(of: .cylindrical, in: node.frame), lid = ShapeDrawing.details(of: .cylindrical, in: node.frame)
        XCTAssertGreaterThan(middle.y - size.height / 2, lid.boundingRect.maxY)
    }

    func test_MR22_texts() {
        let drawing = MermaidDrawing("flowchart\nA[\"a<br>b\"] --> R&D --> C[] --> D[\" \"]\nA --> B1")
        XCTAssertEqual(drawing.nodeLabels, ["A": "a\nb", "R&D": "R&D", "B1": "B1"])
    }

    func test_MR23_boxesInTheOrderOfTheText() {
        XCTAssertEqual(MermaidDrawing("flowchart\nC --> A\nB\nsubgraph one\nX\nend\nD\nA[Text]\nC[Text]").tree, "C A B one(X) D")
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nB\nsubgraph two\nX\nend\nA\nend\nC").tree, "one(B two(X) A) C")
    }

    // MARK: - Arrows

    func test_MR24_arrowsHaveTheirNumberAsId() {
        let drawing = MermaidDrawing("flowchart\nA & B --> C -- x --> D\nsubgraph one\nD --> E\nsubgraph two\nE -->|\"y<br>z\"| F\nend\nF --> D\nend\nD --> A")
        XCTAssertEqual(drawing.edges.map(\.id), ["0", "1", "2", "3", "4", "5", "6"])
        XCTAssertEqual(drawing.arrows, ["A>C", "B>C", "C>D", "D>E", "E>F", "F>D", "D>A"])
        XCTAssertEqual(drawing.edgeLabels, ["2": "x", "4": "y\nz"])
        XCTAssertEqual(drawing.edges.map { $0.label != nil }, [false, false, true, false, true, false, false])
    }

    func test_MR25_heads() {
        func heads(_ arrow: String, _ style: DiagramStyle = .mermaid) -> [ArrowStyle] {
            let style = MermaidDrawing("flowchart\nA \(arrow) B", style: style).style
            return [style.resolvedSourceArrow(for: "0"), style.resolvedTargetArrow(for: "0")]
        }
        let none = ArrowStyle.none
        for (arrow, expected) in [
            ("-->", [none, .arrow]), ("---", [none, none]), ("--o", [none, .circle]), ("--x", [none, .cross]), ("<-->", [.arrow, .arrow]),
            ("o--o", [.circle, .circle]), ("x--x", [.cross, .cross]), ("-.->", [none, .arrow]), ("===", [none, none]),
        ] {
            XCTAssertEqual(heads(arrow), expected, arrow)
        }
        // An app can choose another arrowhead for all arrows.
        XCTAssertEqual(heads("<-->", DiagramStyle(arrowStyle: .openArrow)), [.openArrow, .openArrow])
        XCTAssertEqual(heads("--o", DiagramStyle(arrowStyle: .openArrow)), [none, .circle])
    }

    func test_MR25_lines() {
        let style = MermaidDrawing("flowchart\nA --> B -.-> C ==> D", style: DiagramStyle(edgeStrokeWidth: 2)).style
        XCTAssertEqual((0...2).map { style.edgeStyles["\($0)"]?.strokePattern }, [nil, .dashed(lengths: [3, 3]), nil])
        XCTAssertEqual((0...2).map { style.resolvedEdgeStrokeWidth(for: "\($0)") }, [2, 2, 4])
    }

    /// `~~~` holds its boxes in order, but no line is drawn.
    func test_MR25_invisibleLines() throws {
        let drawing = MermaidDrawing("flowchart\nA ~~~ B --> C")
        XCTAssertEqual(drawing.edges.map(\.id), ["1"])
        XCTAssertLessThan(try drawing.node("A").frame.maxY, try drawing.node("B").frame.minY)
    }

    /// Heads and lines of different kinds do not lie on each other.
    func test_MR25_differentKindsStandSideBySide() throws {
        let drawing = MermaidDrawing("flowchart\nA --> C\nB -.-> C\nD --o C\nE --> C")
        let ends = try (0...3).map { try XCTUnwrap(drawing.edge("\($0)").points.last).x }
        XCTAssertEqual(Set(ends[0...2]).count, 3)
    }

    /// Also if the app has large heads
    func test_MR25_headsDoNotTouch() throws {
        var style = DiagramStyle.mermaid
        for size in [8.0, 20] {
            style.arrowSize = size
            let drawing = MermaidDrawing("flowchart\nA[A wide enough box] <--> B\nA o--o C\nA x--x D", style: style)
            let distances = drawing.distancesOfArrows(below: "A")
            XCTAssertEqual(distances.count, 2)
            XCTAssertGreaterThan(try XCTUnwrap(distances.min()), size + 1)
        }
    }

    // MARK: - Subgraphs

    func test_MR26_subgraphs() throws {
        let drawing = MermaidDrawing("""
        flowchart TB
        subgraph one [The first]
          A --> B
          subgraph two
            direction LR
            C --> D
          end
        end
        subgraph " "
          E
        end
        B --> F
        """)
        XCTAssertEqual(drawing.tree, "one(A B two(C D))  (E) F")
        XCTAssertEqual(drawing.nodeLabels["one"], "The first")
        XCTAssertEqual(drawing.nodeLabels["two"], "two")
        XCTAssertNil(drawing.nodeLabels[" "])
        XCTAssertLessThan(try drawing.node("C").frame.maxX, try drawing.node("D").frame.minX)
        XCTAssertLessThan(try drawing.node("A").frame.maxY, try drawing.node("B").frame.minY)
    }

    /// A subgraph with an arrow through its border has the direction of the picture, as in Mermaid.
    func test_MR26_directionOfASubgraph() throws {
        let text = "flowchart LR\nsubgraph one\ndirection TB\nA --> B\nend"
        var drawing = MermaidDrawing("\(text)\none --> C")
        XCTAssertLessThan(try drawing.node("A").frame.maxY, try drawing.node("B").frame.minY)
        drawing = MermaidDrawing("\(text)\nB --> C")
        XCTAssertLessThan(try drawing.node("A").frame.maxX, try drawing.node("B").frame.minX)
    }

    func test_MR26_titlesHaveRoom() throws {
        let drawing = MermaidDrawing("flowchart\nsubgraph one [\"A title that is wider than the box<br>in two lines\"]\nA\nend")
        let group = try drawing.node("one"), title = TextSize.of(try XCTUnwrap(drawing.nodeLabels["one"]), fontSize: 14)
        XCTAssertGreaterThan(group.width, title.width + 10)
        XCTAssertGreaterThan(try drawing.node("A").frame.minY, group.y + title.height + 10)
    }

    /// As in Mermaid, the subgraph that ends first keeps a box that several name.
    func test_MR27_boxInSeveralSubgraphs() {
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nA\nend\nsubgraph two\nA --> B\nend").tree, "one(A) two(B)")
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nA\nsubgraph two\nA --> B\nend\nend").tree, "one(two(A B))")
    }

    /// The parts of a subgraph that comes twice are one group.
    func test_MR27_subgraphThatComesTwice() {
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nA\nend\nB\nsubgraph one [Title]\nC\nend\nB --> C").tree, "one(A C) B")
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nA\nend\nB\nsubgraph one [Title]\nC\nend").nodeLabels["one"], "Title")
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nA\nend\nsubgraph one\nB\nend\nsubgraph two\nC\nend").tree, "one(A B) two(C)")
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nA\nsubgraph one\nB\nend\nend").tree, "one(A B)")
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nsubgraph two\nA\nend\nend\nsubgraph two\nsubgraph one\nB\nend\nend").tree, "one(two(A) B)")
    }

    func test_MR28_emptySubgraph() throws {
        let style = DiagramStyle(groupFillColor: .red, groupStrokeColor: .blue, groupStrokeWidth: 3, groupStrokePattern: .dashed())
        let drawing = MermaidDrawing("flowchart\nsubgraph one [Nothing here]\nend\nA --> one", style: style)
        XCTAssertEqual(drawing.tree, "one A")
        XCTAssertEqual(drawing.nodeLabels["one"], "Nothing here")
        XCTAssertGreaterThan(try drawing.node("one").width, TextSize.of("Nothing here", fontSize: 14).width + 10)
        XCTAssertEqual(drawing.style.nodeStyles["one"], NodeStyleOverride(fillColor: .red, strokeColor: .blue, strokeWidth: 3, strokePattern: .dashed()))
        XCTAssertEqual(MermaidDrawing("flowchart\nsubgraph one\nA\nend\nsubgraph two\nA\nend").tree, "one(A) two")
    }

    func test_MR29_arrowsOfSubgraphs() throws {
        let drawing = MermaidDrawing("flowchart\none --> two\nsubgraph one\nA --> B\nend\nsubgraph two\nC\nend\nA --> C\none --> B")
        XCTAssertEqual(drawing.tree, "one(A B) two(C)")
        XCTAssertEqual(drawing.arrows, ["one>two", "A>B", "A>C", "one>B"])
        for edge in drawing.edges {
            XCTAssertGreaterThanOrEqual(edge.points.count, 2, edge.id)
            for (id, point) in [(edge.source, edge.points.first), (edge.target, edge.points.last)] {
                let frame = try drawing.node(id).frame, point = try XCTUnwrap(point)
                XCTAssertTrue(frame.insetBy(dx: -0.01, dy: -0.01).contains(CGPoint(x: point.x, y: point.y)), "\(edge.id) at \(id)")
                XCTAssertFalse(frame.insetBy(dx: 0.01, dy: 0.01).contains(CGPoint(x: point.x, y: point.y)), "\(edge.id) at \(id)")
            }
        }
    }

    // MARK: - The picture

    func test_MR30_direction() throws {
        for (name, isBefore) in [
            ("TB", { $0.maxY < $1.minY }), ("TD", { $0.maxY < $1.minY }), ("BT", { $0.minY > $1.maxY }),
            ("LR", { $0.maxX < $1.minX }), ("RL", { $0.minX > $1.maxX }),
        ] as [(String, (CGRect, CGRect) -> Bool)] {
            let drawing = MermaidDrawing("flowchart \(name)\nA --> B")
            XCTAssertTrue(isBefore(try drawing.node("A").frame, try drawing.node("B").frame), name)
        }
    }

    func test_MR31_titleAboveThePicture() throws {
        let text = "flowchart\nA --> B"
        for title in ["T", "A title that is a lot wider than the picture", "\"In <b>quotes</b>\""] {
            let drawing = MermaidDrawing("---\ntitle: \(title)\n---\n\(text)"), plain = MermaidDrawing(text)
            let box = try XCTUnwrap(drawing.nodes.last), size = try XCTUnwrap(drawing.layout).size
            XCTAssertEqual(drawing.nodeLabels[box.id], LabelText.plain(title))
            XCTAssertEqual(drawing.nodes.count, 3)
            XCTAssertEqual(box.middle.x, size.width / 2, accuracy: 0.01)
            XCTAssertLessThan(box.frame.maxY, try drawing.node("A").frame.minY)
            XCTAssertGreaterThanOrEqual(box.frame.minX, 0)
            // The picture below it is the same, and in the middle.
            let a = try drawing.node("A").frame, b = try drawing.node("B").frame
            XCTAssertEqual(b.minY - a.minY, try plain.node("B").y - plain.node("A").y, accuracy: 0.01)
            XCTAssertEqual(a.midX, size.width / 2, accuracy: 0.01)
            XCTAssertEqual(size.height - b.maxY, try XCTUnwrap(plain.layout).size.height - plain.node("B").frame.maxY, accuracy: 0.01)
        }
        XCTAssertEqual(MermaidDrawing("---\ntitle: \"\"\n---\n\(text)").nodes.count, 2)
    }

    /// A subgraph without an ID has its title as ID. That can be any text.
    func test_MR31_titleDoesNotTakeTheIdOfASubgraph() throws {
        let drawing = MermaidDrawing("---\ntitle: T\n---\nflowchart\nsubgraph \"\ntitle\"\nA\nend\nsubgraph \"\npicture\"\nB\nend")
        XCTAssertEqual(drawing.tree, "\ntitle(A) \npicture(B) \n\ntitle")
        XCTAssertEqual(drawing.nodes.map { drawing.nodeLabels[$0.id] }, ["title", "A", "picture", "B", "T"])
    }

    func test_MR32_marginOfThePicture() throws {
        for title in ["", "---\ntitle: T\n---\n"] {
            let drawing = MermaidDrawing("\(title)flowchart LR\nA --> B"), size = try XCTUnwrap(drawing.layout).size
            let frame = drawing.nodes.map(\.frame).reduce(CGRect.null) { $0.union($1) }
            XCTAssertEqual([frame.minX, frame.minY, size.width - frame.maxX, size.height - frame.maxY], [8, 8, 8, 8], title)
        }
    }

    /// Nothing is drawn beyond the edge of the picture.
    @MainActor
    func test_MR32_nothingIsCut() throws {
        for text in [
            "A(((a))) --> B(((b)))", "A -- a wide text at an arrow --> A", "A o--o B\nB x--x A", "subgraph one\nA\nend", "A --x B\nA -->|text| C\nC --> A",
        ] {
            let drawing = MermaidDrawing("---\ntitle: T\n---\nflowchart LR\n\(text)", style: DiagramStyle(edgeLabelBackground: .gray))
            let size = try XCTUnwrap(drawing.layout).size
            let margin = 10.0, width = Int(size.width + 2 * margin), height = Int(size.height + 2 * margin)
            let layout = try XCTUnwrap(drawing.layout)
            let picture = Canvas { context, _ in
                context.translateBy(x: margin, y: margin)
                DiagramRenderer.draw(layout, in: &context, style: drawing.style, nodeLabels: drawing.nodeLabels, edgeLabels: drawing.edgeLabels)
            }
            let points = try Pixels(picture, width: width, height: height).drawn()
            XCTAssertFalse(points.isEmpty, text)
            let edge = CGRect(x: margin, y: margin, width: size.width, height: size.height).insetBy(dx: 1, dy: 1)
            XCTAssertEqual(points.filter { !edge.contains($0) }, [], text)
        }
    }

    /// What the app says about a box or an arrow counts more than the text.
    func test_MR33_stylesOfTheApp() {
        var style = DiagramStyle.mermaid
        style.nodeStyles = ["A": NodeStyleOverride(fillColor: .red), "one": NodeStyleOverride(strokePattern: .dashed()), "X": NodeStyleOverride(fillColor: .blue)]
        style.edgeStyles = ["0": EdgeStyleOverride(strokeColor: .red, arrowStyle: .diamond)]
        let drawing = MermaidDrawing("flowchart\nA ==o B\nsubgraph one\nend\nB -.-> A", style: style)
        XCTAssertEqual(drawing.style.nodeStyles["A"], NodeStyleOverride(fillColor: .red))
        XCTAssertEqual(drawing.style.nodeStyles["X"], NodeStyleOverride(fillColor: .blue))
        XCTAssertEqual(drawing.style.nodeStyles["one"]?.strokePattern, .dashed())
        XCTAssertEqual(drawing.style.nodeStyles["one"]?.fillColor, style.groupFillColor)
        XCTAssertEqual(drawing.style.edgeStyles["0"], EdgeStyleOverride(strokeColor: .red, strokeWidth: 3.5, arrowStyle: .diamond))
        XCTAssertEqual(drawing.style.resolvedTargetArrow(for: "1"), .arrow)
    }

    func test_MR04_sameTextSameDrawing() {
        let text = "flowchart\nA --> B & C & D --> E\nsubgraph one\nB --> F\nend\nsubgraph two\nC\nD\nend\none --> two"
        XCTAssertEqual(MermaidDrawing(text), MermaidDrawing(text))
    }
}
