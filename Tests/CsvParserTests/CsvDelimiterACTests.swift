import XCTest
import ParserCore
@testable import CsvParser

/// AC-DLM-001 through AC-DLM-012, AC-CFG-001: Delimiter auto-detection and configuration acceptance criteria.
final class CsvDelimiterACTests: XCTestCase {

    // MARK: - AC-DLM-001
    /// When `configuration.delimiter` is `nil`, the parser auto-detects the delimiter from the input.
    func test_AC_DLM_001_autoDetectsDelimiter() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a\tb\tc\n1\t2\t3\n")
        XCTAssertEqual(doc.delimiter, "\t")
    }

    // MARK: - AC-DLM-002
    /// Auto-detection inspects the first N rows (configurable, default 10) to determine the delimiter.
    func test_AC_DLM_002_autoDetectSampleSize() {
        // Use a small sample size to verify it is honored
        let config = CsvConfiguration(hasHeaderRow: false, autoDetectSampleSize: 2)
        let parser = CsvParser(configuration: config)
        let doc = parser.parse("a;b;c\n1;2;3\n4;5;6\n")
        XCTAssertEqual(doc.delimiter, ";")
        XCTAssertEqual(config.autoDetectSampleSize, 2)
    }

    // MARK: - AC-DLM-003
    /// Comma is detected as the delimiter when it is the most frequent candidate separator.
    func test_AC_DLM_003_commaDetected() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n1,2,3\n")
        XCTAssertEqual(doc.delimiter, ",")
    }

    // MARK: - AC-DLM-004
    /// Tab is detected as the delimiter when it is the most frequent candidate separator.
    func test_AC_DLM_004_tabDetected() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a\tb\tc\n1\t2\t3\n")
        XCTAssertEqual(doc.delimiter, "\t")
    }

    // MARK: - AC-DLM-005
    /// Semicolon is detected as the delimiter when it is the most frequent candidate separator.
    func test_AC_DLM_005_semicolonDetected() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a;b;c\n1;2;3\n")
        XCTAssertEqual(doc.delimiter, ";")
    }

    // MARK: - AC-DLM-006
    /// Pipe is detected as the delimiter when it is the most frequent candidate separator.
    func test_AC_DLM_006_pipeDetected() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a|b|c\n1|2|3\n")
        XCTAssertEqual(doc.delimiter, "|")
    }

    // MARK: - AC-DLM-007
    /// When auto-detection finds no candidate separators, the parser defaults to comma.
    func test_AC_DLM_007_fallbackToComma() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        // Single field per line, no separator candidates
        let doc = parser.parse("hello\nworld\n")
        XCTAssertEqual(doc.delimiter, ",")
    }

    // MARK: - AC-DLM-008
    /// Auto-detection ignores delimiter candidates that appear inside quoted fields.
    func test_AC_DLM_008_autoDetectIgnoresQuotedDelimiters() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        // Tabs are the real delimiter; commas appear only inside quoted fields
        let doc = parser.parse("\"a,b\"\tc\td\n\"e,f\"\tg\th\n")
        XCTAssertEqual(doc.delimiter, "\t")
    }

    // MARK: - AC-DLM-009
    /// Auto-detection selects the candidate that produces the most consistent column count across sampled rows.
    func test_AC_DLM_009_autoDetectConsistentColumnCount() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        // Semicolons produce consistent 3 columns; commas appear inconsistently
        let doc = parser.parse("a;b;c\n1;2;3\n4;5;6\n")
        XCTAssertEqual(doc.delimiter, ";")
        XCTAssertEqual(doc.columnCount, 3)
    }

    // MARK: - AC-DLM-010
    /// An explicitly configured delimiter overrides auto-detection entirely.
    func test_AC_DLM_010_explicitDelimiterOverridesAutoDetect() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: "|", hasHeaderRow: false))
        // Even though commas are prevalent, pipe is used because it's configured
        let doc = parser.parse("a,b|c,d\n1,2|3,4\n")
        XCTAssertEqual(doc.delimiter, "|")
        XCTAssertEqual(doc.rows[0].fields.count, 2)
    }

    // MARK: - AC-DLM-011
    /// The detected delimiter is accessible on the returned `CsvDocument`.
    func test_AC_DLM_011_detectedDelimiterAccessible() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a;b;c\n1;2;3\n")
        XCTAssertEqual(doc.delimiter, ";")
    }

    // MARK: - AC-DLM-012
    /// When auto-detection encounters ambiguous input, falls back to priority: comma > tab > semicolon > pipe.
    func test_AC_DLM_012_ambiguousFallbackPriority() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        // One comma and one tab per row => ambiguous => comma wins
        let doc = parser.parse("a,b\tc\nd,e\tf\n")
        XCTAssertEqual(doc.delimiter, ",")
    }

    // MARK: - AC-CFG-001
    /// Setting `delimiter` to the same character as `quoteCharacter` emits an `.error` diagnostic
    /// with code `.invalidConfiguration` and returns a `CsvDocument` with zero rows.
    func test_AC_CFG_001_delimiterSameAsQuoteCharacterProducesError() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: "\"", quoteCharacter: "\"", hasHeaderRow: false))
        let doc = parser.parse("a,b\n1,2\n")
        XCTAssertTrue(doc.diagnostics.hasErrors)
        let configError = doc.diagnostics.errors.first {
            $0.code == CsvDiagnosticCode.invalidConfiguration.rawValue
        }
        XCTAssertNotNil(configError, "Expected an invalidConfiguration error diagnostic")
        XCTAssertEqual(doc.rowCount, 0, "Document should have zero rows when configuration is invalid")
    }
}
