import XCTest
import ParserCore
@testable import CsvParser

/// AC-CMT-001 through AC-CMT-008: Comment line acceptance criteria.
final class CsvCommentACTests: XCTestCase {

    // MARK: - AC-CMT-001
    /// A line starting with the comment prefix character (`#` by default) is skipped entirely.
    func test_AC_CMT_001_commentLineSkipped() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("# this is a comment\na,b\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-CMT-002
    /// The comment prefix character is configurable via `configuration.commentPrefix`.
    func test_AC_CMT_002_configurableCommentPrefix() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", commentPrefix: "//", hasHeaderRow: false))
        let doc = parser.parse("// this is a comment\na,b\n#notacomment\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
        XCTAssertEqual(doc.rows[1].fields[0].value, "#notacomment")
    }

    // MARK: - AC-CMT-003
    /// A comment character appearing inside a quoted field does not trigger comment-line behavior.
    func test_AC_CMT_003_commentInsideQuotedFieldPreserved() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"#not a comment\",b\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "#not a comment")
    }

    // MARK: - AC-CMT-004
    /// A line containing only the comment character (with optional trailing whitespace) is treated as a comment.
    func test_AC_CMT_004_commentCharacterOnlyLine() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("#   \na,b\n")
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-CMT-005
    /// Comment lines do not count toward the logical data row index.
    func test_AC_CMT_005_commentLinesDoNotCountAsDataRows() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b\n# comment\nc,d\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].index, 0)
        XCTAssertEqual(doc.rows[1].index, 1)
    }

    // MARK: - AC-CMT-006
    /// Comment lines can appear before the header row, between data rows, or after the last data row.
    func test_AC_CMT_006_commentsAtVariousPositions() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: true))
        let input = "# before header\nname,age\n# between rows\nAlice,30\n# after last\n"
        let doc = parser.parse(input)
        XCTAssertEqual(doc.columnNames, ["name", "age"])
        XCTAssertEqual(doc.rowCount, 1)
        XCTAssertEqual(doc.rows[0].fields[0].value, "Alice")
    }

    // MARK: - AC-CMT-007
    /// Skipped comment lines are recorded in diagnostics as info-severity entries.
    func test_AC_CMT_007_commentLinesRecordedAsDiagnostics() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("# comment line\na,b\n")
        let infoDiagnostics = doc.diagnostics.all.filter { $0.severity == .info }
        let commentDiag = infoDiagnostics.first {
            $0.code == CsvDiagnosticCode.commentLineSkipped.rawValue
        }
        XCTAssertNotNil(commentDiag, "Skipped comment lines should produce an info diagnostic")
    }

    // MARK: - AC-CMT-008
    /// When `configuration.commentPrefix` is `nil`, comment detection is disabled; all lines are parsed as data.
    func test_AC_CMT_008_nilCommentPrefixDisablesComments() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", commentPrefix: nil, hasHeaderRow: false))
        let doc = parser.parse("# this is data now\na,b\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "# this is data now")
    }
}
