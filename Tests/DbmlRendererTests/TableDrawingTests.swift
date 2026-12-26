import DiagramRenderer
import LayoutEngine
import ParserCore
import XCTest
@testable import DbmlRenderer

/// Tables: what the text says must be in the boxes.
final class TableDrawingTests: XCTestCase {

    // MARK: - Names

    func test_DB10_nameOfATable() throws {
        let drawing = draw(
            "Table users {", "id int", "}", "Table core.users {", "id int", "}", "Table public.posts {", "id int", "}", "Table empty {", "}",
            "Table \"order items\" {", "id int", "}", "Table \"größe\" {", "id int", "}"
        )
        XCTAssertEqual(drawing.tree, "users core.users posts empty \"order items\" größe")
        XCTAssertEqual(drawing.nodeTables, [
            "users": table("users", ["id", "int"]), "core.users": table("core.users", ["id", "int"]), "posts": table("public.posts", ["id", "int"]),
            "empty": table("empty"), "\"order items\"": table("order items", ["id", "int"]), "größe": table("größe", ["id", "int"]),
        ])
        for node in drawing.nodes {
            let size = try XCTUnwrap(drawing.nodeTables[node.id]).size(fontSize: drawing.style.nodeFontSize)
            XCTAssertEqual(node.shape, .rectangle)
            XCTAssertGreaterThanOrEqual(node.width, size.width, node.id)
            XCTAssertGreaterThanOrEqual(node.height, size.height, node.id)
        }
    }

    /// A dot in a name does not look like the dot behind a schema.
    func test_DB10_dotsInNames() {
        let drawing = DbmlRenderer().render("Table \"a.b\" {\n x int\n}\nTable a.b {\n y int\n}\nTable \"a.b\".\"c.d\" {\n z int\n}")
        XCTAssertEqual(drawing.tree, "\"a.b\" a.b \"a.b\".\"c.d\"")
        XCTAssertEqual(drawing.nodeTables, [
            "\"a.b\"": table("\"a.b\"", ["x", "int"]), "a.b": table("a.b", ["y", "int"]), "\"a.b\".\"c.d\"": table("\"a.b\".\"c.d\"", ["z", "int"]),
        ])
    }

    /// What is code in a Mermaid label is a part of the name here.
    func test_DB10_namesWithAnyCharacters() {
        let names = ["a<br>b", "#lt;", "<b>x</b>", "`**y**`", "a\\nb", "  z  ", "表", "🙂", "Enum e", "&amp;", "a, b"]
        let texts = names.map { $0.replacing("\\", with: "\\\\") } // DBML writes a backslash twice
        let drawing = draw(texts.map { "Table \"\($0)\" {\n \"\($0)\" int [note: '\($0)']\n}" }.joined(separator: "\n"))
        XCTAssertEqual(drawing.nodeTables.count, names.count)
        for name in names {
            XCTAssertEqual(drawing.nodeTables[name == "表" ? name : "\"\(name)\""], table(name, [name, "int", name]), name)
        }
    }

    // MARK: - Columns

    /// Name, type, marks and note. A table has only the columns that it needs.
    func test_DB11_columns() {
        let drawing = draw(
            "Table all {", "id integer [pk, increment]", "name varchar(100) [not null, note: 'Full name']", "price decimal(10,2)", "}",
            "Table marks {", "id integer [primary key]", "email \"character varying\" [unique]", "}",
            "Table notes {", "\"first name\" text [note: 'as in the passport']", "age int [null, default: 1]", "}",
            "Table plain {", "a int", "}"
        )
        XCTAssertEqual(drawing.nodeTables, [
            "all": table("all", ["id", "integer", "pk, increment", ""], ["name", "varchar(100)", "not null", "Full name"], ["price", "decimal(10, 2)", "", ""]),
            "marks": table("marks", ["id", "integer", "pk"], ["email", "character varying", "unique"]),
            "notes": table("notes", ["first name", "text", "as in the passport"], ["age", "int", ""]),
            "plain": table("plain", ["a", "int"]),
        ])
        let types = draw("Table t {", "a v2.job_status [not null]", "b text[]", "c \"v.2\".x", "}")
        XCTAssertEqual(types.nodeTables["t"], table("t", ["a", "v2.job_status", "not null"], ["b", "text[]", ""], ["c", "\"v.2\".x", ""]))
    }

    /// The marks stand in the same order, whatever the order in the text is.
    func test_DB12_marks() {
        let drawing = draw("Table t {", "a int [increment, not null, unique, pk]", "b int [not null, unique]", "c int [unique, unique]", "}")
        XCTAssertEqual(drawing.nodeTables["t"], table("t", ["a", "int", "pk, unique, not null, increment"], ["b", "int", "unique, not null"], ["c", "int", "unique"]))
    }

    /// A primary key of several columns stands in `indexes`. A unique pair does not make its columns unique.
    func test_DB12_marksFromIndexes() {
        let drawing = draw(
            "Table t {", "a int", "b int [not null]", "c int [unique]", "d int", "e int", "indexes {",
            "(a, b) [pk]", "c [unique]", "d [unique, name: 'one']", "(d, e) [unique]", "`e * 2` [unique]", "e", "}", "}"
        )
        XCTAssertEqual(drawing.nodeTables["t"], table(
            "t", ["a", "int", "pk"], ["b", "int", "pk, not null"], ["c", "int", "unique"], ["d", "int", "unique"], ["e", "int", ""]
        ))
    }

    // MARK: - Partials

    /// The example of the DBML documentation.
    func test_DB13_columnsOfPartials() {
        let drawing = draw(
            "TablePartial base_template {", "id int [pk, not null]", "created_at timestamp [default: `now()`]", "updated_at timestamp", "}",
            "TablePartial soft_delete_template {", "delete_status boolean [not null]", "deleted_at timestamp", "}",
            "TablePartial email_index {", "email varchar [unique]", "indexes {", "email [unique]", "}", "}",
            "Table users {", "~base_template", "~email_index", "name varchar", "~soft_delete_template", "}"
        )
        XCTAssertEqual(drawing.tree, "users")
        XCTAssertEqual(drawing.nodeTables["users"], table(
            "users", ["id", "int", "pk, not null"], ["created_at", "timestamp", ""], ["updated_at", "timestamp", ""], ["email", "varchar", "unique"],
            ["name", "varchar", ""], ["delete_status", "boolean", "not null"], ["deleted_at", "timestamp", ""]
        ))
    }

    /// A column of the table itself counts more than one of a partial, and a later partial more than an earlier one.
    func test_DB13_columnsWithTheSameName() {
        let drawing = draw(
            "Table t {", "~first", "x own", "~last", "}",
            "TablePartial first {", "x one [pk]", "y one", "z one", "}", "TablePartial last {", "w two", "x two", "y two", "}"
        )
        XCTAssertEqual(drawing.nodeTables["t"], table("t", ["z", "one"], ["x", "own"], ["w", "two"], ["y", "two"]))
    }

    /// The indexes of a partial belong to the table too.
    func test_DB13_keysOfPartials() {
        let drawing = draw("TablePartial p {", "a int", "indexes {", "(a, b) [pk]", "}", "}", "Table t {", "~p", "b int", "}")
        XCTAssertEqual(drawing.nodeTables["t"], table("t", ["a", "int", "pk"], ["b", "int", "pk"]))
    }

    /// The columns are missing in the picture then, and a message says so.
    func test_DB13_partialThatDoesNotExist() {
        let drawing = DbmlRenderer().render("Table t {\n id int\n ~nothing\n}")
        XCTAssertEqual(drawing.nodeTables["t"], table("t", ["id", "int"]))
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["undefinedPartial"])
    }

    // MARK: - Two tables with one name

    /// Only the first one counts, with its columns and their relationships.
    func test_DB14_sameNameTwice() {
        let drawing = DbmlRenderer().render("""
        Table other { id int }
        Table users {
          id int
        }
        Table users {
          key int [ref: > other.id]
        }
        """)
        XCTAssertEqual(drawing.tree, "other users")
        XCTAssertEqual(drawing.nodeTables["users"], table("users", ["id", "int"]))
        XCTAssertEqual(drawing.lines, [])
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["duplicateDefinition"])
    }

    /// `public` is the schema of a name without one.
    func test_DB14_samePublicNameTwice() {
        let drawing = DbmlRenderer().render("Table users {\n id int\n}\nTable public.users {\n key int\n}")
        XCTAssertEqual(drawing.tree, "users")
        XCTAssertEqual(drawing.nodeTables, ["users": table("users", ["id", "int"])])
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["duplicateDefinition"])
    }

    func test_DB14_samePartialTwice() {
        let drawing = DbmlRenderer().render("TablePartial p {\n a int\n}\nTablePartial p {\n b int\n}\nTable t {\n ~p\n}")
        XCTAssertEqual(drawing.nodeTables["t"], table("t", ["a", "int"]))
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["duplicateDefinition"])
    }
}
