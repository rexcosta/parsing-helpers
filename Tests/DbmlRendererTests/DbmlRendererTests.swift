import DbmlParser
import DiagramRenderer
import LayoutEngine
import ParserCore
import SwiftUI
import XCTest
@testable import DbmlRenderer

/// What comes back for any text: a drawing, or none and the reason.
final class DbmlRendererTests: XCTestCase {

    func test_DB01_nothingToDraw() {
        for text in ["", " \n// only a comment", "Project shop {\n}", "TablePartial p {\n id int\n}", "hello world", "Ref: a.id > b.id"] {
            let drawing = DbmlRenderer().render(text)
            XCTAssertNil(drawing.layout, text)
            XCTAssertEqual(drawing.nodeLabels, [:], text)
            XCTAssertEqual(drawing.nodeTables, [:], text)
            XCTAssertEqual(drawing.edgeLabels, [:], text)
            let messages = DbmlParser().parse(text).diagnostics.map(\.message)
            XCTAssertEqual(Array(drawing.diagnostics.map(\.message).prefix(messages.count)), messages, text)
        }
    }

    /// The sample files of the parser tests: none stops the process, and every line has its points.
    func test_DB01_sampleFiles() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: tests.appendingPathComponent("DbmlParserTests/Fixtures"), includingPropertiesForKeys: nil)
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8), name = file.lastPathComponent
            let drawing = DbmlRenderer().render(text), schema = try XCTUnwrap(DbmlParser().parse(text).schema)
            XCTAssertEqual(drawing.nodeTables.count, schema.tables.count + schema.enums.count, name)
            XCTAssertEqual(drawing.lines.count, 1, name)
            for edge in drawing.edges { XCTAssertGreaterThanOrEqual(edge.points.count, 2, name) }
            XCTAssertEqual(drawing.diagnostics, DbmlParser().parse(text).diagnostics, name)
        }
    }

    /// The messages of the renderer come behind those of the parser.
    func test_DB02_messages() {
        let text = "Table a {\n id int [ref: > b.id]\n}\n???"
        let expected = DbmlParser().parse(text).diagnostics.map(\.message)
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(DbmlRenderer().render(text).diagnostics.map(\.message), expected + ["Table 'b' does not exist, so this relationship is not drawn"])
    }

    /// Each mistake has one message: the first four from the parser, the others from the renderer.
    func test_DB02_oneMessageForEachMistake() {
        let text = """
        TablePartial p { a int }
        TablePartial p { b int }
        Table t {
          ~q
          id int [ref: > u.id]
        }
        Table public.t { id int }
        Enum e { x }
        Enum e { y }
        TableGroup g { core.t }
        """
        let messages = DbmlRenderer().render(text).diagnostics
        XCTAssertEqual(messages.map { "\($0.message): \($0.range.substring(from: text))" }, [
            "Duplicate partial definition 'p': TablePartial p { b int }", "Undefined TablePartial 'q': ~q",
            "Duplicate table definition 'public.t': Table public.t { id int }", "Duplicate enum definition 'e': Enum e { y }",
            "Table 'u' does not exist, so this relationship is not drawn: u.id", "Table 'core.t' does not exist: core.t",
        ])
        XCTAssertTrue(messages.allSatisfy { $0.severity == .warning })
    }

    @MainActor
    func test_DB03_viewHasItsNaturalSize() throws {
        let text = "Table users {\n id int\n}\nTable posts {\n user_id int [ref: > users.id]\n}", drawing = DbmlRenderer().render(text)
        let size = try XCTUnwrap(drawing.layout).size
        for view in [DbmlView(text), DbmlView(drawing)] {
            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
            XCTAssertEqual(Double(image.width), size.width, accuracy: 1)
            XCTAssertEqual(Double(image.height), size.height, accuracy: 1)
        }
    }

    @MainActor
    func test_DB03_viewOfNothingHasNoSize() {
        XCTAssertNil(ImageRenderer(content: DbmlView("")).cgImage)
        XCTAssertNil(ImageRenderer(content: DbmlView(DbmlRenderer().render("Project p {\n}"))).cgImage)
    }

    func test_DB04_margin() throws {
        let drawing = draw("Table a {", "id int", "}"), size = try XCTUnwrap(drawing.layout).size
        XCTAssertEqual(try drawing.node("a").frame, CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 16))
    }

    /// A text with mistakes gives a drawing of what could be read.
    func test_DB05_mistakes() {
        let drawing = DbmlRenderer().render("Table users {\n id int [pk]\n name text\n%%%\n}\nTable posts {\n user_id int [ref: > users.id]\n}\nEnum e {\n a")
        XCTAssertTrue(drawing.diagnostics.hasErrors)
        XCTAssertEqual(drawing.tree, "users posts Enum e")
        XCTAssertEqual(drawing.lines, ["users.id 1 -- 1+ posts.user_id"])
    }
}
