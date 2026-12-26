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

  func test_AC_REC_008_namedColumns() {
    let source = "Table t {\n  a int\n  b int\n  records (a, b) {\n    1\n    1, 2\n    1, 2, 3\n  }\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.diagnostics.map(\.code), Array(repeating: DbmlDiagnosticCode.raggedRecords.rawValue, count: 2))
    XCTAssertEqual(result.diagnostics.map(\.range.start.line), [4, 6])
    XCTAssertEqual(result.schema!.tables.first!.records?.rows.map(\.values.count), [1, 2, 3])
  }

  // AC-REC-009
  func test_AC_REC_009_columnsAndTable() {
    let source = """
      records users(id, "full name") { 1, 'Alice' }
      Table users {
        id int
        records (id) [example] {
          1
        }
      }
      Records s.users (id)
      {
        2
      }
      """
    let result = parser.parse(source)
    let schema = result.schema!
    XCTAssertEqual(result.diagnostics.map(\.message), [])
    XCTAssertEqual(schema.records.map(\.table?.name), ["users", "users"])
    XCTAssertEqual(schema.records.map(\.table?.schema), [nil, "s"])
    XCTAssertEqual(schema.records.map(\.columns), [["id", "full name"], ["id"]])
    XCTAssertEqual(schema.records.flatMap { $0.rows.map(\.values) }, [[.number(1), .string("Alice")], [.number(2)]])
    XCTAssertEqual(schema.tables.first?.records?.columns, ["id"])
    XCTAssertNil(schema.tables.first?.records?.table)
    XCTAssertEqual(schema.tables.first?.records?.rows.map(\.values), [[.number(1)]])
    XCTAssertEqual(result.ast!.children.map(\.kind), [.record, .table, .record])
  }

  // AC-REC-010
  func test_AC_REC_010_otherValues() {
    let values: [(String, RecordValue)] = [
      ("-100", .number(-100)), ("+1.5e3", .number(1500)), ("-.5", .number(-0.5)), ("\"text\"", .string("text")), ("'''text'''", .string("text")),
      ("Status.active", .string("active")), ("s.Status.\"not active\"", .string("not active")), ("TRUE", .boolean(true)), ("Null", .null),
      (#"'it\'s'"#, .string("it's")),
    ]
    for (text, value) in values {
      let result = parser.parse("Table t {\n  a int\n  records {\n    1, \(text), 'end'\n    \(text), 1, 'end' // comment\n  }\n}")
      XCTAssertEqual(result.diagnostics.map(\.message), [], text)
      XCTAssertEqual(result.schema!.tables.first!.records?.rows.map(\.values), [[.number(1), value, .string("end")], [value, .number(1), .string("end")]], text)
    }
  }

  // AC-REC-011
  func test_AC_REC_011_emptyFields() {
    let source = "Table t {\n  a int\n  records {\n    1, , 3\n    , 2, 3\n    1, 2,\n    ,,\n  }\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.diagnostics.map(\.message), [])
    XCTAssertEqual(result.schema!.tables.first!.records?.rows.map(\.values), [
      [.number(1), .null, .number(3)], [.null, .number(2), .number(3)], [.number(1), .number(2), .null], [.null, .null, .null],
    ])
  }

  // AC-REC-012
  func test_AC_REC_012_unexpectedValue() {
    let source = "Table t {\n  a int\n  records {\n    1, <, 'a'\n    1, 2 3, 'b'\n    4, 5, 'c'\n  }\n  b int\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.diagnostics.map(\.code), Array(repeating: DbmlDiagnosticCode.unexpectedToken.rawValue, count: 2))
    XCTAssertEqual(result.diagnostics.map { $0.range.substring(from: source) }, ["<", "3"])
    XCTAssertEqual(result.schema!.tables.first!.columns.map(\.name), ["a", "b"])
    XCTAssertEqual(result.schema!.tables.first!.records?.rows.map(\.values.count), [3, 3, 3])
    XCTAssertEqual(result.schema!.tables.first!.records?.rows.map(\.values.last), [.string("a"), .string("b"), .string("c")])
  }
}
