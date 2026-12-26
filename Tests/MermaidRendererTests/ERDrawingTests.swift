import DiagramRenderer
import LayoutEngine
import ParserCore
import SwiftUI
import XCTest
@testable import MermaidRenderer

/// ER diagrams: what the text says must be in the drawing.
final class ERDrawingTests: XCTestCase {

    private func draw(_ lines: String..., file: StaticString = #filePath, line: UInt = #line) -> MermaidDrawing {
        let drawing = MermaidDrawing((["erDiagram"] + lines).joined(separator: "\n"))
        XCTAssertEqual(drawing.diagnostics.map(\.message), [], file: file, line: line)
        return drawing
    }

    private func table(_ name: String, _ rows: [[String]]? = nil) -> NodeTable {
        NodeTable(title: [.init(name, isBold: true)], blocks: rows.map { [$0.map { $0.map { .init($0) } }] } ?? [])
    }

    // MARK: - Entities

    func test_MR60_nameOfAnEntity() throws {
        let drawing = draw("A", "B[\"A label #lt;3\"]", "\"Order line\" ||--|| D : x", "E {", "}")
        XCTAssertEqual(drawing.tree, "A B Order line D E")
        XCTAssertEqual(drawing.nodeTables, ["A": table("A"), "B": table("A label <3"), "Order line": table("Order line"), "D": table("D"), "E": table("E")])
        XCTAssertEqual(drawing.nodeLabels, [:])
        for node in drawing.nodes {
            let size = try XCTUnwrap(drawing.nodeTables[node.id]).size(fontSize: drawing.style.nodeFontSize)
            XCTAssertEqual(node.shape, .rectangle)
            XCTAssertEqual(Size(width: node.width, height: node.height), size, node.id)
        }
    }

    /// Type, name, keys and comment. An entity has only the columns that it needs.
    func test_MR61_attributes() {
        let drawing = draw(
            "ALL {", "uuid id PK, FK \"The #quot;number#quot;\"", "string name", "date day UK", "decimal(10, 2) price \"in euros\"", "}",
            "KEYS {", "int id PK", "string name", "}", "COMMENTS {", "int id", "string name \"first and last\"", "}", "PLAIN {", "List~int~ ids", "int[] more \"\"", "int last \" \"", "}"
        )
        XCTAssertEqual(drawing.nodeTables, [
            "ALL": table("ALL", [
                ["uuid", "id", "PK, FK", "The \"number\""], ["string", "name", "", ""], ["date", "day", "UK", ""], ["decimal(10, 2)", "price", "", "in euros"],
            ]),
            "KEYS": table("KEYS", [["int", "id", "PK"], ["string", "name", ""]]),
            "COMMENTS": table("COMMENTS", [["int", "id", ""], ["string", "name", "first and last"]]),
            "PLAIN": table("PLAIN", [["List<int>", "ids"], ["int[]", "more"], ["int", "last"]]),
        ])
    }

    // MARK: - Relations

    /// Each end says how many there are of the entity that it is at.
    func test_MR62_linesAndEnds() {
        let ends: [(left: String, right: String, ArrowStyle)] = [("|o", "o|", .zeroOrOne), ("||", "||", .one), ("}o", "o{", .zeroOrMore), ("}|", "|{", .oneOrMore)]
        for (left, _, source) in ends {
            for (_, right, target) in ends {
                for line in ["--", ".."] {
                    let relation = left + line + right, drawing = draw("A \(relation) B : \"\"")
                    XCTAssertEqual(drawing.arrows, ["A>B"], relation)
                    XCTAssertEqual(drawing.style.edgeStyles["0"], .init(
                        arrowStyle: target, sourceArrowStyle: source, strokePattern: line == ".." ? .dashed(lengths: [3, 3]) : nil
                    ), relation)
                }
            }
        }
    }

    func test_MR62_placesAndTexts() throws {
        let drawing = draw("ORDER }o--|| CUSTOMER : \"belongs<br>to\"", "CUSTOMER ||--o{ ORDER : places", "ORDER ||--o{ ORDER : follows", "A ||--|| B : \"\"")
        XCTAssertLessThan(try drawing.node("ORDER").frame.maxY, try drawing.node("CUSTOMER").frame.minY)
        XCTAssertEqual(drawing.arrows, ["ORDER>CUSTOMER", "CUSTOMER>ORDER", "ORDER>ORDER", "A>B"])
        XCTAssertEqual(drawing.edgeLabels, ["0": "belongs\nto", "1": "places", "2": "follows"])
        XCTAssertNil(try drawing.edge("3").label)
    }

    /// Lines that look different at an entity do not meet it at the same place.
    func test_MR62_linesWithDifferentEndsDoNotMeet() throws {
        let drawing = draw("Animal }o--o{ B : \"\"", "Animal }o--|| C : \"\"", "Animal }|--|| D : \"\"", "Animal }o..|| E : \"\"")
        XCTAssertEqual(try drawing.edge("0").points.first?.x, try drawing.edge("1").points.first?.x)
        let distances = drawing.distancesOfArrows(below: "Animal")
        XCTAssertEqual(distances.count, 2)
        // The foot of a crow is 11 points wide.
        XCTAssertGreaterThan(try XCTUnwrap(distances.min()), 12)
    }

    // MARK: - The whole diagram

    func test_MR63_directionAndTitle() throws {
        for (direction, isLevel, isForward) in [("TB", false, true), ("BT", false, false), ("LR", true, true), ("RL", true, false)] {
            let drawing = draw("direction \(direction)", "A ||--|| B : x"), a = try drawing.node("A").middle, b = try drawing.node("B").middle
            XCTAssertEqual(isLevel ? a.y : a.x, isLevel ? b.y : b.x, accuracy: 1e-6, direction)
            XCTAssertEqual(isLevel ? a.x < b.x : a.y < b.y, isForward, direction)
        }
        let titled = MermaidDrawing("---\ntitle: Shop\n---\nerDiagram\nA ||--|| B : x")
        XCTAssertEqual(titled.nodes.compactMap { titled.nodeLabels[$0.id] }, ["Shop"])
        XCTAssertLessThan(try titled.node("A").frame.maxY, try titled.node("B").frame.minY)
    }
}
