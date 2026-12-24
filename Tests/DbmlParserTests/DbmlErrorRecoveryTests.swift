import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlErrorRecoveryTests: XCTestCase {
  private let parser = DbmlParser()

  // AC-ERR-001
  func test_AC_ERR_001_neverCrash() {
    let inputs = ["", " ", "!@#$", "Table {", "Enum { }", "Ref:", "{{{", String(repeating: "x", count: 10000)]
    for input in inputs {
      _ = parser.parse(input)
    }
  }

  // AC-ERR-002
  func test_AC_ERR_002_partialASTOnInvalidInput() {
    let result = parser.parse("Table valid { id int }\nINVALID stuff\nTable also_valid { id int }")
    XCTAssertNotNil(result.schema)
    XCTAssertEqual(result.schema!.tables.count, 2)
  }

  // AC-ERR-003
  func test_AC_ERR_003_unclosedTable() {
    let result = parser.parse("Table users { id int")
    XCTAssertTrue(result.diagnostics.hasErrors)
    let hasUnclosed = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unclosedBlock.rawValue }
    XCTAssertTrue(hasUnclosed)
  }

  // AC-ERR-004
  func test_AC_ERR_004_unclosedEnum() {
    let result = parser.parse("Enum status { draft")
    XCTAssertTrue(result.diagnostics.hasErrors)
    let hasUnclosed = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unclosedBlock.rawValue }
    XCTAssertTrue(hasUnclosed)
  }

  // AC-ERR-005
  func test_AC_ERR_005_unclosedIndexes() {
    let result = parser.parse("Table t {\n  id int\n  indexes { id")
    XCTAssertTrue(result.diagnostics.hasErrors)
  }

  // AC-ERR-006
  func test_AC_ERR_006_unknownTopLevel() {
    let result = parser.parse("View users { }")
    XCTAssertTrue(result.diagnostics.hasErrors)
    let hasUnexpected = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unexpectedToken.rawValue }
    XCTAssertTrue(hasUnexpected)
  }

  // AC-ERR-007
  func test_AC_ERR_007_malformedColumn() {
    let result = parser.parse("Table t {\n  id [pk]\n  name varchar\n}")
    XCTAssertTrue(result.diagnostics.hasErrors)
    XCTAssertEqual(result.schema!.tables.first!.columns.count, 1)
    XCTAssertEqual(result.schema!.tables.first!.columns.first!.name, "name")
  }

  // AC-ERR-008
  func test_AC_ERR_008_malformedRelationship() {
    let result = parser.parse("Ref: users.id posts.user_id")
    XCTAssertTrue(result.diagnostics.hasErrors)
  }

  // AC-ERR-009
  func test_AC_ERR_009_duplicateTableNames() {
    let result = parser.parse("Table users { id int }\nTable users { id int }")
    let hasDup = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.duplicateDefinition.rawValue }
    XCTAssertTrue(hasDup)
  }

  // AC-ERR-010
  func test_AC_ERR_010_duplicateEnumNames() {
    let result = parser.parse("Enum status { draft }\nEnum status { active }")
    let hasDup = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.duplicateDefinition.rawValue }
    XCTAssertTrue(hasDup)
  }

  // AC-ERR-011
  func test_AC_ERR_011_errorPositionAccuracy() {
    let source = "Table t {\n  id int\n  name int\n  bad [pk]\n  ok int\n}"
    let result = parser.parse(source)
    for diag in result.diagnostics where diag.severity == .error {
      XCTAssertTrue(diag.range.start.line >= 0)
    }
  }

  // AC-ERR-012
  func test_AC_ERR_012_multipleErrorsCollected() {
    let result = parser.parse("Table t { id }\nTable u { name }")
    let errorCount = result.diagnostics.filter({ $0.severity == .error }).count
    XCTAssertGreaterThanOrEqual(errorCount, 2)
  }

  // AC-ERR-013
  func test_AC_ERR_013_partialSchemaWithErrors() {
    let result = parser.parse("Table valid { id int }\nBroken stuff\nTable also { name varchar }")
    XCTAssertNotNil(result.schema)
    XCTAssertTrue(result.diagnostics.hasErrors)
    XCTAssertGreaterThanOrEqual(result.schema!.tables.count, 1)
  }

  // AC-ERR-014
  func test_AC_ERR_014_unknownColumnSetting() {
    let result = parser.parse("Table t {\n  id int [unknown_setting]\n}")
    let hasUnknown = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unknownSetting.rawValue }
    XCTAssertTrue(hasUnknown)
    XCTAssertEqual(result.schema!.tables.first!.columns.count, 1)
  }

  // AC-ERR-015
  func test_AC_ERR_015_missingComma() {
    let result = parser.parse("Table t {\n  id int [pk not null]\n}")
    // Parser should still produce the column
    XCTAssertEqual(result.schema!.tables.first!.columns.count, 1)
  }

  // AC-ERR-016
  func test_AC_ERR_016_invalidReferentialAction() {
    let result = parser.parse("Ref: a.id > b.id [delete: invalid]")
    let hasInvalid = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.invalidReferentialAction.rawValue }
    XCTAssertTrue(hasInvalid)
  }

  // AC-ERR-017
  func test_AC_ERR_017_trailingContent() {
    let result = parser.parse("Table t { id int }\nrandom trailing stuff")
    XCTAssertTrue(result.diagnostics.hasErrors)
  }
}
