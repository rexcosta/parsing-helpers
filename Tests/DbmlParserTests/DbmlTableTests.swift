import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlTableTests: XCTestCase {
    private let parser = DbmlParser()

    // AC-TBL-001
    func test_AC_TBL_001_simpleTable() {
        // Table users { id int } parses to a TableDefinition with name == "users" and one column
        let source = """
        Table users {
          id int
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.count, 1)
        XCTAssertEqual(result.schema?.tables.first?.name, "users")
        XCTAssertEqual(result.schema?.tables.first?.columns.count, 1)
    }

    // AC-TBL-002
    func test_AC_TBL_002_schemaQualifiedTable() {
        // Table schema1.users { id int } parses with schema == "schema1" and name == "users"
        let source = """
        Table schema1.users {
          id int
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.schema, "schema1")
        XCTAssertEqual(result.schema?.tables.first?.name, "users")
    }

    // AC-TBL-003
    func test_AC_TBL_003_tableAlias() {
        // Table users as U { id int } parses with alias == "U"
        let source = """
        Table users as U {
          id int
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.alias, "U")
    }

    // AC-TBL-004
    func test_AC_TBL_004_tableHeadercolorSetting() {
        // Table users [headercolor: #3498db] { id int } parses with the headercolor table setting
        let source = """
        Table users [headercolor: #3498db] {
          id int
        }
        """
        let result = parser.parse(source)
        let setting = result.schema?.tables.first?.settings.first { $0.key == "headercolor" }
        XCTAssertNotNil(setting)
        if case .hexColor(let v) = setting?.value {
            XCTAssertEqual(v, "#3498db")
        } else {
            XCTFail("Expected hexColor value for headercolor setting")
        }
    }

    // AC-TBL-005
    func test_AC_TBL_005_tableNoteSetting() {
        // Table users [note: 'User accounts'] { id int } parses with the table-level note setting
        let source = """
        Table users [note: 'User accounts'] {
          id int
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.note?.text, "User accounts")
    }

    // AC-TBL-006
    func test_AC_TBL_006_multipleColumns() {
        // A table with multiple columns parses all columns in declaration order
        let source = """
        Table users {
          id integer
          name varchar
          email varchar
        }
        """
        let result = parser.parse(source)
        let columns = result.schema?.tables.first?.columns ?? []
        XCTAssertEqual(columns.count, 3)
        XCTAssertEqual(columns[0].name, "id")
        XCTAssertEqual(columns[1].name, "name")
        XCTAssertEqual(columns[2].name, "email")
    }

    // AC-TBL-007
    func test_AC_TBL_007_tableWithIndexes() {
        // A table containing an indexes { } block parses the indexes as children of the table
        let source = """
        Table users {
          id integer
          indexes {
            id
          }
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.indexes.count, 1)
    }

    // AC-TBL-008
    func test_AC_TBL_008_tableWithCheckConstraints() {
        // A table containing check constraints parses them within the table scope
        let source = """
        Table orders {
          amount integer
          `amount > 0`
        }
        """
        let result = parser.parse(source)
        XCTAssertGreaterThanOrEqual(result.schema?.tables.first?.checkConstraints.count ?? 0, 1)
    }

    // AC-TBL-009
    func test_AC_TBL_009_tableWithRecords() {
        // A table containing a Records { } block parses sample data rows
        let source = """
        Table users {
          id integer
          name varchar
          Records {
            1, 'Alice'
            2, 'Bob'
          }
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema?.tables.first?.records)
        XCTAssertEqual(result.schema?.tables.first?.records?.rows.count, 2)
    }

    // AC-TBL-010
    func test_AC_TBL_010_sourceRangeSpansFullBlock() {
        // The AST range spans from the Table keyword through the closing }
        let source = "Table users { id int }"
        let result = parser.parse(source)
        let range = result.schema?.tables.first?.range
        XCTAssertNotNil(range)
        XCTAssertEqual(range?.start.offset, 0)
        XCTAssertEqual(range?.end.offset, source.utf8.count)
    }

    // AC-TBL-011
    func test_AC_TBL_011_tableWithAllFeatures() {
        // A table with all features parses completely with all children present
        let source = """
        Table schema1.users as U [headercolor: #3498db] {
          id integer [pk, increment]
          name varchar [not null]
          ~base_columns
          indexes {
            id [unique]
          }
          `id > 0`
          Records {
            1, 'Alice'
          }
          Note: 'User accounts'
        }
        """
        let result = parser.parse(source)
        let table = result.schema?.tables.first
        XCTAssertNotNil(table)
        XCTAssertEqual(table?.schema, "schema1")
        XCTAssertEqual(table?.name, "users")
        XCTAssertEqual(table?.alias, "U")
        XCTAssertGreaterThanOrEqual(table?.settings.count ?? 0, 1)
        XCTAssertGreaterThanOrEqual(table?.columns.count ?? 0, 2)
        XCTAssertGreaterThanOrEqual(table?.indexes.count ?? 0, 1)
        XCTAssertNotNil(table?.note)
    }

    // AC-TBL-012
    func test_AC_TBL_012_quotedTableName() {
        // Table name using double-quoted identifier parses with name == "my table"
        let source = """
        Table "my table" {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.name, "my table")
    }

    // AC-TBL-013
    func test_AC_TBL_013_multipleTables() {
        // Multiple tables in a single DBML file parse as separate TableDefinition entries
        let source = """
        Table users {
          id integer
        }
        Table posts {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.count, 2)
    }

    // AC-TBL-014
    func test_AC_TBL_014_tableWithStandaloneNote() {
        // Table with standalone Note block (inside table body) parses the note as the table's note content
        let source = """
        Table users {
          id integer
          Note: 'User accounts'
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.note?.text, "User accounts")
    }
}
