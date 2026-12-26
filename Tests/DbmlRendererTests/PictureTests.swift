import DiagramRenderer
import LayoutEngine
import ParserCore
import SwiftUI
import XCTest
@testable import DbmlRenderer

/// What stands in a picture besides tables and lines: enums, groups, notes and the title.
final class PictureTests: XCTestCase {

    // MARK: - Enums

    /// A word above the name says that it is no table.
    func test_DB30_enums() {
        let drawing = draw(
            "Enum job_status {", "created [note: 'Waiting to be processed']", "running", "\"in review\"", "}", "Enum core.kind {", "a", "}", "Table kind {", "id int", "}"
        )
        func box(_ name: String, _ rows: [[String]]) -> NodeTable {
            NodeTable(title: [.init("enum", isItalic: true), .init(name, isBold: true)], blocks: [rows.map { $0.map { .init($0) } }])
        }
        XCTAssertEqual(drawing.tree, "kind Enum job_status Enum core.kind")
        XCTAssertEqual(drawing.nodeTables, [
            "Enum job_status": box("job_status", [["created", "Waiting to be processed"], ["running", ""], ["in review", ""]]),
            "Enum core.kind": box("core.kind", [["a"]]), "kind": table("kind", ["id", "int"]),
        ])
    }

    /// Of two enums with one name, the first one counts, as with tables.
    func test_DB30_sameNameTwice() {
        let drawing = DbmlRenderer().render("Enum a {\n x\n}\nEnum public.a {\n y\n}\nEnum a {\n z\n}")
        XCTAssertEqual(drawing.tree, "Enum a")
        XCTAssertEqual(drawing.nodeTables["Enum a"]?.blocks, [[[.init("x")]]])
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["duplicateDefinition", "duplicateDefinition"])
    }

    // MARK: - Groups

    func test_DB31_groupsAreFrames() throws {
        let drawing = draw(
            "Table users {", "id int", "}", "Table logs {", "id int", "}", "Table core.posts as P {", "id int", "}", "Table tags {", "id int", "}",
            "TableGroup \"What users write\" [color: #345] {", "P", "public.tags", "}", "TableGroup empty {", "}", "Ref: core.posts.id > users.id"
        )
        XCTAssertEqual(drawing.tree, "users TableGroup \"What users write\"(core.posts tags) TableGroup empty logs")
        XCTAssertEqual(drawing.nodeLabels, ["TableGroup \"What users write\"": "What users write", "TableGroup empty": "empty"])
        let frame = try drawing.node("TableGroup \"What users write\"").frame
        for id in ["core.posts", "tags"] { XCTAssertTrue(frame.contains(try drawing.node(id).frame), id) }
        XCTAssertFalse(frame.intersects(try drawing.node("users").frame))
        XCTAssertNil(drawing.style.nodeStyles["TableGroup \"What users write\""])
        XCTAssertEqual(drawing.style.nodeStyles["TableGroup empty"]?.fillColor, drawing.style.groupFillColor)
        XCTAssertEqual(drawing.lines, ["users.id 1 -- 1+ core.posts.id"])
    }

    /// A table has one place, so the first group has it. Groups with one name are one frame.
    func test_DB31_tableInSeveralGroups() {
        let drawing = draw(
            "Table a {", "id int", "}", "Table b {", "id int", "}", "Table c {", "id int", "}",
            "TableGroup one {", "b", "a", "a", "}", "TableGroup two {", "a", "c", "}", "TableGroup one {", "c", "}"
        )
        XCTAssertEqual(drawing.tree, "TableGroup one(b a) TableGroup two(c)")
        let same = draw(
            "Table a {", "id int", "}", "Table b {", "id int", "}", "Table c {", "id int", "}",
            "TableGroup one {", "a", "}", "TableGroup two {", "b", "}", "TableGroup one {", "c", "}"
        )
        XCTAssertEqual(same.tree, "TableGroup one(a c) TableGroup two(b)")
    }

    func test_DB31_tableThatDoesNotExist() {
        let text = "Table a {\n id int\n}\nTableGroup one {\n a\n core.a\n}"
        let drawing = DbmlRenderer().render(text)
        XCTAssertEqual(drawing.tree, "TableGroup one(a)")
        XCTAssertEqual(drawing.diagnostics.map(\.message), ["Table 'core.a' does not exist"])
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["undefinedTable"])
        XCTAssertEqual(drawing.diagnostics.map { $0.range.substring(from: text) }, ["core.a"])
    }

    // MARK: - Notes and the title

    func test_DB32_notes() throws {
        let drawing = draw("Note: 'Only a draft'", "Table a {", "id int", "Note: 'a note of the table'", "}", "Note {", "'''", "Two", "lines", "'''", "}")
        XCTAssertEqual(drawing.nodeLabels, ["\nnote 0": "Only a draft", "\nnote 1": "Two\nlines"])
        XCTAssertEqual(drawing.tree, "a \nnote 0 \nnote 1")
        let look = try XCTUnwrap(drawing.style.nodeStyles["\nnote 0"])
        XCTAssertEqual(look.fillColor, drawing.style.groupFillColor)
        XCTAssertEqual(look.strokeColor, drawing.style.groupStrokeColor)
        XCTAssertEqual(draw("Note: '\\n\\n x\\n\\ny\\n \\n'").nodeLabels, ["\nnote 0": " x\n\ny"], "no empty lines at the ends")
    }

    func test_DB33_title() throws {
        let drawing = draw("Project \"My shop\" {", "database_type: 'PostgreSQL'", "}", "Table a {", "id int", "}")
        XCTAssertEqual(drawing.nodeLabels, ["\ntitle": "My shop"])
        XCTAssertLessThan(try drawing.node("\ntitle").frame.maxY, try drawing.node("a").frame.minY)
        XCTAssertEqual(draw("Project {", "database_type: 'PostgreSQL'", "}", "Table a {", "id int", "}").nodeLabels, [:])
    }

    // MARK: - Places

    /// Side by side they would make the picture very wide. So what has no line to something else stands below all that has one.
    func test_DB35_boxesWithoutLinesStandInRows() {
        let boxes = (1...7).map { "Table t\($0) {\n id int\n}" } + (1...8).map { "Enum e\($0) {\n a\n}" }
        let drawing = draw(boxes.joined(separator: "\n"), "Note: 'n'", "TableGroup g {", "t6", "t7", "}", "Ref: t3.id > t5.id", "Ref: t6.id > t7.id")
        XCTAssertEqual(rows(drawing.layout?.nodes ?? []), [
            "t5", "t3", "TableGroup g", "t1 t2", "t4", "Enum e1 Enum e2 Enum e3", "Enum e4 Enum e5 Enum e6", "Enum e7 Enum e8 \nnote 0",
        ])
        XCTAssertEqual(drawing.lines, ["t5.id 1 -- 1+ t3.id", "t7.id 1 -- 1+ t6.id"])
    }

    /// A line from a table to itself is none to something else. One of a table in a group is one of the group too.
    func test_DB35_linesToSomethingElse() {
        let drawing = draw(
            "Table a {", "id int", "up int [ref: > a.id]", "}", "Table b {", "id int", "}", "Table c {", "id int [ref: > b.id]", "}",
            "TableGroup empty {", "}", "TableGroup g {", "c", "}"
        )
        XCTAssertEqual(rows(drawing.layout?.nodes ?? []), ["b", "TableGroup g", "TableGroup empty", "a"])
    }

    func test_DB35_tablesWithoutLinesInAGroup() throws {
        let tables = (1...6).map { "Table t\($0) {\n id int\n}" }
        let drawing = draw(tables.joined(separator: "\n"), "TableGroup g {", "t1", "t2", "t3", "t4", "t5", "t6", "}", "Ref: t1.id > t2.id")
        XCTAssertEqual(rows(try drawing.node("TableGroup g").children), ["t2 t3 t4", "t1 t5 t6"])
        XCTAssertEqual(drawing.lines, ["t2.id 1 -- 1+ t1.id"])
    }

    /// The boxes of each row from left to right.
    private func rows(_ nodes: [PositionedNode]) -> [String] {
        Dictionary(grouping: nodes, by: \.y).sorted { $0.key < $1.key }.map { row in row.value.sorted { $0.x < $1.x }.map(\.id).joined(separator: " ") }
    }

    /// A note can be a whole paragraph. In one line it would make its box as wide as the rest of the picture.
    func test_DB36_linesOfNotesAreBroken() throws {
        let text = "The day on which the customer has paid the whole bill, in the time zone of the shop. Empty as long as something is open."
        let drawing = draw("Table a {", "paid_at date [note: '\(text)']", "}", "Enum e {", "x [note: '\(text)']", "}", "Note: '\(text)'")
        for note in [drawing.nodeTables["a"]?.blocks[0][0].last?.text, drawing.nodeTables["Enum e"]?.blocks[0][0].last?.text, drawing.nodeLabels["\nnote 0"]] {
            let lines = try XCTUnwrap(note).split(separator: "\n")
            XCTAssertEqual(lines.joined(separator: " "), text)
            XCTAssertGreaterThan(lines.count, 1)
            for line in lines { XCTAssertLessThanOrEqual(TextSize.of(String(line), fontSize: 14).width, 20 * 14) }
        }
    }

    // MARK: - Looks

    func test_DB34_stylesOfTheAppStay() {
        var style = DiagramStyle.dbml
        style.nodeStyles = ["users": .init(fillColor: .yellow), "\nnote 0": .init(fillColor: .red)]
        style.edgeStyles = ["0": .init(strokeColor: .red)]
        let drawing = DbmlRenderer(style: style).render("Table users {\n id int [ref: > users.id]\n}\nNote: 'n'")
        XCTAssertEqual(drawing.style.nodeStyles["users"], .init(fillColor: .yellow))
        XCTAssertEqual(drawing.style.nodeStyles["\nnote 0"], .init(fillColor: .red, strokeColor: style.groupStrokeColor))
        XCTAssertEqual(drawing.style.edgeStyles["0"], .init(strokeColor: .red, arrowStyle: .oneOrMore, sourceArrowStyle: .one))
    }
}
