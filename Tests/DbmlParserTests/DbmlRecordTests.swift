import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlRecordTests: XCTestCase {
  private let parser = DbmlParser()

  // AC-REC-001
  func test_AC_REC_001_basicRecords() {
    let source = "Table users {\n  id integer\n  name varchar\n  Records {\n    1, 'Alice'\n    2, 'Bob'\n  }\n}"
    let result = parser.parse(source)
    let records = result.schema!.tables.first!.records!
    XCTAssertEqual(records.rows.count, 2)
    XCTAssertEqual(records.rows[0].values.count, 2)
    XCTAssertEqual(records.rows[1].values.count, 2)
  }

  // AC-REC-002
  func test_AC_REC_002_stringValues() {
    let source = "Table t {\n  name varchar\n  Records {\n    'hello'\n  }\n}"
    let result = parser.parse(source)
    let val = result.schema!.tables.first!.records!.rows.first!.values.first!
    XCTAssertEqual(val, .string("hello"))
  }

  // AC-REC-003
  func test_AC_REC_003_numericValues() {
    let source = "Table t {\n  a int\n  b decimal\n  Records {\n    42, 3.14\n  }\n}"
    let result = parser.parse(source)
    let values = result.schema!.tables.first!.records!.rows.first!.values
    XCTAssertEqual(values[0], .number(42))
    XCTAssertEqual(values[1], .number(3.14))
  }

  // AC-REC-004
  func test_AC_REC_004_booleanValues() {
    let source = "Table t {\n  a boolean\n  Records {\n    true\n    false\n  }\n}"
    let result = parser.parse(source)
    let rows = result.schema!.tables.first!.records!.rows
    XCTAssertEqual(rows[0].values.first, .boolean(true))
    XCTAssertEqual(rows[1].values.first, .boolean(false))
  }

  // AC-REC-005
  func test_AC_REC_005_nullValues() {
    let source = "Table t {\n  a int\n  Records {\n    null\n  }\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.schema!.tables.first!.records!.rows.first!.values.first, .null)
  }

  // AC-REC-006
  func test_AC_REC_006_expressionValues() {
    let source = "Table t {\n  a timestamp\n  Records {\n    `now()`\n  }\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.schema!.tables.first!.records!.rows.first!.values.first, .expression("now()"))
  }

  // AC-REC-007
  func test_AC_REC_007_emptyRecords() {
    let source = "Table t {\n  a int\n  Records {\n  }\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.schema!.tables.first!.records!.rows.count, 0)
  }

  // AC-REC-008
  func test_AC_REC_008_raggedRecords() {
    let source = "Table t {\n  a int\n  b int\n  Records {\n    1, 2\n    3\n  }\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.schema!.tables.first!.records!.rows.count, 2)
    let hasRagged = result.diagnostics.contains {
      $0.code == DbmlDiagnosticCode.raggedRecords.rawValue
    }
    XCTAssertTrue(hasRagged)
  }
}
