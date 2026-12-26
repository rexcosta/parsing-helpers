import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlColumnTests: XCTestCase {
    private let parser = DbmlParser()

    /// Helper to parse a single column inside a table and return it.
    private func parseColumn(_ columnLine: String) -> ColumnDefinition? {
        let source = "Table t {\n  \(columnLine)\n}"
        let result = parser.parse(source)
        return result.schema?.tables.first?.columns.first
    }

    /// Helper to get settings from a single column.
    private func parseColumnSettings(_ columnLine: String) -> [ColumnSetting] {
        parseColumn(columnLine)?.settings ?? []
    }

    // AC-COL-001
    func test_AC_COL_001_basicColumn() {
        // id integer parses a column with name == "id" and type.name == "integer"
        let col = parseColumn("id integer")
        XCTAssertEqual(col?.name, "id")
        XCTAssertEqual(col?.type.name, "integer")
    }

    // AC-COL-002
    func test_AC_COL_002_primaryKeySetting() {
        // id integer [pk] parses with .primaryKey setting
        let settings = parseColumnSettings("id integer [pk]")
        XCTAssertTrue(settings.contains(.primaryKey))
    }

    // AC-COL-003
    func test_AC_COL_003_notNullSetting() {
        // name varchar [not null] parses with .notNull setting
        let settings = parseColumnSettings("name varchar [not null]")
        XCTAssertTrue(settings.contains(.notNull))
    }

    // AC-COL-004
    func test_AC_COL_004_uniqueSetting() {
        // email varchar [unique] parses with .unique setting
        let settings = parseColumnSettings("email varchar [unique]")
        XCTAssertTrue(settings.contains(.unique))
    }

    // AC-COL-005
    func test_AC_COL_005_incrementSetting() {
        // id integer [increment] parses with .increment setting
        let settings = parseColumnSettings("id integer [increment]")
        XCTAssertTrue(settings.contains(.increment))
    }

    // AC-COL-006
    func test_AC_COL_006_defaultStringValue() {
        // status varchar [default: 'draft'] parses with .default(.string("draft"))
        let settings = parseColumnSettings("status varchar [default: 'draft']")
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .string(let s) = v { return s == "draft" }
            return false
        }))
    }

    // AC-COL-007
    func test_AC_COL_007_defaultExpressionValue() {
        // created_at timestamp [default: `now()`] parses with .default(.expression("now()"))
        let settings = parseColumnSettings("created_at timestamp [default: `now()`]")
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .expression(let e) = v { return e == "now()" }
            return false
        }))
    }

    // AC-COL-008
    func test_AC_COL_008_defaultNumberValue() {
        // count integer [default: 0] parses with .default(.number(0))
        let settings = parseColumnSettings("count integer [default: 0]")
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .number(let n) = v { return n == 0 }
            return false
        }))
    }

    // AC-COL-009
    func test_AC_COL_009_defaultBooleanValue() {
        // active boolean [default: true] parses with .default(.boolean(true))
        let settings = parseColumnSettings("active boolean [default: true]")
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .boolean(let b) = v { return b == true }
            return false
        }))
    }

    // AC-COL-010
    func test_AC_COL_010_defaultNullValue() {
        // description text [default: null] parses with .default(.null)
        let settings = parseColumnSettings("description text [default: null]")
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .null = v { return true }
            return false
        }))
    }

    // AC-COL-011
    func test_AC_COL_011_noteSettingOnColumn() {
        // id integer [note: 'primary identifier'] parses with .note(...) containing "primary identifier"
        let settings = parseColumnSettings("id integer [note: 'primary identifier']")
        XCTAssertTrue(settings.contains(where: {
            if case .note(let n) = $0 { return n.text == "primary identifier" }
            return false
        }))
    }

    // AC-COL-012
    func test_AC_COL_012_inlineRefSetting() {
        // user_id integer [ref: > users.id] parses with .ref(InlineRef) containing a many-to-one reference
        let settings = parseColumnSettings("user_id integer [ref: > users.id]")
        XCTAssertTrue(settings.contains(where: {
            if case .ref(let r) = $0 {
                return r.operator == .manyToOne &&
                       r.endpoint.table == "users" &&
                       r.endpoint.columns == ["id"]
            }
            return false
        }))
    }

    // AC-COL-013
    func test_AC_COL_013_multipleSettings() {
        // id integer [pk, not null, increment] parses all three settings
        let settings = parseColumnSettings("id integer [pk, not null, increment]")
        XCTAssertTrue(settings.contains(.primaryKey))
        XCTAssertTrue(settings.contains(.notNull))
        XCTAssertTrue(settings.contains(.increment))
    }

    // AC-COL-014
    func test_AC_COL_014_typeWithArgs() {
        // amount decimal(10,2) parses with type.name == "decimal" and type.args == ["10", "2"]
        let col = parseColumn("amount decimal(10,2)")
        XCTAssertEqual(col?.type.name, "decimal")
        XCTAssertEqual(col?.type.args, ["10", "2"])
    }

    // AC-COL-015
    func test_AC_COL_015_quotedColumnName() {
        // "my column" varchar (quoted column name) parses with name == "my column"
        let col = parseColumn("\"my column\" varchar")
        XCTAssertEqual(col?.name, "my column")
    }

    // AC-COL-016
    func test_AC_COL_016_settingsOrderIndependent() {
        // Column settings are order-independent
        let settings1 = parseColumnSettings("id integer [not null, pk]")
        let settings2 = parseColumnSettings("id integer [pk, not null]")
        // Both should contain the same settings
        XCTAssertTrue(settings1.contains(.primaryKey))
        XCTAssertTrue(settings1.contains(.notNull))
        XCTAssertTrue(settings2.contains(.primaryKey))
        XCTAssertTrue(settings2.contains(.notNull))
    }

    // AC-COL-017
    func test_AC_COL_017_columnSourceRange() {
        // The AST range for each column spans from the column name through the end of its settings block
        let source = "Table t {\n  id integer [pk]\n}"
        let result = parser.parse(source)
        let col = result.schema?.tables.first?.columns.first
        XCTAssertNotNil(col?.range)
        // Column range should start at "id" (not at "Table")
        XCTAssertGreaterThan(col?.range.start.offset ?? 0, 0)
        // Column range should include the settings block "]"
        let extracted = col?.range.substring(from: source) ?? ""
        XCTAssertTrue(extracted.contains("id"))
        XCTAssertTrue(extracted.contains("[pk]"))
    }

    func test_AC_COL_017_rangeWithoutSettings() {
        let source = "Table t {\n  id integer\n\n  name varchar(10) // text\n  at \"a b\"\n}"
        let columns = parser.parse(source).schema?.tables.first?.columns ?? []
        XCTAssertEqual(columns.map { $0.range.substring(from: source) }, ["id integer", "name varchar(10)", "at \"a b\""])
    }

    // AC-COL-018
    func test_AC_COL_018_primaryKeyTwoWordForm() {
        // id integer [primary key] (two-word form) parses as .primaryKey
        let settings = parseColumnSettings("id integer [primary key]")
        XCTAssertTrue(settings.contains(.primaryKey))
    }

    // AC-COL-019
    func test_AC_COL_019_quotedTypeName() {
        // column_name "double precision" (quoted type name with spaces) parses with type.name == "double precision"
        let col = parseColumn("column_name \"double precision\"")
        XCTAssertEqual(col?.type.name, "double precision")
    }

    // AC-COL-020
    func test_AC_COL_020_nullSetting() {
        // column_name varchar [null] explicitly parses with .null setting
        let settings = parseColumnSettings("column_name varchar [null]")
        XCTAssertTrue(settings.contains(.null))
    }

    // AC-COL-021
    func test_AC_COL_021_checkSetting() {
        // column_name int [check: `amount > 0`] parses with .check("amount > 0") setting
        let settings = parseColumnSettings("column_name int [check: `amount > 0`]")
        XCTAssertTrue(settings.contains(where: {
            if case .check(let expr) = $0 { return expr == "amount > 0" }
            return false
        }))
    }

    // AC-COL-022
    func test_AC_COL_022_typeOfASchema() {
        // status v2.job_status [not null] parses with type.schema == "v2" and type.name == "job_status"
        let types = [
            "v2.job_status [not null]": ("v2", "job_status", nil),
            "\"my schema\".\"my type\" [not null]": ("my schema", "my type", nil),
            "v2.amount(10, 2) [not null]": ("v2", "amount", ["10", "2"]),
        ] as [String: (String, String, [String]?)]
        for (text, (schema, name, args)) in types {
            let result = parser.parse("Table t {\n  a \(text)\n  b int\n}")
            let columns = result.schema?.tables.first?.columns ?? []
            XCTAssertEqual(result.diagnostics.map(\.message), [], text)
            XCTAssertEqual(columns.map(\.name), ["a", "b"], text)
            XCTAssertEqual(columns.map(\.type.schema), [schema, nil], text)
            XCTAssertEqual(columns.first?.type.name, name)
            XCTAssertEqual(columns.first?.type.args, args)
            XCTAssertEqual(columns.first?.settings, [.notNull], text)
        }
    }

    // AC-COL-023
    func test_AC_COL_023_arrayTypes() {
        // tags text[] [not null] parses with type.name == "text[]"
        let names = ["text[]", "int[3][3]", "varchar(10)[]", "decimal(10, 2)[][]", "\"double precision\"[]", "table[]"]
        for name in names {
            let source = "Table t {\n  a \(name) [not null]\n  b s.\(name)\n  c int\n}"
            let result = parser.parse(source)
            let columns = result.schema?.tables.first?.columns ?? []
            XCTAssertEqual(result.diagnostics.map(\.message), [], name)
            XCTAssertEqual(columns.map(\.type.name), [name.filter { $0 != "\"" }, name.filter { $0 != "\"" }, "int"])
            XCTAssertEqual(columns.map(\.type.args), [nil, nil, nil])
            XCTAssertEqual(columns.map(\.settings), [[.notNull], [], []])
            XCTAssertEqual(columns.first?.type.range.substring(from: source), name)
        }
        // These are settings
        XCTAssertEqual(parseColumn("a int[pk]")?.type.name, "int")
        XCTAssertEqual(parseColumnSettings("a int[pk]"), [.primaryKey])
        XCTAssertEqual(parseColumn("a int []")?.type.name, "int")
    }

    // AC-COL-024
    func test_AC_COL_024_argumentsAsWritten() {
        // Each argument has its text as written, between two commas
        let args = [
            "(10, -2)": ["10", "-2"], "(10 byte)": ["10 byte"], "('a', 'b, c')": ["'a'", "'b, c'"], "(MAX)": ["MAX"], " (10)": ["10"],
            "(\n10,\n 2 // digits\n)": ["10", "2"],
        ]
        for (text, args) in args {
            XCTAssertEqual(parseColumn("a number\(text) [pk]")?.type.args, args, text)
            XCTAssertEqual(parseColumnSettings("a number\(text) [pk]"), [.primaryKey], text)
        }
        XCTAssertNil(parseColumn("a number()")?.type.args)
    }

    // AC-COL-025
    func test_AC_COL_025_numbersOfADefault() {
        // default: -5 parses with .default(.number(-5))
        let numbers = ["-5": -5, "+5": 5, "- 5": -5, "--5": 5, "+-+0.5": -0.5, "-.5": -0.5, "5.": 5, "1e3": 1000, "-2.5E-1": -0.25]
        for (text, number) in numbers {
            let result = parser.parse("Table t { a int [default: \(text), pk] }")
            XCTAssertEqual(result.diagnostics.map(\.message), [], text)
            XCTAssertEqual(result.schema?.tables.first?.columns.first?.settings, [.default(.number(number)), .primaryKey], text)
        }
    }

    // AC-COL-026
    func test_AC_COL_026_otherDefaults() {
        // A quoted text, a value of an enum, and words in any case
        let values: [String: DefaultValue] = [
            "\"text\"": .string("text"), "'''text'''": .string("text"), "active": .string("active"), "TRUE": .boolean(true), "faLse": .boolean(false),
            "NULL": .null, "status.active": .string("active"), "s.\"my status\".\"not active\"": .string("not active"), "Note": .string("Note"),
        ]
        for (text, value) in values {
            let result = parser.parse("Table t { a int [default: \(text), pk] }")
            XCTAssertEqual(result.diagnostics.map(\.message), [], text)
            XCTAssertEqual(result.schema?.tables.first?.columns.first?.settings, [.default(value), .primaryKey], text)
        }
    }

    // AC-COL-027
    func test_AC_COL_027_settingsWithoutBrackets() {
        // Old texts have pk and unique without brackets
        let result = parser.parse("Table t {\n  id int pk\n  a int UNIQUE pk [not null]\n  b int unique // text\n}")
        XCTAssertEqual(result.diagnostics.map(\.message), [])
        XCTAssertEqual(result.schema?.tables.first?.columns.map(\.name), ["id", "a", "b"])
        XCTAssertEqual(result.schema?.tables.first?.columns.map(\.settings), [[.primaryKey], [.unique, .primaryKey, .notNull], [.unique]])
    }
}
