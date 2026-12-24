import XCTest
import ParserCore
@testable import CsvParser

/// AC-QUO-001 through AC-QUO-016: Quoting and escaping acceptance criteria.
final class CsvQuotingACTests: XCTestCase {

    // MARK: - AC-QUO-001
    /// A field enclosed in double quotes preserves the literal content between the quotes.
    func test_AC_QUO_001_quotedFieldPreservesContent() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"hello\",world\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
        XCTAssertEqual(doc.rows[0].fields[1].value, "world")
        XCTAssertFalse(doc.rows[0].fields[1].wasQuoted)
    }

    // MARK: - AC-QUO-002
    /// A quoted field containing the delimiter character preserves the delimiter as literal content.
    func test_AC_QUO_002_quotedFieldPreservesDelimiter() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"a,b\",c\n")
        XCTAssertEqual(doc.rows[0].fields.count, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a,b")
        XCTAssertEqual(doc.rows[0].fields[1].value, "c")
    }

    // MARK: - AC-QUO-003
    /// A quoted field containing a LF newline preserves the embedded newline.
    func test_AC_QUO_003_quotedFieldPreservesLF() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\nline2\",b\n")
        XCTAssertEqual(doc.rows.count, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\nline2")
    }

    // MARK: - AC-QUO-004
    /// A quoted field containing a CRLF preserves the embedded CRLF.
    func test_AC_QUO_004_quotedFieldPreservesCRLF() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\r\nline2\",b\n")
        XCTAssertEqual(doc.rows.count, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\r\nline2")
    }

    // MARK: - AC-QUO-005
    /// A quoted field containing a CR preserves the embedded CR.
    func test_AC_QUO_005_quotedFieldPreservesCR() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\rline2\",b\n")
        XCTAssertEqual(doc.rows.count, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\rline2")
    }

    // MARK: - AC-QUO-006
    /// Two consecutive double quotes inside a quoted field are unescaped to a single double quote.
    func test_AC_QUO_006_escapedQuotesUnescaped() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"say \"\"hello\"\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "say \"hello\"")
    }

    // MARK: - AC-QUO-007
    /// An empty quoted field (`""`) produces an empty string.
    func test_AC_QUO_007_emptyQuotedFieldProducesEmptyString() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    // MARK: - AC-QUO-008
    /// A quoted field containing only escaped quotes (`""""`) produces a single `"` character.
    func test_AC_QUO_008_onlyEscapedQuotesProducesSingleQuote() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        // CSV: """",b  →  open " + escaped "" + close " = single quote character
        let doc = parser.parse("\"\"\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "\"")
    }

    // MARK: - AC-QUO-009
    /// Whitespace before the opening quote is discarded; the field is still treated as quoted.
    func test_AC_QUO_009_whitespaceBeforeOpeningQuoteDiscarded() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("  \"hello\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    // MARK: - AC-QUO-010
    /// Whitespace after the closing quote before the next delimiter produces a warning diagnostic.
    func test_AC_QUO_010_whitespaceAfterClosingQuoteWarning() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"hello\"  ,b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.diagnostics.hasWarnings, "Whitespace after closing quote should produce a warning")
    }

    // MARK: - AC-QUO-011
    /// An unquoted field containing a double quote in the middle is treated as literal text with a warning.
    func test_AC_QUO_011_unquotedFieldWithQuoteProducesWarning() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("hel\"lo,b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hel\"lo")
        XCTAssertTrue(doc.diagnostics.hasWarnings, "Unquoted field with embedded quote should produce a warning")
        let quoteWarning = doc.diagnostics.warnings.first {
            $0.code == CsvDiagnosticCode.unquotedFieldContainsQuote.rawValue
        }
        XCTAssertNotNil(quoteWarning)
    }

    // MARK: - AC-QUO-012
    /// An unterminated quoted field returns the partial content with an error diagnostic.
    func test_AC_QUO_012_unterminatedQuotedFieldProducesError() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"unterminated\n")
        XCTAssertTrue(doc.diagnostics.hasErrors, "Unterminated quoted field should produce an error")
        let unterminatedError = doc.diagnostics.errors.first {
            $0.code == CsvDiagnosticCode.unterminatedQuotedField.rawValue
        }
        XCTAssertNotNil(unterminatedError)
    }

    // MARK: - AC-QUO-013
    /// The quote character is configurable via `configuration.quoteCharacter`.
    func test_AC_QUO_013_configurableQuoteCharacter() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", quoteCharacter: "'", hasHeaderRow: false))
        let doc = parser.parse("'hello',b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    // MARK: - AC-QUO-014
    /// A quoted field that spans multiple lines is correctly reassembled as a single field value.
    func test_AC_QUO_014_multiLineQuotedField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\nline2\nline3\",b\n")
        XCTAssertEqual(doc.rows.count, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\nline2\nline3")
    }

    // MARK: - AC-QUO-015
    /// A quoted field containing only whitespace preserves the whitespace literally.
    func test_AC_QUO_015_quotedWhitespacePreserved() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false, trimWhitespace: true))
        let doc = parser.parse("\"  \t \",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "  \t ")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    // MARK: - AC-QUO-016
    /// An unterminated quoted field has `wasQuoted` set to `true`.
    func test_AC_QUO_016_unterminatedQuotedFieldHasWasQuoted() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"unterminated")
        XCTAssertTrue(doc.diagnostics.hasErrors)
        // The unterminated field should still be marked as quoted
        let field = doc.rows.first?.fields.first
        XCTAssertNotNil(field)
        XCTAssertTrue(field?.wasQuoted ?? false, "Unterminated quoted field should have wasQuoted = true")
    }
}
