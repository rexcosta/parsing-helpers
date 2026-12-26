import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlTablePartialTests: XCTestCase {
  private let parser = DbmlParser()

  // AC-PRT-001
  func test_AC_PRT_001_basicPartialDefinition() {
    let result = parser.parse("TablePartial base_columns {\n  id integer [pk]\n  created_at timestamp\n}")
    let partial = result.schema!.tablePartials.first!
    XCTAssertEqual(partial.name, "base_columns")
    XCTAssertEqual(partial.columns.count, 2)
    XCTAssertEqual(partial.columns[0].name, "id")
    XCTAssertEqual(partial.columns[0].type.name, "integer")
    XCTAssertEqual(partial.columns[1].name, "created_at")
    XCTAssertEqual(partial.columns[1].type.name, "timestamp")
  }

  // AC-PRT-002
  func test_AC_PRT_002_partialInjection() {
    let source = "TablePartial base {\n  id integer [pk]\n}\nTable users {\n  ~base\n  name varchar\n}"
    let result = parser.parse(source)
    let table = result.schema!.tables.first!
    XCTAssertEqual(table.partialInjections.count, 1)
    XCTAssertEqual(table.partialInjections.first!.partialName, "base")
    XCTAssertEqual(table.columns.count, 1)
    XCTAssertEqual(table.columns.first!.name, "name")
  }

  // AC-PRT-003
  func test_AC_PRT_003_partialColumnsMatchTableColumns() {
    let result = parser.parse("TablePartial p {\n  id integer [pk, not null]\n}")
    let col = result.schema!.tablePartials.first!.columns.first!
    XCTAssertEqual(col.type.name, "integer")
    XCTAssertTrue(col.settings.contains(.primaryKey))
    XCTAssertTrue(col.settings.contains(.notNull))
  }

  // AC-PRT-004
  func test_AC_PRT_004_multipleInjections() {
    let source = "Table t {\n  ~partial_a\n  ~partial_b\n}"
    let result = parser.parse(source)
    let injections = result.schema!.tables.first!.partialInjections
    XCTAssertEqual(injections.count, 2)
    XCTAssertEqual(injections[0].partialName, "partial_a")
    XCTAssertEqual(injections[1].partialName, "partial_b")
  }

  // AC-PRT-005
  func test_AC_PRT_005_partialWithIndexes() {
    let source = "TablePartial base {\n  id integer [pk]\n  indexes {\n    id [unique]\n  }\n}"
    let result = parser.parse(source)
    let partial = result.schema!.tablePartials.first!
    XCTAssertEqual(partial.columns.count, 1)
    XCTAssertEqual(partial.indexes.count, 1)
  }

  // AC-PRT-006
  func test_AC_PRT_006_partialSourceRange() {
    let source = "TablePartial base {\n  id integer\n}"
    let result = parser.parse(source)
    let partial = result.schema!.tablePartials.first!
    XCTAssertEqual(partial.range.start.offset, 0)
    XCTAssertTrue(partial.range.end.offset > 0)
  }

  // AC-PRT-007
  func test_AC_PRT_007_injectionSourceRange() {
    let source = "Table t {\n  ~base_cols\n}"
    let result = parser.parse(source)
    let inj = result.schema!.tables.first!.partialInjections.first!
    XCTAssertTrue(inj.range.start.offset > 0)
    XCTAssertTrue(inj.range.end.offset > inj.range.start.offset)
  }

  // AC-PRT-008
  func test_AC_PRT_008_undefinedPartial() {
    let source = "TablePartial a { id int }\nTable t {\n  ~a\n  ~\"b c\"\n  ~missing\n}\nTablePartial \"b c\" { at timestamp }"
    let result = parser.parse(source)
    XCTAssertEqual(result.schema!.tables.first!.partialInjections.map(\.partialName), ["a", "b c", "missing"])
    XCTAssertEqual(result.diagnostics.map(\.code), [DbmlDiagnosticCode.undefinedPartial.rawValue])
    XCTAssertEqual(result.diagnostics.all.first?.severity, .warning)
    XCTAssertEqual(result.diagnostics.all.first?.range.substring(from: source), "~missing")
  }

  // AC-PRT-009
  func test_AC_PRT_009_checksAndNote() {
    let source = """
      TablePartial a [note: 'text'] {
        id int
        checks { `id > 0` [name: 'positive'] }
        checks int
        `id < 9`
      }
      TablePartial b { id int
        Note: 'text' }
      """
    let result = parser.parse(source)
    let partials = result.schema!.tablePartials
    XCTAssertEqual(result.diagnostics.map(\.message), [])
    XCTAssertEqual(partials.map { $0.columns.map(\.name) }, [["id", "checks"], ["id"]])
    XCTAssertEqual(partials.map { $0.checkConstraints.map(\.expression) }, [["id > 0", "id < 9"], []])
    XCTAssertEqual(partials.first?.checkConstraints.first?.name, "positive")
    XCTAssertEqual(partials.map(\.note?.text), ["text", "text"])
  }
}
