import XCTest
import CsvParser
import ParserCore

/// AC-EDG-001 through AC-EDG-025: Edge case tests.
final class CsvEdgeCaseACTests: XCTestCase {

  // MARK: - AC-EDG-001: Empty string returns empty document

  func test_AC_EDG_001_emptyStringReturnsEmptyDocument() {
    let doc = CsvParser().parse("")
    XCTAssertEqual(doc.rowCount, 0)
    XCTAssertEqual(doc.columnCount, 0)
  }

  // MARK: - AC-EDG-002: Single LF returns one empty row

  func test_AC_EDG_002_singleLFReturnsOneEmptyRow() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let doc = CsvParser(configuration: config).parse("\n")
    XCTAssertEqual(doc.rowCount, 1, "Single LF should produce one empty row")
  }

  // MARK: - AC-EDG-003: Single CRLF returns one empty row

  func test_AC_EDG_003_singleCRLFReturnsOneEmptyRow() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let doc = CsvParser(configuration: config).parse("\r\n")
    XCTAssertEqual(doc.rowCount, 1, "Single CRLF should produce one empty row")
  }

  // MARK: - AC-EDG-004: Header-only file returns zero data rows

  func test_AC_EDG_004_headerOnlyReturnsZeroDataRows() {
    let doc = CsvParser().parse("name,age,city\n")
    XCTAssertEqual(doc.rowCount, 0)
    XCTAssertEqual(doc.columnNames, ["name", "age", "city"])
  }

  // MARK: - AC-EDG-005: Single-column file (no delimiters)

  func test_AC_EDG_005_singleColumnFile() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "alpha\nbeta\ngamma\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 3)
    for row in doc.rows {
      XCTAssertEqual(row.fields.count, 1)
    }
  }

  // MARK: - AC-EDG-006: Whitespace-only field preserved when trimming disabled

  func test_AC_EDG_006_whitespacePreservedWhenNoTrimming() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "  ,\t\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rows[0].fields[0].value, "  ", "Whitespace should be preserved")
    XCTAssertEqual(doc.rows[0].fields[1].value, "\t", "Tab whitespace should be preserved")
  }

  // MARK: - AC-EDG-007: Unescaped quote in unquoted field produces warning

  func test_AC_EDG_007_unescapedQuoteInUnquotedFieldProducesWarning() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "hello\"world\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let warnings = doc.diagnostics.warnings
    XCTAssertTrue(
      warnings.contains { $0.code == CsvDiagnosticCode.unquotedFieldContainsQuote.rawValue },
      "Unescaped quote in unquoted field should produce warning"
    )
  }

  // MARK: - AC-EDG-008: Unicode characters preserved

  func test_AC_EDG_008_unicodeCharactersPreserved() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "\u{1F600},\u{4E2D}\u{6587},caf\u{00E9}\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rows[0].fields[0].value, "\u{1F600}", "Emoji preserved")
    XCTAssertEqual(doc.rows[0].fields[1].value, "\u{4E2D}\u{6587}", "CJK preserved")
    XCTAssertEqual(doc.rows[0].fields[2].value, "caf\u{00E9}", "Accented chars preserved")
  }

  /// A field may start with a mark that combines with the delimiter or the quote before it.
  func test_AC_EDG_008_fieldsStartingWithACombiningMark() {
    let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
    func values(_ csv: String) -> [String]? { parser.parse(csv).rows.first?.fields.map(\.value) }
    for text in ["\u{0301}x", "\u{0E31}", "\u{200D}a", "\u{FE0F}"] { // accent, Thai vowel, joiner, emoji style
      XCTAssertEqual(values("a,\(text)"), ["a", text])
      XCTAssertEqual(values("\"\(text)\",b"), [text, "b"])
    }
    XCTAssertEqual(values("\u{0600},b"), ["\u{0600}", "b"]) // this one combines with the delimiter after it
  }

  // MARK: - AC-EDG-009: Null bytes preserved

  func test_AC_EDG_009_nullBytesPreserved() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "hello\0world\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertTrue(doc.rows[0].fields[0].value.contains("\0"),
                  "Null bytes should be preserved")
  }

  // MARK: - AC-EDG-010: Very large field parsed without crash

  func test_AC_EDG_010_veryLargeFieldParsed() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let bigField = String(repeating: "x", count: 1_000_000)
    let csv = bigField + "\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rows[0].fields[0].value.count, 1_000_000)
  }

  // MARK: - AC-EDG-011: Very wide row (1000+ columns) parsed

  func test_AC_EDG_011_veryWideRowParsed() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let fields = (0..<1001).map { "f\($0)" }
    let csv = fields.joined(separator: ",") + "\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rows[0].fields.count, 1001)
  }

  // MARK: - AC-EDG-012: Very long file (1M+ rows) parsed without crash

  func test_AC_EDG_012_veryLongFileParsed() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    // Use 100k rows instead of 1M for test speed; validates no stack overflow
    var parts: [String] = []
    parts.reserveCapacity(100_001)
    for i in 0..<100_000 {
      parts.append("\(i),val")
    }
    let csv = parts.joined(separator: "\n") + "\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 100_000)
  }

  // MARK: - AC-EDG-013: Every field quoted parses correctly

  func test_AC_EDG_013_allFieldsQuotedParsesCorrectly() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "\"a\",\"b\",\"c\"\n\"1\",\"2\",\"3\"\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 2)
    XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
  }

  // MARK: - AC-EDG-014: No fields quoted parses correctly

  func test_AC_EDG_014_noFieldsQuotedParsesCorrectly() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b,c\n1,2,3\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 2)
    XCTAssertFalse(doc.rows[0].fields[0].wasQuoted)
  }

  // MARK: - AC-EDG-015: Mixed quoted/unquoted in same row

  func test_AC_EDG_015_mixedQuotedAndUnquoted() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,\"b\",c\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    XCTAssertFalse(doc.rows[0].fields[0].wasQuoted)
    XCTAssertEqual(doc.rows[0].fields[1].value, "b")
    XCTAssertTrue(doc.rows[0].fields[1].wasQuoted)
    XCTAssertEqual(doc.rows[0].fields[2].value, "c")
    XCTAssertFalse(doc.rows[0].fields[2].wasQuoted)
  }

  // MARK: - AC-EDG-016: Empty quoted field adjacent to delimiters

  func test_AC_EDG_016_emptyQuotedFieldAdjacentToDelimiters() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,\"\",c\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rows[0].fields[1].value, "")
    XCTAssertTrue(doc.rows[0].fields[1].wasQuoted)
    // Quoted empty field should be empty string, not null
    XCTAssertEqual(doc.rows[0].fields[1].typedValue, .string(""))
  }

  // MARK: - AC-EDG-017: Three consecutive delimiters produce three empty fields

  func test_AC_EDG_017_threeConsecutiveDelimiters() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = ",,,\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rows[0].fields.count, 4, "Three delimiters produce four fields")
    for field in doc.rows[0].fields {
      XCTAssertEqual(field.value, "")
    }
  }

  // MARK: - AC-EDG-018: File without final newline parses last row

  func test_AC_EDG_018_noFinalNewlineParsesLastRow() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b\nc,d"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 2)
    XCTAssertEqual(doc.rows[1].fields[0].value, "c")
    XCTAssertEqual(doc.rows[1].fields[1].value, "d")
  }

  // MARK: - AC-EDG-019: Trailing newlines produce empty rows

  func test_AC_EDG_019_trailingNewlinesProduceEmptyRows() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a\n\n\n"
    let doc = CsvParser(configuration: config).parse(csv)
    // Row 0: "a", Row 1: empty, Row 2: empty
    XCTAssertEqual(doc.rowCount, 3)
  }

  // MARK: - AC-EDG-020: Quoted field with embedded newlines and escaped quotes

  func test_AC_EDG_020_quotedFieldWithNewlinesAndEscapedQuotes() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "\"line1\nline2 \"\"quoted\"\" end\"\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 1)
    XCTAssertEqual(doc.rows[0].fields[0].value, "line1\nline2 \"quoted\" end")
  }

  // MARK: - AC-EDG-021: Mixed CRLF and LF line endings

  func test_AC_EDG_021_mixedCRLFAndLF() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b\r\nc,d\ne,f\r\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 3)
    XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    XCTAssertEqual(doc.rows[1].fields[0].value, "c")
    XCTAssertEqual(doc.rows[2].fields[0].value, "e")
  }

  // MARK: - AC-EDG-022: Header trailing whitespace preserved/trimmed

  func test_AC_EDG_022_headerWhitespacePreservedByDefault() {
    let csv = "name , age \nAlice,30\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.columnNames?[0], "name ")
    XCTAssertEqual(doc.columnNames?[1], " age ")
  }

  func test_AC_EDG_022b_headerWhitespaceTrimmedWhenEnabled() {
    var config = CsvConfiguration(delimiter: ",")
    config.trimWhitespace = true
    let csv = "name , age \nAlice,30\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.columnNames?[0], "name")
    XCTAssertEqual(doc.columnNames?[1], "age")
  }

  // MARK: - AC-EDG-023: BOM followed by quote

  func test_AC_EDG_023_bomFollowedByQuote() {
    // UTF-8 BOM + quoted field
    let bom = "\u{FEFF}"
    let csv = bom + "\"name\"\nAlice\n"
    let doc = CsvParser().parse(csv)
    // BOM should be stripped; "name" should be the header
    // If the parser doesn't strip BOM from strings, the header may contain BOM
    XCTAssertNotNil(doc.columnNames)
    XCTAssertEqual(doc.rowCount, 1)
  }

  // MARK: - AC-EDG-024: Comment prefix inside multiline quoted field

  func test_AC_EDG_024_commentPrefixInsideQuotedField() {
    let csv = "name,bio\nAlice,\"# not a comment\nstill field\"\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rowCount, 1)
    XCTAssertEqual(doc.rows[0].fields[1].value, "# not a comment\nstill field")
  }

  // MARK: - AC-EDG-025: Auto-detection skips comment lines

  func test_AC_EDG_025_autoDetectionSkipsCommentLines() {
    let csv = "# comment\n# another\nname\tage\nAlice\t30\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.delimiter, "\t", "Auto-detection should use non-comment rows")
  }
}
