import XCTest
import ParserCore
@testable import CsvParser

/// AC-API-001 through AC-API-013: API behavior acceptance criteria.
final class CsvAPIACTests: XCTestCase {

    // MARK: - AC-API-001
    /// `parse(_ source:)` accepts a `String` and returns a `CsvDocument` synchronously.
    func test_AC_API_001_parseAcceptsStringReturnsCsvDocument() {
        let parser = CsvParser()
        let doc: CsvDocument = parser.parse("a,b\n1,2\n")
        XCTAssertNotNil(doc)
        XCTAssertEqual(doc.rowCount, 1)
    }

    // MARK: - AC-API-002
    /// `parseStream(_ source:)` accepts a `String` and returns an `AsyncStream<CsvRow>`.
    func test_AC_API_002_parseStreamAcceptsStringReturnsAsyncStream() async {
        let parser = CsvParser()
        let stream: AsyncStream<CsvRow> = parser.parseStream("a,b\n1,2\n")
        var rows: [CsvRow] = []
        for await row in stream {
            rows.append(row)
        }
        XCTAssertEqual(rows.count, 1)
    }

    // MARK: - AC-API-003
    /// `parseFile(at:)` accepts a file URL and returns a `CsvDocument` synchronously; throws for IO failures.
    func test_AC_API_003_parseFileThrowsForMissingFile() {
        let parser = CsvParser()
        let fakeURL = URL(fileURLWithPath: "/tmp/nonexistent_csv_ac_test_\(UUID().uuidString).csv")
        XCTAssertThrowsError(try parser.parseFile(at: fakeURL)) { error in
            XCTAssertTrue(error is SourceFileError, "Expected SourceFileError, got \(type(of: error))")
        }
    }

    // MARK: - AC-API-004
    /// `parseFileStream(at:)` accepts a file URL and returns an `AsyncStream<CsvRow>`; throws for IO failures.
    func test_AC_API_004_parseFileStreamThrowsForMissingFile() {
        let parser = CsvParser()
        let fakeURL = URL(fileURLWithPath: "/tmp/nonexistent_csv_ac_test_\(UUID().uuidString).csv")
        XCTAssertThrowsError(try parser.parseFileStream(at: fakeURL)) { error in
            XCTAssertTrue(error is SourceFileError, "Expected SourceFileError, got \(type(of: error))")
        }
    }

    // MARK: - AC-API-005
    /// Both `parse()` and `parseStream()` produce the same row sequence for identical input.
    func test_AC_API_005_parseAndParseStreamProduceSameRows() async {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let input = "a,b,c\n1,2,3\nx,y,z\n"
        let doc = parser.parse(input)

        let stream = parser.parseStream(input)
        var streamRows: [CsvRow] = []
        for await row in stream {
            streamRows.append(row)
        }

        XCTAssertEqual(doc.rows.count, streamRows.count)
        for i in 0..<doc.rows.count {
            XCTAssertEqual(doc.rows[i].fields.count, streamRows[i].fields.count)
            for j in 0..<doc.rows[i].fields.count {
                XCTAssertEqual(doc.rows[i].fields[j].value, streamRows[i].fields[j].value)
            }
        }
    }

    // MARK: - AC-API-006
    /// `parseStream()` yields each row individually as it is fully parsed, then finishes the stream.
    func test_AC_API_006_parseStreamYieldsRowsIndividually() async {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let input = "r0c0,r0c1\nr1c0,r1c1\nr2c0,r2c1\n"
        let stream = parser.parseStream(input)
        var count = 0
        for await row in stream {
            XCTAssertEqual(row.index, count)
            count += 1
        }
        XCTAssertEqual(count, 3)
    }

    // MARK: - AC-API-007
    /// `CsvParser` can be instantiated with no arguments via `init()`.
    func test_AC_API_007_defaultInit() {
        let parser = CsvParser()
        XCTAssertNotNil(parser)
        XCTAssertNil(parser.configuration.delimiter)
    }

    // MARK: - AC-API-008
    /// `CsvParser` can be instantiated with `init(configuration:)` accepting a `CsvConfiguration`.
    func test_AC_API_008_configurationInit() {
        let config = CsvConfiguration(delimiter: "\t", hasHeaderRow: false)
        let parser = CsvParser(configuration: config)
        XCTAssertEqual(parser.configuration.delimiter, "\t")
        XCTAssertFalse(parser.configuration.hasHeaderRow)
    }

    // MARK: - AC-API-009
    /// `CsvConfiguration` provides sensible defaults.
    func test_AC_API_009_configurationDefaults() {
        let config = CsvConfiguration()
        XCTAssertNil(config.delimiter, "Default delimiter should be nil (auto-detect)")
        XCTAssertEqual(config.quoteCharacter, "\"")
        XCTAssertEqual(config.commentPrefix, "#")
        XCTAssertTrue(config.hasHeaderRow)
        XCTAssertFalse(config.trimWhitespace)
        XCTAssertFalse(config.strictMode)
    }

    // MARK: - AC-API-010
    /// Setting `configuration.delimiter` to an explicit character disables auto-detection.
    func test_AC_API_010_explicitDelimiterDisablesAutoDetect() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ";", hasHeaderRow: false))
        // Input has more commas than semicolons, but semicolon is forced
        let doc = parser.parse("a;b,c;d\n1;2,3;4\n")
        XCTAssertEqual(doc.delimiter, ";")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b,c")
        XCTAssertEqual(doc.rows[0].fields[2].value, "d")
    }

    // MARK: - AC-API-011
    /// Setting `configuration.commentPrefix` to `nil` disables comment-line detection.
    func test_AC_API_011_nilCommentPrefixDisablesComments() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", commentPrefix: nil, hasHeaderRow: false))
        let doc = parser.parse("#not a comment\ndata\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "#not a comment")
    }

    // MARK: - AC-API-012
    /// The parser is reusable — calling `parse()` multiple times with different input returns independent results.
    func test_AC_API_012_parserIsReusable() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc1 = parser.parse("a,b\n")
        let doc2 = parser.parse("x,y,z\n1,2,3\n")
        XCTAssertEqual(doc1.rowCount, 1)
        XCTAssertEqual(doc1.rows[0].fields.count, 2)
        XCTAssertEqual(doc2.rowCount, 2)
        XCTAssertEqual(doc2.rows[0].fields.count, 3)
    }

    // MARK: - AC-API-013
    /// `parse(_: String)` and `parseStream(_: String)` are NOT throwing — all issues are reported via diagnostics.
    func test_AC_API_013_parseNeverThrows() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        // Provide malformed input: unterminated quote
        let doc = parser.parse("\"unterminated field")
        // Should not throw; errors go to diagnostics
        XCTAssertTrue(doc.diagnostics.hasErrors)
    }
}
