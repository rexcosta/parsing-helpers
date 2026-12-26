import DiagramRenderer
import LayoutEngine
import ParserCore
import XCTest
@testable import DbmlRenderer

/// Relationships: the lines between the tables, their ends and their texts.
final class RelationshipDrawingTests: XCTestCase {

    private let tables = "Table users {\n id int [pk]\n name text\n}\nTable posts {\n id int [pk]\n user_id int\n}\n"

    // MARK: - Lines and ends

    /// In a column, in one line and as a block.
    func test_DB20_threeForms() {
        for text in [
            "Table users {\n id int [pk]\n name text\n}\nTable posts {\n id int [pk]\n user_id int [ref: > users.id]\n}",
            tables + "Ref: posts.user_id > users.id",
            tables + "Ref {\n posts.user_id > users.id\n}",
        ] {
            let drawing = draw(text)
            XCTAssertEqual(drawing.tree, "users posts", text)
            XCTAssertEqual(drawing.lines, ["users.id 1 -- 1+ posts.user_id"], text)
        }
    }

    /// Each end says how many rows there are of the table that it is at.
    func test_DB20_ends() {
        for (sign, line) in [
            ("<", "users.id 1 -- 1+ posts.user_id"), (">", "posts.user_id 1 -- 1+ users.id"), ("-", "users.id 1 -- 1 posts.user_id"),
            ("<>", "users.id 1+ -- 1+ posts.user_id"),
        ] {
            XCTAssertEqual(draw(tables + "Ref: users.id \(sign) posts.user_id").lines, [line], sign)
        }
    }

    /// A `?` stands at the side that can be without a row.
    func test_DB20_optionalEnds() {
        for (sign, line) in [
            ("?<", "users.id 0-1 -- 1+ posts.user_id"), ("<?", "users.id 1 -- 0+ posts.user_id"), ("?<?", "users.id 0-1 -- 0+ posts.user_id"),
            (">?", "posts.user_id 0-1 -- 1+ users.id"), ("?-", "users.id 0-1 -- 1 posts.user_id"), ("-?", "users.id 1 -- 0-1 posts.user_id"),
            ("?<>?", "users.id 0+ -- 0+ posts.user_id"),
        ] {
            XCTAssertEqual(draw(tables + "Ref: users.id \(sign) posts.user_id").lines, [line], sign)
        }
        // In a table and in a partial, the left side is the column itself.
        for (sign, line) in [(">?", "users.id 0-1 -- 1+ posts.user_id"), ("?>", "users.id 1 -- 0+ posts.user_id"), ("?<", "posts.user_id 0-1 -- 1+ users.id")] {
            for posts in ["Table posts {\n user_id int [ref: \(sign) users.id]\n}", "TablePartial p {\n user_id int [ref: \(sign) users.id]\n}\nTable posts {\n ~p\n}"] {
                XCTAssertEqual(draw("Table users {", "id int", "}", posts).lines, [line], posts)
            }
        }
        XCTAssertEqual(draw("TablePartial p {", "id int", "parent int [ref: ?>? p.id]", "}", "Table a {", "~p", "}").lines, ["a.id 0-1 -- 0+ a.parent"])
    }

    /// The table that others point to stands above them, however the text says it.
    func test_DB21_tableWithTheKeyIsAbove() throws {
        for text in ["Ref: posts.user_id > users.id", "Ref: users.id < posts.user_id", "Ref: users.id - posts.user_id"] {
            let drawing = draw(tables + text)
            XCTAssertLessThan(try drawing.node("users").frame.maxY, try drawing.node("posts").frame.minY, text)
        }
        // At a column, the foreign key is the column itself. In the other forms it is the one behind the sign.
        XCTAssertEqual(draw("Table a {", "id int [ref: - b.id]", "}", "Table b {", "id int", "}").lines, ["b.id 1 -- 1 a.id"])
        XCTAssertEqual(draw("Table a {", "id int [ref: < b.a_id]", "}", "Table b {", "a_id int", "}").lines, ["a.id 1 -- 1+ b.a_id"])
    }

    // MARK: - Texts

    func test_DB22_nameInTheMiddle() {
        XCTAssertEqual(draw(tables + "Ref author: posts.user_id > users.id").lines, ["users.id 1 -- 1+ posts.user_id: author"])
        XCTAssertEqual(draw(tables + "Ref \"written by\" {\n posts.user_id > users.id [delete: cascade]\n}").lines, ["users.id 1 -- 1+ posts.user_id: written by"])
    }

    func test_DB22_keysOfSeveralColumns() {
        let drawing = draw(
            "Table merchants {", "id int", "country char(2)", "}", "Table periods {", "merchant_id int", "country char(2)", "\"start, end\" text", "}",
            "Ref: periods.(merchant_id, country) > merchants.(id, country)", "Ref: merchants.country < periods.\"start, end\""
        )
        XCTAssertEqual(drawing.lines, ["merchants.(id, country) 1 -- 1+ periods.(merchant_id, country)", "merchants.country 1 -- 1+ periods.start, end"])
        // Without the quotes, this would look like three columns.
        let names = draw("Table a {", "\"x, y\" int", "z int", "}", "Ref: a.(\"x, y\", z) - a.(z, \"x, y\")")
        XCTAssertEqual(names.lines, ["a.(\"x, y\", z) 1 -- 1 a.(z, \"x, y\")"])
    }

    /// The text has to say which columns it means, but the line is there without them too.
    func test_DB22_tablesWithoutColumns() {
        let drawing = DbmlRenderer().render(tables + "Ref: posts > users")
        XCTAssertEqual(drawing.lines, ["users. 1 -- 1+ posts."])
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["malformedRelationship", "malformedRelationship"])
    }

    /// Each text at an end stands beside the line, nearer to its own table.
    func test_DB22_placesOfTheTexts() throws {
        let drawing = draw(tables + "Ref author: posts.user_id > users.id"), edge = try drawing.edge("0")
        let start = try XCTUnwrap(edge.sourceLabel).frame, middle = try XCTUnwrap(edge.label).frame, end = try XCTUnwrap(edge.targetLabel).frame
        XCTAssertLessThan(try drawing.node("users").frame.maxY, start.minY)
        XCTAssertLessThan(start.maxY, middle.minY)
        XCTAssertLessThan(middle.maxY, end.minY)
        XCTAssertLessThan(end.maxY, try drawing.node("posts").frame.minY)
    }

    // MARK: - Names of the tables

    func test_DB23_schemasAliasesAndQuotes() {
        let drawing = draw(
            "Table public.users as U {", "id int", "}", "Table core.users {", "id int", "}", "Table \"order items\" as \"o i\" {", "id int", "}",
            "Ref: core.users.id > users.id", "Ref: core.users.id > public.users.id", "Ref: core.users.id - U.id",
            "Ref: \"order items\".id > core.users.id", "Ref: \"o i\".id <> U.id"
        )
        XCTAssertEqual(drawing.lines, [
            "users.id 1 -- 1+ core.users.id", "core.users.id 1 -- 1 users.id", "core.users.id 1 -- 1+ \"order items\".id",
            "\"order items\".id 1+ -- 1+ users.id",
        ])
    }

    /// An alias counts more than the name of a table, as in the DBML tools.
    func test_DB23_aliasLikeAnotherTable() {
        let drawing = draw("Table people as users {", "id int", "}", "Table users {", "id int", "}", "Table posts {", "by int", "}", "Ref: posts.by > users.id")
        XCTAssertEqual(drawing.lines, ["people.id 1 -- 1+ posts.by"])
        // But a column is in the table around it.
        let inside = draw("Table people as users {", "id int", "}", "Table posts {", "id int", "}", "Table users {", "best int [ref: > posts.id]", "}")
        XCTAssertEqual(inside.lines, ["posts.id 1 -- 1+ users.best"])
        // A name with a schema is no alias.
        let other = draw("Table people as users {", "id int", "}", "Table core.users {", "id int", "}", "Table posts {", "by int", "}", "Ref: posts.by > core.users.id")
        XCTAssertEqual(other.lines, ["core.users.id 1 -- 1+ posts.by"])
    }

    /// Of two tables with one alias, the first one has it.
    func test_DB23_sameAliasTwice() {
        let drawing = draw("Table a as x {", "id int", "}", "Table b as x {", "id int", "}", "Table c {", "id int", "}", "Ref: c.id > x.id")
        XCTAssertEqual(drawing.lines, ["a.id 1 -- 1+ c.id"])
    }

    // MARK: - Special lines

    func test_DB24_tableThatPointsToItself() throws {
        let drawing = draw("Table staff {", "id int", "boss int [ref: > staff.id]", "}")
        XCTAssertEqual(drawing.lines, ["staff.id 1 -- 1+ staff.boss"])
        let box = try drawing.node("staff").frame, loop = try drawing.edge("0")
        XCTAssertGreaterThanOrEqual(loop.points.count, 4)
        for end in [loop.points.first, loop.points.last] { XCTAssertEqual(try XCTUnwrap(end).x, box.maxX, accuracy: 0.01) }
        XCTAssertTrue(loop.points.allSatisfy { $0.x > box.maxX - 0.01 && $0.y > box.minY && $0.y < box.maxY })
        XCTAssertNotNil(loop.sourceLabel)
        XCTAssertNotNil(loop.targetLabel)
    }

    /// A column that a table has from a partial brings its relationship along. One that the table has itself does not.
    func test_DB25_relationshipsOfPartials() {
        let drawing = draw(
            "Table users {", "id int", "}", "TablePartial audit {", "created_by int [ref: > users.id]", "changed_by int [ref: > users.id]", "}",
            "Table posts {", "~audit", "changed_by int", "}", "Table tags {", "~audit", "post int [ref: > posts.id]", "}", "Ref: posts.id - users.id"
        )
        XCTAssertEqual(drawing.lines, [
            "posts.id 1 -- 1+ tags.post", "posts.id 1 -- 1 users.id", "users.id 1 -- 1+ posts.created_by", "users.id 1 -- 1+ tags.created_by",
            "users.id 1 -- 1+ tags.changed_by",
        ])
        XCTAssertEqual(drawing.edges.map(\.id), ["0", "1", "2", "3", "4"])
    }

    /// In a partial, a column without a table is one of the table that uses it.
    func test_DB25_partialsThatPointToThemselves() {
        for end in ["id", "p.id"] {
            let drawing = draw("TablePartial p {", "id int", "parent int [ref: > \(end)]", "}", "Table a {", "~p", "}", "Table core.b {", "~p", "}")
            XCTAssertEqual(drawing.lines, ["a.id 1 -- 1+ a.parent", "core.b.id 1 -- 1+ core.b.parent"], end)
        }
        // For the columns of another partial in the same table, the name `p` means nothing.
        let two = draw("TablePartial p {", "id int", "parent int [ref: > p.id]", "}", "TablePartial q {", "x int", "}", "Table a {", "~p", "~q", "}")
        XCTAssertEqual(two.lines, ["a.id 1 -- 1+ a.parent"])
        // With a schema, it is the name of a table.
        let table = draw("TablePartial p {", "id int", "parent int [ref: > core.p.id]", "}", "Table core.p {", "id int", "}", "Table a {", "~p", "}")
        XCTAssertEqual(table.lines, ["core.p.id 1 -- 1+ a.parent"])
    }

    // MARK: - The same relationship twice

    func test_DB26_sameRelationshipTwice() {
        let both = "Table users {\n id int\n}\nTable posts {\n user_id int [ref: > users.id]\n}\n"
        XCTAssertEqual(draw(both + "Ref: posts.user_id > users.id").lines, ["users.id 1 -- 1+ posts.user_id"])
        XCTAssertEqual(draw(both + "Ref: users.id < posts.user_id").lines, ["users.id 1 -- 1+ posts.user_id"])
        // Only one of them has a name.
        XCTAssertEqual(draw(both + "Ref author: posts.user_id > users.id").lines, ["users.id 1 -- 1+ posts.user_id: author"])
        XCTAssertEqual(draw(both + "Ref author: posts.user_id > users.id\nRef: posts.user_id > users.id").lines, ["users.id 1 -- 1+ posts.user_id: author"])
        XCTAssertEqual(draw(tables + "Ref author: posts.user_id > users.id\nRef author: posts.user_id > users.id").lines, ["users.id 1 -- 1+ posts.user_id: author"])
        // From both sides
        for sign in ["-", "<>"] {
            let drawing = draw(tables + "Ref: users.id \(sign) posts.id\nRef: posts.id \(sign) users.id")
            XCTAssertEqual(drawing.edges.map { "\($0.source) \($0.target)" }, ["users posts"], sign)
        }
    }

    func test_DB26_differentRelationshipsBetweenTheSameTables() {
        let drawing = draw(
            tables + "Ref: posts.user_id > users.id", "Ref: posts.id > users.id", "Ref: posts.user_id - users.id", "Ref one: posts.id > users.name",
            "Ref two: posts.id > users.name"
        )
        XCTAssertEqual(drawing.lines, [
            "users.id 1 -- 1+ posts.user_id", "users.id 1 -- 1+ posts.id", "posts.user_id 1 -- 1 users.id", "users.name 1 -- 1+ posts.id: one",
            "users.name 1 -- 1+ posts.id: two",
        ])
    }

    // MARK: - Mistakes

    func test_DB27_tableThatDoesNotExist() {
        let text = "Table posts {\n id int [ref: > nobody.id]\n}\nRef: posts.id > core.posts.id\nRef: nothing.id < posts.id\nRef: posts.id - posts.id"
        let drawing = DbmlRenderer().render(text)
        XCTAssertEqual(drawing.tree, "posts")
        XCTAssertEqual(drawing.lines, ["posts.id 1 -- 1 posts.id"])
        XCTAssertEqual(drawing.edges.map(\.id), ["3"])
        XCTAssertEqual(drawing.diagnostics.map(\.message), [
            "Table 'nobody' does not exist, so this relationship is not drawn", "Table 'core.posts' does not exist, so this relationship is not drawn",
            "Table 'nothing' does not exist, so this relationship is not drawn",
        ])
        XCTAssertEqual(drawing.diagnostics.map(\.code), ["undefinedTable", "undefinedTable", "undefinedTable"])
        XCTAssertEqual(drawing.diagnostics.map(\.severity), [.warning, .warning, .warning])
        let places = drawing.diagnostics.map { $0.range.substring(from: text).trimmingCharacters(in: .whitespacesAndNewlines) }
        XCTAssertEqual(places, ["nobody.id", "core.posts.id", "nothing.id"])
    }

    /// A place in the text gets one message, also if several tables have the partial.
    func test_DB27_oneMessageForAPartial() {
        let text = "TablePartial p {\n by int [ref: > nobody.id]\n}\nTable a {\n ~p\n}\nTable b {\n ~p\n}"
        XCTAssertEqual(DbmlRenderer().render(text).diagnostics.map(\.message), ["Table 'nobody' does not exist, so this relationship is not drawn"])
        // One of the parser about something else does not count.
        let codes = DbmlRenderer().render("Table a {\n id int\n}\nRef: a > b").diagnostics.map(\.code)
        XCTAssertEqual(codes, ["malformedRelationship", "malformedRelationship", "undefinedTable"])
    }
}
