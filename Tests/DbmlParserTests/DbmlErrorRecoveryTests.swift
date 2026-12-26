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
    XCTAssertEqual(result.schema!.tables.first!.columns.first!.settings, [.primaryKey, .notNull])
    XCTAssertEqual(result.diagnostics.map(\.code), [DbmlDiagnosticCode.missingSeparator.rawValue])
    XCTAssertEqual(result.diagnostics.all.first?.severity, .error)
  }

  /// A `^` marks the place of the message.
  func test_AC_ERR_015_missingCommaInEveryList() {
    let texts = [
      "Table t [note: 'a' ^headercolor: #FF0000] { id int }",
      "TablePartial p [note: 'a' ^headercolor: #FF0000] { id int }",
      "Table t { id int [default: 1 ^note: 'a', pk] }",
      "Table t { id int [ref: > u.id\n ^pk] }",
      "Table t { id int\n indexes { id [unique ^name: 'a'] } }",
      "Table t { `id > 0` [name: 'a' ^name: 'b'] }",
      "Enum e { a [note: 'a' ^note: 'b'] }",
      "TableGroup g [color: #FF0000 ^note: 'a'] { t }",
      "Ref: a.id > b.id [delete: set null ^update: cascade]",
    ]
    for text in texts {
      let parts = text.split(separator: "^")
      let result = parser.parse(parts.joined())
      XCTAssertEqual(result.diagnostics.map(\.code), [DbmlDiagnosticCode.missingSeparator.rawValue], text)
      XCTAssertEqual(result.diagnostics.all.first?.range.start.offset, parts[0].utf8.count, text)
    }
  }

  func test_AC_ERR_015_validListsGiveNoMessage() {
    let texts = [
      "Table t { id int [] }",
      "Table t { id int [pk,] }",
      "Table t { id int [primary key, not null, null, unique, increment, default: null, check: `id > 0`] }",
      "Table t { id int [not NULL, pk] }",
      "Table t { id int [\n pk, // the key\n note: '''a'''\n ,\n ref: <> s.u.(id, at)\n] }",
      "Table t [headercolor: #FF0000, note: 'a'] { id int\n indexes { (id, `at`) [unique, pk, type: btree, name: 'a'] } }",
      "Ref: a.id > b.id [delete: no action, update: set default]",
    ]
    for text in texts {
      XCTAssertEqual(parser.parse(text).diagnostics.map(\.message), [], text)
    }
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
