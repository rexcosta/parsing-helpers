import XCTest
import ParserCore
@testable import CsvParser

/// AC-REC-001 through AC-REC-006, AC-FLD-001 through AC-FLD-007, AC-HDR-001 through AC-HDR-005:
/// Core parsing acceptance criteria (record separation, field separation, header row).
final class CsvParsingACTests: XCTestCase {

    // =========================================================================
    // MARK: - Record Separation (AC-REC-001 through AC-REC-006)
    // =========================================================================

    // MARK: - AC-REC-001
    /// CRLF (`\r\n`) terminates a record (RFC 4180 standard).
    func test_AC_REC_001_crlfTerminatesRecord() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\r\nc,d\r\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b")
        XCTAssertEqual(doc.rows[1].fields[0].value, "c")
        XCTAssertEqual(doc.rows[1].fields[1].value, "d")
    }

    // MARK: - AC-REC-002
    /// LF (`\n`) alone terminates a record (extension).
    func test_AC_REC_002_lfTerminatesRecord() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\nc,d\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "c")
    }

    // MARK: - AC-REC-003
    /// CR (`\r`) alone terminates a record (extension).
    func test_AC_REC_003_crTerminatesRecord() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\rc,d\r")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b")
        XCTAssertEqual(doc.rows[1].fields[0].value, "c")
        XCTAssertEqual(doc.rows[1].fields[1].value, "d")
    }

    // MARK: - AC-REC-004
    /// Mixed line endings within a single file are handled correctly.
    func test_AC_REC_004_mixedLineEndings() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\nb\r\nc\rd\n")
        XCTAssertEqual(doc.rowCount, 4)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "b")
        XCTAssertEqual(doc.rows[2].fields[0].value, "c")
        XCTAssertEqual(doc.rows[3].fields[0].value, "d")
    }

    // MARK: - AC-REC-005
    /// The last record may or may not end with a line terminator; both cases parse correctly.
    func test_AC_REC_005_lastRecordWithAndWithoutTerminator() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))

        // With terminator
        let doc1 = parser.parse("a,b\nc,d\n")
        XCTAssertEqual(doc1.rowCount, 2)
        XCTAssertEqual(doc1.rows[1].fields[1].value, "d")

        // Without terminator
        let doc2 = parser.parse("a,b\nc,d")
        XCTAssertEqual(doc2.rowCount, 2)
        XCTAssertEqual(doc2.rows[1].fields[1].value, "d")
    }

    // MARK: - AC-REC-006
    /// Multiple consecutive blank lines produce empty records (one per blank line).
    func test_AC_REC_006_consecutiveBlankLinesProduceEmptyRecords() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\n\n\nb\n")
        // "a", blank, blank, "b" => 4 rows
        XCTAssertEqual(doc.rowCount, 4)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "")
        XCTAssertEqual(doc.rows[2].fields[0].value, "")
        XCTAssertEqual(doc.rows[3].fields[0].value, "b")
    }

    // =========================================================================
    // MARK: - Field Separation (AC-FLD-001 through AC-FLD-007)
    // =========================================================================

    // MARK: - AC-FLD-001
    /// The configured delimiter character separates fields within a record.
    func test_AC_FLD_001_delimiterSeparatesFields() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b")
        XCTAssertEqual(doc.rows[0].fields[2].value, "c")
    }

    // MARK: - AC-FLD-002
    /// Adjacent delimiters (e.g., `,,`) produce an empty field between them.
    func test_AC_FLD_002_adjacentDelimitersProduceEmptyField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,,c\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "")
        XCTAssertEqual(doc.rows[0].fields[2].value, "c")
    }

    // MARK: - AC-FLD-003
    /// A trailing delimiter at the end of a record produces a trailing empty field.
    func test_AC_FLD_003_trailingDelimiterProducesEmptyField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[2].value, "")
    }

    // MARK: - AC-FLD-004
    /// A leading delimiter at the start of a record produces a leading empty field.
    func test_AC_FLD_004_leadingDelimiterProducesEmptyField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse(",b,c\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b")
        XCTAssertEqual(doc.rows[0].fields[2].value, "c")
    }

    // MARK: - AC-FLD-005
    /// A record with no delimiter characters is parsed as a single field.
    func test_AC_FLD_005_noDelimiterProducesSingleField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("onlyfield\n")
        XCTAssertEqual(doc.rows[0].fields.count, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "onlyfield")
    }

    // MARK: - AC-FLD-006
    /// Whitespace surrounding delimiters is preserved in field values by default.
    func test_AC_FLD_006_whitespacePreservedByDefault() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse(" a , b , c \n")
        XCTAssertEqual(doc.rows[0].fields[0].value, " a ")
        XCTAssertEqual(doc.rows[0].fields[1].value, " b ")
        XCTAssertEqual(doc.rows[0].fields[2].value, " c ")
    }

    // MARK: - AC-FLD-007
    /// When `configuration.trimWhitespace` is `true`, leading and trailing whitespace is trimmed from unquoted fields.
    func test_AC_FLD_007_trimWhitespace() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false, trimWhitespace: true))
        let doc = parser.parse(" a , b , c \n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b")
        XCTAssertEqual(doc.rows[0].fields[2].value, "c")
    }

    // =========================================================================
    // MARK: - Header Row (AC-HDR-001 through AC-HDR-005)
    // =========================================================================

    // MARK: - AC-HDR-001
    /// When `hasHeaderRow` is `true`, the first non-comment record is consumed as column names.
    func test_AC_HDR_001_headerRowConsumedAsColumnNames() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: true))
        let doc = parser.parse("name,age\nAlice,30\nBob,25\n")
        XCTAssertEqual(doc.columnNames, ["name", "age"])
        XCTAssertEqual(doc.rowCount, 2, "Header row should not count as a data row")
    }

    // MARK: - AC-HDR-002
    /// Column names from the header are accessible on the returned `CsvDocument`.
    func test_AC_HDR_002_columnNamesAccessible() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: true))
        let doc = parser.parse("x,y,z\n1,2,3\n")
        XCTAssertNotNil(doc.columnNames)
        XCTAssertEqual(doc.columnNames, ["x", "y", "z"])
    }

    // MARK: - AC-HDR-003
    /// Data rows can be accessed by column name via the header mapping.
    func test_AC_HDR_003_accessFieldByColumnName() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: true))
        let doc = parser.parse("name,age\nAlice,30\n")
        let row = doc.rows[0]
        let nameField = row.field(named: "name")
        XCTAssertNotNil(nameField)
        XCTAssertEqual(nameField?.value, "Alice")
        let ageField = row.field(named: "age")
        XCTAssertNotNil(ageField)
        XCTAssertEqual(ageField?.value, "30")
    }

    // MARK: - AC-HDR-004
    /// When `hasHeaderRow` is `false`, no record is consumed as a header; all records are data rows.
    func test_AC_HDR_004_noHeaderAllRecordsAreData() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\nc,d\n")
        XCTAssertNil(doc.columnNames)
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-HDR-005
    /// Duplicate column names in the header row are allowed but produce a warning diagnostic.
    func test_AC_HDR_005_duplicateColumnNamesProduceWarning() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: true))
        let doc = parser.parse("name,name,age\nAlice,Bob,30\n")
        XCTAssertEqual(doc.columnNames, ["name", "name", "age"])
        XCTAssertTrue(doc.diagnostics.hasWarnings, "Duplicate column names should produce a warning")
        let dupWarning = doc.diagnostics.warnings.first {
            $0.code == CsvDiagnosticCode.duplicateColumnName.rawValue
        }
        XCTAssertNotNil(dupWarning, "Expected a duplicateColumnName warning")
    }
}
