import XCTest
import CsvParser
import ParserCore

/// Integration and end-to-end tests loading fixtures.
/// AC-IN-001 through AC-IN-010, AC-E2E-001 through AC-E2E-008.
final class CsvIntegrationACTests: XCTestCase {

  // MARK: - Fixture Loading

  private func fixtureURL(_ name: String) -> URL {
    // Locate Fixtures directory relative to the test file
    let thisFile = URL(fileURLWithPath: #filePath)
    let testsDir = thisFile.deletingLastPathComponent()
    return testsDir.appendingPathComponent("Fixtures").appendingPathComponent(name)
  }

  // MARK: - AC-IN-001: simple.csv fixture

  func test_AC_IN_001_simpleCSVFixture() throws {
    let url = fixtureURL("simple.csv")
    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.columnNames, ["name", "age", "city"])
    XCTAssertEqual(doc.rowCount, 2)
    XCTAssertEqual(doc.rows[0].fields[0].value, "Alice")
    XCTAssertEqual(doc.rows[0].fields[1].value, "30")
    XCTAssertEqual(doc.rows[0].fields[2].value, "NYC")
    XCTAssertEqual(doc.rows[1].fields[0].value, "Bob")
    XCTAssertFalse(doc.diagnostics.hasErrors)
  }

  // MARK: - AC-IN-002: quoted_fields.csv fixture

  func test_AC_IN_002_quotedFieldsFixture() throws {
    let url = fixtureURL("quoted_fields.csv")
    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.columnNames, ["name", "description", "value"])
    XCTAssertEqual(doc.rowCount, 3)
    // Row 0: embedded comma
    XCTAssertEqual(doc.rows[0].fields[1].value, "Has a comma, here")
    // Row 1: escaped quotes
    XCTAssertEqual(doc.rows[1].fields[1].value, "Said \"hello\"")
    // Row 2: embedded newline
    XCTAssertEqual(doc.rows[2].fields[1].value, "Line one\nLine two")
  }

  // MARK: - AC-IN-003: type_inference.csv fixture

  func test_AC_IN_003_typeInferenceFixture() throws {
    let url = fixtureURL("type_inference.csv")
    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.rowCount, 4)

    // Row 0: 42 -> int, 3.14 -> double, true -> bool, date, empty -> null, hello -> string
    XCTAssertEqual(doc.rows[0].fields[1].typedValue, .int(42))
    XCTAssertEqual(doc.rows[0].fields[2].typedValue, .double(3.14))
    XCTAssertEqual(doc.rows[0].fields[3].typedValue, .bool(true))
    if case .date = doc.rows[0].fields[4].typedValue {
      // Date parsed successfully
    } else {
      XCTFail("Expected date type for '2026-03-31'")
    }
    XCTAssertEqual(doc.rows[0].fields[5].typedValue, .null)
    XCTAssertEqual(doc.rows[0].fields[6].typedValue, .string("hello"))

    // Row 1: null marker "null" -> .null
    XCTAssertEqual(doc.rows[1].fields[5].typedValue, .null)
  }

  // MARK: - AC-IN-004: unicode.csv fixture

  func test_AC_IN_004_unicodeFixture() throws {
    let url = fixtureURL("unicode.csv")
    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.rowCount, 3)
    // CJK characters preserved
    XCTAssertTrue(doc.rows[0].fields[0].value.contains("\u{7530}"))
    // Emoji preserved
    XCTAssertEqual(doc.rows[0].fields[1].value, "\u{1F389}")
    // Accented characters preserved
    XCTAssertTrue(doc.rows[0].fields[2].value.contains("caf\u{00E9}"))
  }

  // MARK: - AC-IN-005: ragged_rows.csv fixture

  func test_AC_IN_005_raggedRowsFixture() throws {
    let url = fixtureURL("ragged_rows.csv")
    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.rowCount, 3)
    // Row 0 (Alice,30) is short -> padded, warning
    XCTAssertEqual(doc.rows[0].fields.count, 3)
    XCTAssertEqual(doc.rows[0].fields[2].typedValue, .null)
    // Row 1 (Bob,25,LA,extra) is long -> warning
    XCTAssertEqual(doc.rows[1].fields.count, 4)
    // Warnings should exist
    let raggedWarnings = doc.diagnostics.warnings.filter {
      $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue
    }
    XCTAssertGreaterThanOrEqual(raggedWarnings.count, 2)
  }

  // MARK: - AC-IN-006: comments.csv fixture

  func test_AC_IN_006_commentsFixture() throws {
    let url = fixtureURL("comments.csv")
    let doc = try CsvParser().parseFile(at: url)
    // Only data rows: Alice, Bob
    XCTAssertEqual(doc.rowCount, 2)
    XCTAssertEqual(doc.rows[0].fields[0].value, "Alice")
    XCTAssertEqual(doc.rows[1].fields[0].value, "Bob")
    // Comment lines produce info diagnostics
    let infoDiags = Array(doc.diagnostics).filter { $0.severity == .info }
    XCTAssertGreaterThanOrEqual(infoDiags.count, 3,
      "Comment lines should produce info diagnostics")
  }

  // MARK: - AC-IN-007: semicolon.csv auto-detected

  func test_AC_IN_007_semicolonAutoDetected() throws {
    let url = fixtureURL("semicolon.csv")
    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.delimiter, ";", "Semicolon should be auto-detected")
    XCTAssertEqual(doc.columnNames, ["name", "age", "city"])
    XCTAssertEqual(doc.rowCount, 2)
  }

  // MARK: - AC-IN-008: parseFile with non-existent path throws

  func test_AC_IN_008_parseFileNonExistentThrows() {
    let fakeURL = URL(fileURLWithPath: "/tmp/absolutely_nonexistent_\(UUID()).csv")
    XCTAssertThrowsError(try CsvParser().parseFile(at: fakeURL)) { error in
      XCTAssertTrue(error is SourceFileError)
    }
  }

  // MARK: - AC-IN-009: parse returns complete CsvDocument

  func test_AC_IN_009_parseReturnsCompleteCsvDocument() {
    let csv = "name,age\nAlice,30\nBob,25\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.columnNames, ["name", "age"])
    XCTAssertEqual(doc.rowCount, 2)
    XCTAssertEqual(doc.delimiter, ",")
    XCTAssertNotNil(doc.diagnostics)
  }

  // MARK: - AC-IN-010: parse with unterminated quote still returns document

  func test_AC_IN_010_parseWithUnterminatedQuoteStillReturnsDocument() {
    let csv = "name\n\"unterminated\n"
    let doc = CsvParser().parse(csv)
    // Document should still be populated
    XCTAssertGreaterThanOrEqual(doc.rowCount, 1)
    // Error diagnostic present
    XCTAssertTrue(doc.diagnostics.hasErrors)
    let errors = doc.diagnostics.errors
    XCTAssertTrue(errors.contains {
      $0.code == CsvDiagnosticCode.unterminatedQuotedField.rawValue
    })
  }

  // MARK: - AC-E2E-001: Valid CSV has zero error diagnostics

  func test_AC_E2E_001_validCSVHasZeroErrors() {
    let csv = "name,age\nAlice,30\nBob,25\n"
    let doc = CsvParser().parse(csv)
    XCTAssertFalse(doc.diagnostics.hasErrors)
    XCTAssertNotNil(doc.columnNames)
    XCTAssertEqual(doc.rowCount, 2)
  }

  // MARK: - AC-E2E-002: sourceLineNumber maps correctly

  func test_AC_E2E_002_sourceLineNumberMapsCorrectly() {
    let csv = "# comment\nname,age\nAlice,30\nBob,25\n"
    let doc = CsvParser().parse(csv)
    // Header is on source line 1, data starts on source line 2
    XCTAssertEqual(doc.rows[0].sourceLineNumber, 2)
    XCTAssertEqual(doc.rows[1].sourceLineNumber, 3)
  }

  // MARK: - AC-E2E-003: columnIndex in valid range

  func test_AC_E2E_003_columnIndexInValidRange() {
    let csv = "a,b,c\n1,2,3\n4,5,6\n"
    let doc = CsvParser().parse(csv)
    for row in doc.rows {
      for field in row.fields {
        XCTAssertGreaterThanOrEqual(field.columnIndex, 0)
        XCTAssertLessThan(field.columnIndex, doc.columnCount)
      }
    }
  }

  // MARK: - AC-E2E-004: Diagnostic messages are non-empty

  func test_AC_E2E_004_diagnosticMessagesNonEmpty() {
    let csv = "a,b\n1\n2,3,4\n"
    let doc = CsvParser().parse(csv)
    for diag in doc.diagnostics {
      XCTAssertFalse(diag.message.isEmpty)
      XCTAssertTrue(diag.severity == .error || diag.severity == .warning || diag.severity == .info)
    }
  }

  // MARK: - AC-E2E-005: parse and parseStream produce identical results

  func test_AC_E2E_005_parseAndParseStreamIdentical() async {
    let csv = "name,age\nAlice,30\nBob,25\nCharlie,35\n"
    let batchDoc = CsvParser().parse(csv)
    let stream = CsvParser().parseStream(csv)
    var streamRows: [CsvRow] = []
    for await row in stream {
      streamRows.append(row)
    }
    XCTAssertEqual(streamRows.count, batchDoc.rowCount)
    for (i, sr) in streamRows.enumerated() {
      let br = batchDoc.rows[i]
      XCTAssertEqual(sr.index, br.index)
      XCTAssertEqual(sr.sourceLineNumber, br.sourceLineNumber)
      XCTAssertEqual(sr.fields.count, br.fields.count)
      for (j, sf) in sr.fields.enumerated() {
        XCTAssertEqual(sf.value, br.fields[j].value)
      }
    }
  }

  // MARK: - AC-E2E-006: Complex CSV exercising all features

  func test_AC_E2E_006_complexCSVAllFeatures() {
    // BOM + header + comments + quoted fields + mixed line endings
    // + auto-detected semicolons + type inference + ragged row
    let bom = "\u{FEFF}"
    let csv = bom + """
    # metadata comment
    name;age;active
    Alice;30;true
    "Bob;Jr";25;false
    Charlie;35
    "Multi\r\nLine";40;TRUE

    """
    let doc = CsvParser().parse(csv)
    XCTAssertNotNil(doc.columnNames)
    XCTAssertGreaterThanOrEqual(doc.rowCount, 3)
  }

  // MARK: - AC-E2E-007: parse and parseFile produce structurally identical documents

  func test_AC_E2E_007_parseAndParseFileIdentical() throws {
    let content = "name,age\nAlice,30\nBob,25\n"
    let tempDir = FileManager.default.temporaryDirectory
    let url = tempDir.appendingPathComponent("e2e_test_\(UUID()).csv")
    try content.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }

    let stringDoc = CsvParser().parse(content)
    let fileDoc = try CsvParser().parseFile(at: url)

    XCTAssertEqual(stringDoc.columnNames, fileDoc.columnNames)
    XCTAssertEqual(stringDoc.rowCount, fileDoc.rowCount)
    for (i, sr) in stringDoc.rows.enumerated() {
      let fr = fileDoc.rows[i]
      XCTAssertEqual(sr.fields.count, fr.fields.count)
      for (j, sf) in sr.fields.enumerated() {
        XCTAssertEqual(sf.value, fr.fields[j].value)
      }
    }
  }

  // MARK: - AC-E2E-008: parseFileStream matches parseFile

  func test_AC_E2E_008_parseFileStreamMatchesParseFile() async throws {
    let content = "name,age\nAlice,30\nBob,25\n"
    let tempDir = FileManager.default.temporaryDirectory
    let url = tempDir.appendingPathComponent("e2e_stream_\(UUID()).csv")
    try content.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }

    let fileDoc = try CsvParser().parseFile(at: url)
    let stream = try CsvParser().parseFileStream(at: url)

    var streamRows: [CsvRow] = []
    for await row in stream {
      streamRows.append(row)
    }

    XCTAssertEqual(streamRows.count, fileDoc.rowCount)
    for (i, sr) in streamRows.enumerated() {
      let fr = fileDoc.rows[i]
      for (j, sf) in sr.fields.enumerated() {
        XCTAssertEqual(sf.value, fr.fields[j].value)
      }
    }
  }
}
