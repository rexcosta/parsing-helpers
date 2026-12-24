import XCTest
import ParserCore
@testable import CsvParser

final class CsvParserTests: XCTestCase {

    // MARK: - API Tests

    func test_api_defaultInit() {
        let parser = CsvParser()
        XCTAssertNil(parser.configuration.delimiter)
        XCTAssertEqual(parser.configuration.quoteCharacter, "\"")
        XCTAssertEqual(parser.configuration.commentPrefix, "#")
        XCTAssertTrue(parser.configuration.hasHeaderRow)
        XCTAssertFalse(parser.configuration.trimWhitespace)
        XCTAssertFalse(parser.configuration.strictMode)
        XCTAssertEqual(parser.configuration.autoDetectSampleSize, 10)
        XCTAssertFalse(parser.configuration.skipBlankLines)
    }

    func test_api_customConfiguration() {
        let config = CsvConfiguration(
            delimiter: "\t",
            quoteCharacter: "'",
            commentPrefix: "//",
            hasHeaderRow: false,
            trimWhitespace: true,
            strictMode: true,
            autoDetectSampleSize: 5,
            skipBlankLines: true
        )
        let parser = CsvParser(configuration: config)
        XCTAssertEqual(parser.configuration.delimiter, "\t")
        XCTAssertEqual(parser.configuration.quoteCharacter, "'")
        XCTAssertEqual(parser.configuration.commentPrefix, "//")
        XCTAssertFalse(parser.configuration.hasHeaderRow)
        XCTAssertTrue(parser.configuration.trimWhitespace)
        XCTAssertTrue(parser.configuration.strictMode)
        XCTAssertEqual(parser.configuration.autoDetectSampleSize, 5)
        XCTAssertTrue(parser.configuration.skipBlankLines)
    }

    func test_api_parseReturnsDocument() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n1,2,3\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.delimiter, ",")
    }

    func test_api_parserIsReusable() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc1 = parser.parse("a,b\n")
        let doc2 = parser.parse("x,y,z\n")
        XCTAssertEqual(doc1.rowCount, 1)
        XCTAssertEqual(doc1.rows[0].fields.count, 2)
        XCTAssertEqual(doc2.rowCount, 1)
        XCTAssertEqual(doc2.rows[0].fields.count, 3)
    }

    func test_api_parseNeverThrows() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        // Unterminated quote - should not throw, just produce diagnostics
        let doc = parser.parse("\"unterminated")
        XCTAssertTrue(doc.diagnostics.hasErrors)
    }

    // MARK: - Record Separation Tests

    func test_recordSeparation_LF() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\nc,d\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "c")
    }

    func test_recordSeparation_CRLF() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\r\nc,d\r\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "c")
    }

    func test_recordSeparation_CR() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\rc,d\r")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "c")
    }

    func test_recordSeparation_mixed() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\nb\r\nc\r")
        XCTAssertEqual(doc.rowCount, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "b")
        XCTAssertEqual(doc.rows[2].fields[0].value, "c")
    }

    func test_recordSeparation_noTrailingNewline() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\nc,d")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[1].fields[1].value, "d")
    }

    func test_recordSeparation_trailingNewline() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\nc,d\n")
        XCTAssertEqual(doc.rowCount, 2)
    }

    func test_recordSeparation_blankLines() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\n\nb\n")
        // Blank line should produce an empty row
        XCTAssertEqual(doc.rowCount, 3)
        XCTAssertEqual(doc.rows[1].fields[0].value, "")
    }

    func test_recordSeparation_blankLinesSkipped() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false, skipBlankLines: true))
        let doc = parser.parse("a\n\nb\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "b")
    }

    // MARK: - Field Separation Tests

    func test_fieldSeparation_comma() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b")
        XCTAssertEqual(doc.rows[0].fields[2].value, "c")
    }

    func test_fieldSeparation_emptyFields() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse(",,\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
        XCTAssertEqual(doc.rows[0].fields[1].value, "")
        XCTAssertEqual(doc.rows[0].fields[2].value, "")
    }

    func test_fieldSeparation_adjacentDelimiters() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,,b\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[1].value, "")
    }

    func test_fieldSeparation_trailingDelimiter() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[2].value, "")
    }

    func test_fieldSeparation_leadingDelimiter() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse(",a,b\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
    }

    func test_fieldSeparation_singleField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("hello\n")
        XCTAssertEqual(doc.rows[0].fields.count, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
    }

    func test_fieldSeparation_whitespacePreserved() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse(" a , b \n")
        XCTAssertEqual(doc.rows[0].fields[0].value, " a ")
        XCTAssertEqual(doc.rows[0].fields[1].value, " b ")
    }

    func test_fieldSeparation_whitespaceTrimmingEnabled() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false, trimWhitespace: true))
        let doc = parser.parse(" a , b \n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[0].fields[1].value, "b")
    }

    func test_fieldSeparation_threeConsecutiveDelimiters() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse(",,,\n")
        XCTAssertEqual(doc.rows[0].fields.count, 4)
        for field in doc.rows[0].fields {
            XCTAssertEqual(field.value, "")
        }
    }

    // MARK: - Header Tests

    func test_headers_extraction() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("name,age,city\nAlice,30,NYC\n")
        XCTAssertEqual(doc.columnNames, ["name", "age", "city"])
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "Alice")
    }

    func test_headers_columnNameAccess() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("name,age,city\nAlice,30,NYC\n")
        let row = doc.rows[0]
        let nameField = row.field(named: "name", columnNames: doc.columnNames)
        XCTAssertEqual(nameField?.value, "Alice")
        let ageField = row.field(named: "age", columnNames: doc.columnNames)
        XCTAssertEqual(ageField?.value, "30")
    }

    func test_headers_noHeaderMode() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n1,2,3\n")
        XCTAssertNil(doc.columnNames)
        XCTAssertEqual(doc.rowCount, 2)
    }

    func test_headers_duplicateColumnNames() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("name,age,name\nAlice,30,Smith\n")
        XCTAssertEqual(doc.columnNames, ["name", "age", "name"])
        XCTAssertTrue(doc.diagnostics.hasWarnings)
        XCTAssertTrue(doc.diagnostics.warnings.contains { $0.code == CsvDiagnosticCode.duplicateColumnName.rawValue })
    }

    func test_headers_headerOnlyNoData() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("name,age,city\n")
        XCTAssertEqual(doc.columnNames, ["name", "age", "city"])
        XCTAssertEqual(doc.rowCount, 0)
        XCTAssertEqual(doc.columnCount, 3)
    }

    func test_headers_withTrimWhitespace() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", trimWhitespace: true))
        let doc = parser.parse(" name , age \nAlice,30\n")
        XCTAssertEqual(doc.columnNames, ["name", "age"])
    }

    // MARK: - Quoting Tests

    func test_quoting_basicQuotedField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"hello\",world\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
        XCTAssertFalse(doc.rows[0].fields[1].wasQuoted)
    }

    func test_quoting_embeddedDelimiter() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"a,b\",c\n")
        XCTAssertEqual(doc.rows[0].fields.count, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a,b")
    }

    func test_quoting_embeddedNewline() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\nline2\",b\n")
        XCTAssertEqual(doc.rows[0].fields.count, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\nline2")
    }

    func test_quoting_embeddedCRLF() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\r\nline2\",b\n")
        XCTAssertEqual(doc.rows[0].fields.count, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\r\nline2")
    }

    func test_quoting_embeddedCR() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\rline2\",b\n")
        XCTAssertEqual(doc.rows[0].fields.count, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\rline2")
    }

    func test_quoting_escapedQuotes() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"she said \"\"hi\"\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "she said \"hi\"")
    }

    func test_quoting_emptyQuotedField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    func test_quoting_quotedFieldWithOnlyEscapedQuotes() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"\"\"\"\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "\"")
    }

    func test_quoting_unterminatedQuotedField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"unterminated\n")
        XCTAssertTrue(doc.diagnostics.hasErrors)
        XCTAssertTrue(doc.diagnostics.errors.contains { $0.code == CsvDiagnosticCode.unterminatedQuotedField.rawValue })
        XCTAssertEqual(doc.rows[0].fields[0].wasQuoted, true)
    }

    func test_quoting_whitespaceBeforeQuote() {
        // AC-QUO-009: whitespace before opening quote is discarded
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("  \"hello\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    func test_quoting_whitespaceAfterQuote() {
        // AC-QUO-010: whitespace after closing quote produces warning
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"hello\"  ,b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.diagnostics.hasWarnings)
        XCTAssertTrue(doc.diagnostics.warnings.contains { $0.code == CsvDiagnosticCode.invalidCharacterAfterQuote.rawValue })
    }

    func test_quoting_unquotedFieldWithQuote() {
        // AC-QUO-011: quote in middle of unquoted field
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\"b,c\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "a\"b")
        XCTAssertTrue(doc.diagnostics.hasWarnings)
        XCTAssertTrue(doc.diagnostics.warnings.contains { $0.code == CsvDiagnosticCode.unquotedFieldContainsQuote.rawValue })
    }

    func test_quoting_customQuoteCharacter() {
        let config = CsvConfiguration(delimiter: ",", quoteCharacter: "'", commentPrefix: nil, hasHeaderRow: false)
        let parser = CsvParser(configuration: config)
        let doc = parser.parse("'hello',world\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    func test_quoting_multiLineQuotedField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\nline2\nline3\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\nline2\nline3")
        XCTAssertEqual(doc.rowCount, 1)
    }

    func test_quoting_quotedFieldWithOnlyWhitespace() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"  \t \",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "  \t ")
    }

    func test_quoting_mixedQuotedAndUnquoted() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"quoted\",unquoted,\"also quoted\"\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "quoted")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
        XCTAssertEqual(doc.rows[0].fields[1].value, "unquoted")
        XCTAssertFalse(doc.rows[0].fields[1].wasQuoted)
        XCTAssertEqual(doc.rows[0].fields[2].value, "also quoted")
        XCTAssertTrue(doc.rows[0].fields[2].wasQuoted)
    }

    func test_quoting_embeddedNewlineAndEscapedQuotes() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\nHe said \"\"hi\"\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\nHe said \"hi\"")
    }

    // MARK: - Auto-Detection Tests

    func test_autoDetect_comma() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n1,2,3\n4,5,6\n")
        XCTAssertEqual(doc.delimiter, ",")
    }

    func test_autoDetect_tab() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a\tb\tc\n1\t2\t3\n4\t5\t6\n")
        XCTAssertEqual(doc.delimiter, "\t")
    }

    func test_autoDetect_semicolon() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a;b;c\n1;2;3\n4;5;6\n")
        XCTAssertEqual(doc.delimiter, ";")
    }

    func test_autoDetect_pipe() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("a|b|c\n1|2|3\n4|5|6\n")
        XCTAssertEqual(doc.delimiter, "|")
    }

    func test_autoDetect_fallbackToComma() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("abc\ndef\n")
        XCTAssertEqual(doc.delimiter, ",")
    }

    func test_autoDetect_explicitOverride() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ";", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n1,2,3\n")
        XCTAssertEqual(doc.delimiter, ";")
        // Fields split by ; so a,b,c is one field
        XCTAssertEqual(doc.rows[0].fields.count, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a,b,c")
    }

    func test_autoDetect_ignoresInsideQuotes() {
        let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false))
        let doc = parser.parse("\"a;b;c\"\ta\n\"d;e;f\"\tb\n")
        XCTAssertEqual(doc.delimiter, "\t")
    }

    // MARK: - Comment Tests

    func test_comments_basicSkip() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("# comment\na,b\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    func test_comments_infoDiagnostic() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("# comment\na,b\n")
        let infos = doc.diagnostics.all.filter { $0.severity == .info }
        XCTAssertFalse(infos.isEmpty)
        XCTAssertTrue(infos.contains { $0.code == CsvDiagnosticCode.commentLineSkipped.rawValue })
    }

    func test_comments_insideQuotesPreserved() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"#not a comment\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "#not a comment")
    }

    func test_comments_disabledWithNilPrefix() {
        let config = CsvConfiguration(delimiter: ",", commentPrefix: nil, hasHeaderRow: false)
        let parser = CsvParser(configuration: config)
        let doc = parser.parse("#not_comment,b\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "#not_comment")
    }

    func test_comments_customPrefix() {
        let config = CsvConfiguration(delimiter: ",", commentPrefix: "//", hasHeaderRow: false)
        let parser = CsvParser(configuration: config)
        let doc = parser.parse("// comment\na,b\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    func test_comments_beforeHeader() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("# file header\nname,age\nAlice,30\n")
        XCTAssertEqual(doc.columnNames, ["name", "age"])
        XCTAssertEqual(doc.rowCount, 1)
    }

    func test_comments_betweenDataRows() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\n# middle comment\nc,d\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "c")
    }

    func test_comments_doNotCountAsRows() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\n# comment\nb\n")
        XCTAssertEqual(doc.rows[0].index, 0)
        XCTAssertEqual(doc.rows[1].index, 1)
    }

    func test_comments_insideMultilineQuotedField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"line1\n# not a comment\nline3\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "line1\n# not a comment\nline3")
    }

    // MARK: - Edge Cases Tests

    func test_edgeCase_emptyInput() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("")
        XCTAssertEqual(doc.rowCount, 0)
        XCTAssertEqual(doc.columnCount, 0)
    }

    func test_edgeCase_emptyInputWithHeader() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("")
        XCTAssertEqual(doc.rowCount, 0)
        XCTAssertEqual(doc.columnNames, [])
    }

    func test_edgeCase_singleLF() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
    }

    func test_edgeCase_singleCRLF() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\r\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
    }

    func test_edgeCase_singleField() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("hello")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "hello")
    }

    func test_edgeCase_unicode() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\u{1F600},\u{4E16}\u{754C},\u{0645}\u{0631}\u{062D}\u{0628}\u{0627}\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "\u{1F600}")
        XCTAssertEqual(doc.rows[0].fields[1].value, "\u{4E16}\u{754C}")
    }

    func test_edgeCase_wideRow() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let fields = (0..<100).map { "f\($0)" }
        let row = fields.joined(separator: ",")
        let doc = parser.parse(row)
        XCTAssertEqual(doc.rows[0].fields.count, 100)
    }

    func test_edgeCase_raggedRows_tooFew() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\nd,e\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertTrue(doc.diagnostics.hasWarnings)
        XCTAssertTrue(doc.diagnostics.warnings.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue })
    }

    func test_edgeCase_raggedRows_tooMany() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\nc,d,e\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertTrue(doc.diagnostics.hasWarnings)
    }

    func test_edgeCase_raggedRows_strictMode() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false, strictMode: true))
        let doc = parser.parse("a,b,c\nd,e\n")
        XCTAssertTrue(doc.diagnostics.hasErrors)
    }

    func test_edgeCase_emptyQuotedFieldAdjacentToDelimiters() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[1].value, "")
        XCTAssertTrue(doc.rows[0].fields[1].wasQuoted)
    }

    func test_edgeCase_allFieldsQuoted() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"a\",\"b\",\"c\"\n")
        XCTAssertEqual(doc.rows[0].fields.count, 3)
        for field in doc.rows[0].fields {
            XCTAssertTrue(field.wasQuoted)
        }
    }

    func test_edgeCase_noFieldsQuoted() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n")
        for field in doc.rows[0].fields {
            XCTAssertFalse(field.wasQuoted)
        }
    }

    func test_edgeCase_multipleTrailingNewlines() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\n\n\n")
        // "a\n" -> row "a", "\n" -> blank row, "\n" -> blank row
        XCTAssertEqual(doc.rowCount, 3)
    }

    func test_edgeCase_columnIndex() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n")
        XCTAssertEqual(doc.rows[0].fields[0].columnIndex, 0)
        XCTAssertEqual(doc.rows[0].fields[1].columnIndex, 1)
        XCTAssertEqual(doc.rows[0].fields[2].columnIndex, 2)
    }

    func test_edgeCase_sourceLineNumber() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\nb\nc\n")
        XCTAssertEqual(doc.rows[0].sourceLineNumber, 0)
        XCTAssertEqual(doc.rows[1].sourceLineNumber, 1)
        XCTAssertEqual(doc.rows[2].sourceLineNumber, 2)
    }

    func test_edgeCase_logicalRowIndex() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("header\n# comment\ndata1\ndata2\n")
        XCTAssertEqual(doc.rows[0].index, 0)
        XCTAssertEqual(doc.rows[1].index, 1)
    }

    func test_edgeCase_nullByte() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a\0b,c\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "a\0b")
    }

    func test_edgeCase_fieldWithOnlyWhitespace() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("   ,\t\t\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "   ")
        XCTAssertEqual(doc.rows[0].fields[1].value, "\t\t")
    }

    func test_edgeCase_fieldWithOnlyWhitespaceTrimmed() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false, trimWhitespace: true))
        let doc = parser.parse("   ,\t\t\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "")
        XCTAssertEqual(doc.rows[0].fields[1].value, "")
    }

    // MARK: - Streaming Tests

    func test_streaming_sameResultsAsParse() async {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let input = "a,b,c\n1,2,3\nx,y,z\n"
        let batchDoc = parser.parse(input)
        var streamRows: [CsvRow] = []
        for await row in parser.parseStream(input) {
            streamRows.append(row)
        }
        XCTAssertEqual(streamRows.count, batchDoc.rowCount)
        for (streamRow, batchRow) in zip(streamRows, batchDoc.rows) {
            XCTAssertEqual(streamRow.fields.map(\.value), batchRow.fields.map(\.value))
            XCTAssertEqual(streamRow.index, batchRow.index)
        }
    }

    func test_streaming_withHeaders() async {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let input = "name,age\nAlice,30\nBob,25\n"
        var streamRows: [CsvRow] = []
        for await row in parser.parseStream(input) {
            streamRows.append(row)
        }
        XCTAssertEqual(streamRows.count, 2)
        XCTAssertEqual(streamRows[0].fields[0].value, "Alice")
    }

    func test_streaming_yieldsEachRow() async {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        var count = 0
        for await _ in parser.parseStream("a\nb\nc\n") {
            count += 1
        }
        XCTAssertEqual(count, 3)
    }

    func test_streaming_emptyInput() async {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        var count = 0
        for await _ in parser.parseStream("") {
            count += 1
        }
        XCTAssertEqual(count, 0)
    }

    // MARK: - File Tests

    func test_file_parseFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent("test_csv_\(UUID().uuidString).csv")
        let content = "name,age\nAlice,30\nBob,25\n"
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = try parser.parseFile(at: fileURL)
        XCTAssertEqual(doc.columnNames, ["name", "age"])
        XCTAssertEqual(doc.rowCount, 2)
    }

    func test_file_missingFileThrows() {
        let parser = CsvParser()
        let fakeURL = URL(fileURLWithPath: "/nonexistent/path/file.csv")
        XCTAssertThrowsError(try parser.parseFile(at: fakeURL)) { error in
            if let csvError = error as? SourceFileError {
                if case .fileNotFound = csvError {
                    // expected
                } else {
                    XCTFail("Expected fileNotFound, got \(csvError)")
                }
            } else {
                XCTFail("Expected SourceFileError")
            }
        }
    }

    func test_file_bomStripped() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent("test_bom_\(UUID().uuidString).csv")
        // UTF-8 BOM + content
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append("name,age\nAlice,30\n".data(using: .utf8)!)
        try data.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = try parser.parseFile(at: fileURL)
        XCTAssertEqual(doc.columnNames?[0], "name")
        XCTAssertFalse(doc.columnNames![0].hasPrefix("\u{FEFF}"))
    }

    // MARK: - Configuration Edge Cases

    func test_config_delimiterEqualsQuote() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: "\"", quoteCharacter: "\"", hasHeaderRow: false))
        let doc = parser.parse("a,b\n")
        XCTAssertTrue(doc.diagnostics.hasErrors)
        XCTAssertEqual(doc.rowCount, 0)
    }

    func test_config_columnCount() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("a,b,c\n1,2,3\n")
        XCTAssertEqual(doc.columnCount, 3)
    }

    func test_config_columnCountNoHeader() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n1,2,3\n")
        XCTAssertEqual(doc.columnCount, 3)
    }

    // MARK: - Diagnostic Tests

    func test_diagnostics_multipleDiagnostics() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        // Two rows with unterminated quoted fields that hit EOF
        let doc = parser.parse("\"unterminated1\n\"unterminated2")
        // At minimum we expect diagnostics (warnings for chars after quote, or errors)
        XCTAssertFalse(doc.diagnostics.isEmpty)
    }

    func test_diagnostics_rowDiagnostics() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\nd,e\n")
        let raggedRow = doc.rows[1]
        XCTAssertFalse(raggedRow.diagnostics.isEmpty)
    }

    // MARK: - Complex / Integration Tests

    func test_integration_fullParse() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let input = """
        # File comment
        name,age,city
        Alice,30,NYC
        Bob,25,"San Francisco"
        Charlie,35,"New\nYork"

        """
        let doc = parser.parse(input)
        XCTAssertEqual(doc.columnNames, ["name", "age", "city"])
        XCTAssertEqual(doc.rowCount, 3)
        XCTAssertEqual(doc.rows[0].fields[0].value, "Alice")
        XCTAssertEqual(doc.rows[1].fields[2].value, "San Francisco")
        XCTAssertEqual(doc.rows[2].fields[2].value, "New\nYork")
    }

    func test_integration_mixedFeatures() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ";"))
        let input = "# header comment\nname;value\n\"a;b\";\"c\"\"d\"\nplain;text\n"
        let doc = parser.parse(input)
        XCTAssertEqual(doc.columnNames, ["name", "value"])
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a;b")
        XCTAssertEqual(doc.rows[0].fields[1].value, "c\"d")
    }

    func test_integration_autoDetectWithComments() {
        let parser = CsvParser(configuration: CsvConfiguration())
        let input = "# comment\nname\tage\nAlice\t30\nBob\t25\n"
        let doc = parser.parse(input)
        XCTAssertEqual(doc.delimiter, "\t")
        XCTAssertEqual(doc.columnNames, ["name", "age"])
        XCTAssertEqual(doc.rowCount, 2)
    }

    func test_integration_emptyDocumentWithDiagnostics() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ","))
        let doc = parser.parse("")
        XCTAssertTrue(doc.diagnostics.isEmpty)
        XCTAssertEqual(doc.rowCount, 0)
    }
}
