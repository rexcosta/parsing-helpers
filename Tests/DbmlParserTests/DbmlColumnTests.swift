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
}
