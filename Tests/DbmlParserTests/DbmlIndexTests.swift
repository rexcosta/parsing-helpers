import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlIndexTests: XCTestCase {
    private let parser = DbmlParser()

    /// Helper to parse a table with an indexes block and return the indexes.
    private func parseIndexes(_ indexesBody: String) -> [IndexDefinition] {
        let source = """
        Table t {
          id integer
          name varchar
          col1 integer
          col2 integer
          indexes {
        \(indexesBody)
          }
        }
        """
        let result = parser.parse(source)
        return result.schema?.tables.first?.indexes ?? []
    }

    // AC-IDX-001
    func test_AC_IDX_001_singleColumnIndex() {
        // indexes { id } parses a single-column index on column "id"
        let indexes = parseIndexes("    id")
        XCTAssertEqual(indexes.count, 1)
        XCTAssertEqual(indexes.first?.columns, [.column("id")])
    }

    // AC-IDX-002
    func test_AC_IDX_002_compositeIndex() {
        // indexes { (col1, col2) } parses a composite index on two columns
        let indexes = parseIndexes("    (col1, col2)")
        XCTAssertEqual(indexes.count, 1)
        XCTAssertEqual(indexes.first?.columns, [.column("col1"), .column("col2")])
    }

    // AC-IDX-003
    func test_AC_IDX_003_expressionIndex() {
        // indexes { (`col1 * 2`) } parses an expression-based index
        let indexes = parseIndexes("    (`col1 * 2`)")
        XCTAssertEqual(indexes.count, 1)
        XCTAssertEqual(indexes.first?.columns, [.expression("col1 * 2")])
    }

    // AC-IDX-004
    func test_AC_IDX_004_indexWithNameSetting() {
        // indexes { (col1, col2) [name: 'idx_name'] } parses with .name("idx_name") setting
        let indexes = parseIndexes("    (col1, col2) [name: 'idx_name']")
        XCTAssertEqual(indexes.count, 1)
        let settings = indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.name("idx_name")))
    }

    // AC-IDX-005
    func test_AC_IDX_005_indexUniqueSetting() {
        // indexes { id [unique] } parses with .unique setting
        let indexes = parseIndexes("    id [unique]")
        let settings = indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.unique))
    }

    // AC-IDX-006
    func test_AC_IDX_006_indexPkSetting() {
        // indexes { id [pk] } parses with .pk setting
        let indexes = parseIndexes("    id [pk]")
        let settings = indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.pk))
    }

    // AC-IDX-007
    func test_AC_IDX_007_indexTypeBtree() {
        // indexes { id [type: btree] } parses with .type(.btree)
        let indexes = parseIndexes("    id [type: btree]")
        let settings = indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.type(.btree)))
    }

    // AC-IDX-008
    func test_AC_IDX_008_indexTypeHash() {
        // indexes { id [type: hash] } parses with .type(.hash)
        let indexes = parseIndexes("    id [type: hash]")
        let settings = indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.type(.hash)))
    }

    // AC-IDX-009
    func test_AC_IDX_009_indexMultipleSettings() {
        // indexes { id [unique, name: 'idx_id', type: btree] } parses multiple settings
        let indexes = parseIndexes("    id [unique, name: 'idx_id', type: btree]")
        let settings = indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.unique))
        XCTAssertTrue(settings.contains(.name("idx_id")))
        XCTAssertTrue(settings.contains(.type(.btree)))
    }

    // AC-IDX-010
    func test_AC_IDX_010_indexNoteSetting() {
        // indexes { id [note: 'fast lookup'] } parses with .note(...) setting
        let indexes = parseIndexes("    id [note: 'fast lookup']")
        let settings = indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .note(let n) = $0 { return n.text == "fast lookup" }
            return false
        }))
    }

    // AC-IDX-011
    func test_AC_IDX_011_multipleIndexEntries() {
        // Multiple index entries within a single indexes { } block are parsed in declaration order
        let indexes = parseIndexes("    id\n    name")
        XCTAssertEqual(indexes.count, 2)
        XCTAssertEqual(indexes[0].columns, [.column("id")])
        XCTAssertEqual(indexes[1].columns, [.column("name")])
    }

    // AC-IDX-012
    func test_AC_IDX_012_indexesBlockSourceRange() {
        // The indexes block range spans from the indexes keyword through the closing }
        let source = """
        Table t {
          id integer
          indexes {
            id
          }
        }
        """
        let result = parser.parse(source)
        let indexes = result.schema?.tables.first?.indexes ?? []
        XCTAssertGreaterThanOrEqual(indexes.count, 1)
        // The index definition should have a valid range
        let indexRange = indexes.first?.range
        XCTAssertNotNil(indexRange)
    }

    // AC-IDX-013
    func test_AC_IDX_013_compositeIndexMixingColumnAndExpression() {
        // indexes { (col1, (`lower(col2)`)) } parses a composite index mixing column and expression
        let indexes = parseIndexes("    (col1, `lower(col2)`)")
        XCTAssertEqual(indexes.count, 1)
        let columns = indexes.first?.columns ?? []
        XCTAssertEqual(columns.count, 2)
        XCTAssertEqual(columns[0], .column("col1"))
        XCTAssertEqual(columns[1], .expression("lower(col2)"))
    }

    // AC-IDX-015
    func test_AC_IDX_015_namesInOneLine() {
        // id name [unique] is one index of two columns, as (id, name) [unique] is
        let result = parser.parse("Table t { id int\n indexes {\n id name [unique]\n (id, name)\n id\n `a` name\n } }")
        let indexes = result.schema?.tables.first?.indexes ?? []
        XCTAssertEqual(result.diagnostics.map(\.message), [])
        XCTAssertEqual(indexes.map(\.columns), [
            [.column("id"), .column("name")], [.column("id"), .column("name")], [.column("id")], [.expression("a"), .column("name")],
        ])
        XCTAssertEqual(indexes.map(\.settings), [[.unique], [], [], []])
    }

    // AC-IDX-014
    func test_AC_IDX_014_sortOrder() {
        // (id [asc], name [desc]) has two columns. The order is not kept
        for (first, second) in [("asc", "desc"), ("DESC", "Asc")] {
            let result = parser.parse("Table t { id int\n indexes { (id [\(first)], `name` [\(second)], asc) [unique]\n desc } }")
            let indexes = result.schema?.tables.first?.indexes ?? []
            XCTAssertEqual(result.diagnostics.map(\.message), [])
            XCTAssertEqual(indexes.map(\.columns), [[.column("id"), .expression("name"), .column("asc")], [.column("desc")]])
            XCTAssertEqual(indexes.map(\.settings), [[.unique], []])
        }
    }
}
