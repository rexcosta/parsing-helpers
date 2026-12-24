import XCTest
import CsvParser
import ParserCore

/// AC-ROW-001 through AC-ROW-009: Ragged rows, padding, blank lines, strict mode.
final class CsvRowACTests: XCTestCase {

  // MARK: - AC-ROW-001: Short row padded with null

  func test_AC_ROW_001_shortRowPaddedWithNull() {
    let csv = "name,age,city\nAlice,30\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rowCount, 1)
    let row = doc.rows[0]
    XCTAssertEqual(row.fields.count, 3, "Short row should be padded to 3 fields")
    XCTAssertEqual(row.fields[2].typedValue, .null, "Padded field should be .null")
  }

  // MARK: - AC-ROW-002: Padding produces warning diagnostic

  func test_AC_ROW_002_paddingProducesWarningDiagnostic() {
    let csv = "name,age,city\nAlice,30\n"
    let doc = CsvParser().parse(csv)
    let warnings = doc.diagnostics.warnings
    XCTAssertTrue(
      warnings.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue },
      "Short row should produce an inconsistentFieldCount warning"
    )
  }

  // MARK: - AC-ROW-003: Extra fields preserved with warning

  func test_AC_ROW_003_extraFieldsPreservedWithWarning() {
    let csv = "name,age,city\nAlice,30,NYC,extra\n"
    let doc = CsvParser().parse(csv)
    let row = doc.rows[0]
    XCTAssertEqual(row.fields.count, 4, "Extra field should be preserved")
    XCTAssertEqual(row.fields[3].value, "extra")
    let warnings = doc.diagnostics.warnings
    XCTAssertTrue(
      warnings.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue },
      "Extra fields should produce a warning"
    )
  }

  // MARK: - AC-ROW-004: First data row establishes column count when no header

  func test_AC_ROW_004_firstDataRowEstablishesColumnCount() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b,c\n1,2\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.columnCount, 3, "First row should set column count to 3")
    XCTAssertEqual(doc.rows[1].fields.count, 3, "Second row should be padded to 3")
  }

  // MARK: - AC-ROW-005: Blank line treated as single empty field row

  func test_AC_ROW_005_blankLineProducesEmptyRow() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b\n\nc,d\n"
    let doc = CsvParser(configuration: config).parse(csv)
    // Row 0: a,b  Row 1: blank line (single empty field)  Row 2: c,d
    XCTAssertEqual(doc.rowCount, 3)
    let blankRow = doc.rows[1]
    XCTAssertEqual(blankRow.fields.count, 2, "Blank row padded to expected width")
    XCTAssertEqual(blankRow.fields[0].value, "")
  }

  // MARK: - AC-ROW-005b: skipBlankLines discards blank lines

  func test_AC_ROW_005b_skipBlankLinesDiscardsBlankLines() {
    var config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    config.skipBlankLines = true
    let csv = "a,b\n\nc,d\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 2, "Blank lines should be skipped")
  }

  // MARK: - AC-ROW-006: Strict mode promotes ragged-row warnings to errors

  func test_AC_ROW_006_strictModePromotesWarningsToErrors() {
    var config = CsvConfiguration(delimiter: ",")
    config.strictMode = true
    let csv = "name,age,city\nAlice,30\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let errors = doc.diagnostics.errors
    XCTAssertTrue(
      errors.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue },
      "In strict mode, ragged rows should produce errors"
    )
  }

  // MARK: - AC-ROW-007: Row numbering is 0-based and accounts for comments

  func test_AC_ROW_007_rowNumberingAccountsForComments() {
    let csv = "# comment\nname,age\nAlice,30\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rowCount, 1)
    let row = doc.rows[0]
    XCTAssertEqual(row.index, 0, "Logical row index should be 0-based")
  }

  // MARK: - AC-ROW-008: CsvRow tracks logical index and source line number

  func test_AC_ROW_008_rowTracksLogicalAndSourceLineNumber() {
    let csv = "# comment\nname,age\nAlice,30\nBob,25\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rows[0].index, 0)
    XCTAssertEqual(doc.rows[0].sourceLineNumber, 2, "Source line should account for comment + header")
    XCTAssertEqual(doc.rows[1].index, 1)
    XCTAssertEqual(doc.rows[1].sourceLineNumber, 3)
  }

  // MARK: - AC-ROW-009: First data row field count is canonical when no headers

  func test_AC_ROW_009_firstDataRowIsCanonicalColumnCount() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b\n1,2,3\n4\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.columnCount, 2, "First data row (2 fields) sets canonical count")
    // Row 1 has extra field (3 fields) -> warning
    XCTAssertEqual(doc.rows[1].fields.count, 3, "Extra fields preserved")
    // Row 2 has too few (1 field) -> padded
    XCTAssertEqual(doc.rows[2].fields.count, 2, "Short row padded")
  }
}
