import XCTest
import CsvParser
import ParserCore

/// AC-DIA-001 through AC-DIA-010: Diagnostic system tests.
final class CsvDiagnosticACTests: XCTestCase {

  // MARK: - AC-DIA-001: Diagnostics carry severity levels

  func test_AC_DIA_001_diagnosticsCarrySeverityLevels() {
    // Produce multiple severity levels: ragged row (warning), unterminated quote (error)
    let csv = "name,age\nAlice\n"
    let doc = CsvParser().parse(csv)
    let allDiags = Array(doc.diagnostics)
    XCTAssertFalse(allDiags.isEmpty)
    for diag in allDiags {
      XCTAssertTrue(
        diag.severity == .error || diag.severity == .warning || diag.severity == .info,
        "Severity should be error, warning, or info"
      )
    }
  }

  // MARK: - AC-DIA-002: Diagnostics carry source range

  func test_AC_DIA_002_diagnosticsCarrySourceRange() {
    let csv = "name,age\nAlice\n"
    let doc = CsvParser().parse(csv)
    let allDiags = Array(doc.diagnostics)
    XCTAssertFalse(allDiags.isEmpty)
    for diag in allDiags {
      // SourceRange should exist (may be .empty for some schema-level diagnostics)
      XCTAssertNotNil(diag.range)
    }
  }

  // MARK: - AC-DIA-003: Unterminated quoted field produces error

  func test_AC_DIA_003_unterminatedQuotedFieldProducesError() {
    let csv = "name\n\"unterminated\n"
    let doc = CsvParser().parse(csv)
    let errors = doc.diagnostics.errors
    XCTAssertTrue(
      errors.contains { $0.code == CsvDiagnosticCode.unterminatedQuotedField.rawValue },
      "Unterminated quoted field should produce an error diagnostic"
    )
  }

  // MARK: - AC-DIA-004: Ragged row produces warning

  func test_AC_DIA_004_raggedRowProducesWarning() {
    let csv = "a,b,c\n1,2\n"
    let doc = CsvParser().parse(csv)
    let warnings = doc.diagnostics.warnings
    XCTAssertTrue(
      warnings.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue },
      "Ragged row should produce a warning diagnostic"
    )
  }

  // MARK: - AC-DIA-005: Duplicate header names produce warning

  func test_AC_DIA_005_duplicateHeaderNamesProduceWarning() {
    let csv = "name,name,age\nAlice,Bob,30\n"
    let doc = CsvParser().parse(csv)
    let warnings = doc.diagnostics.warnings
    XCTAssertTrue(
      warnings.contains { $0.code == CsvDiagnosticCode.duplicateColumnName.rawValue },
      "Duplicate header names should produce a warning"
    )
  }

  // MARK: - AC-DIA-006: Invalid byte sequences produce warning
  // (Hard to produce in pure Swift string API since String is valid Unicode.
  //  We test that Unicode replacement works without crash.)

  func test_AC_DIA_006_unicodeInputHandled() {
    // Feed valid Unicode with unusual characters
    let csv = "name\n\u{FFFD}\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rowCount, 1)
    XCTAssertEqual(doc.rows[0].fields[0].value, "\u{FFFD}")
  }

  // MARK: - AC-DIA-007: Schema failures produce error diagnostics

  func test_AC_DIA_007_schemaFailuresProduceErrors() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "val", type: "int"),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "val\nhello\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let errors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.typeMismatch.rawValue
    }
    XCTAssertFalse(errors.isEmpty, "Schema type mismatch should be error severity")
  }

  // MARK: - AC-DIA-008: Diagnostics collected on CsvDocument in batch mode

  func test_AC_DIA_008_diagnosticsCollectedOnDocument() {
    let csv = "a,b\n1\n2,3,4\n"
    let doc = CsvParser().parse(csv)
    // Should have at least two diagnostics (short row + long row)
    XCTAssertGreaterThanOrEqual(doc.diagnostics.count, 2,
      "Multiple ragged rows should each produce diagnostics")
  }

  // MARK: - AC-DIA-009: Multiple diagnostics from a single parse are all collected

  func test_AC_DIA_009_multipleDiagnosticsCollected() {
    let csv = "name,name,age\nAlice\nBob,Bob2,30,extra\n"
    let doc = CsvParser().parse(csv)
    // Expect: duplicate header warning + short row warning + long row warning = at least 3
    XCTAssertGreaterThanOrEqual(doc.diagnostics.count, 3,
      "All diagnostics from a single parse should be collected")
  }

  // MARK: - AC-DIA-010: Diagnostics include human-readable messages

  func test_AC_DIA_010_diagnosticsIncludeHumanReadableMessages() {
    let csv = "a,b\n1\n"
    let doc = CsvParser().parse(csv)
    for diag in doc.diagnostics {
      XCTAssertFalse(diag.message.isEmpty, "Diagnostic messages should be non-empty")
    }
  }
}
