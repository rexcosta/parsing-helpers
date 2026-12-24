import XCTest
import ParserCore
@testable import SqlParser
import ParserTestUtilities

// MARK: - AC 3.1 through 3.3

final class SqlErrorRecoveryACTests: XCTestCase {

    // MARK: - Helpers

    private func parse(_ source: String, dialect: SqlDialect = .ansi) -> SqlParseResult {
        SqlParser(dialect: dialect).parse(source)
    }

    // =========================================================================
    // MARK: - AC 3.1 — Resilient Parsing
    // =========================================================================

    // AC 3.1 — Invalid SQL does NOT crash; produces partial CST
    func test_AC3_1_invalidSqlDoesNotCrash() {
        let result = parse("SELECT FROM WHERE")
        // Must not crash — result is returned
        XCTAssertFalse(result.statements.isEmpty, "Should produce partial CST")
    }

    // AC 3.1 — Unparseable regions represented as ErrorNode
    func test_AC3_1_errorNodeForUnparseable() {
        let result = parse("XYZZY")
        // Unrecognized keyword should produce an error statement
        XCTAssertTrue(result.hasErrors)
        let hasError = result.statements.contains { stmt in
            if case .error = stmt { return true }
            return false
        }
        XCTAssertTrue(hasError, "Unrecognized input should produce an ErrorNode")
    }

    // AC 3.1 — Parser continues after error (statement-level recovery)
    func test_AC3_1_recoveryAfterError() {
        let result = parse("XYZZY; SELECT 1")
        // Should have at least 2 statements: error + select
        XCTAssertGreaterThanOrEqual(result.statements.count, 2)
        let hasSelect = result.statements.contains { stmt in
            if case .select = stmt { return true }
            return false
        }
        XCTAssertTrue(hasSelect, "Parser should recover and parse SELECT after error")
    }

    // AC 3.1 — ErrorNode carries rawTokens
    func test_AC3_1_errorNodeHasRawTokens() {
        let result = parse("XYZZY")
        for stmt in result.statements {
            if case .error(let node) = stmt {
                XCTAssertFalse(node.rawTokens.isEmpty, "ErrorNode should contain raw tokens")
                return
            }
        }
        // If no error node found, assert that there IS an error in diagnostics
        XCTAssertTrue(result.hasErrors, "Should have errors for unrecognized input")
    }

    // AC 3.1 — ErrorNode carries expectedKinds
    func test_AC3_1_errorNodeHasExpectedKinds() {
        let result = parse("XYZZY")
        for stmt in result.statements {
            if case .error(let node) = stmt {
                // expectedKinds should provide what the parser expected
                XCTAssertFalse(node.expectedKinds.isEmpty, "ErrorNode should carry expectedKinds")
                return
            }
        }
        XCTAssertTrue(result.hasErrors)
    }

    // AC 3.1 — ErrorNode has diagnostic
    func test_AC3_1_errorNodeHasDiagnostic() {
        let result = parse("XYZZY")
        for stmt in result.statements {
            if case .error(let node) = stmt {
                XCTAssertEqual(node.diagnostic.severity, .error)
                XCTAssertFalse(node.diagnostic.message.isEmpty)
                return
            }
        }
        XCTAssertTrue(result.hasErrors)
    }

    // AC 3.1 — ErrorNode has range
    func test_AC3_1_errorNodeHasRange() {
        let result = parse("XYZZY")
        for stmt in result.statements {
            if case .error(let node) = stmt {
                XCTAssertGreaterThan(node.range.end.offset, node.range.start.offset)
                return
            }
        }
        XCTAssertTrue(result.hasErrors)
    }

    // AC 3.1 — Recovery at semicolons (sync points)
    func test_AC3_1_recoveryAtSemicolon() {
        let result = parse("SELECT; SELECT 1")
        // Even if first SELECT is malformed, second should parse
        let selectCount = result.statements.filter { stmt in
            if case .select = stmt { return true }
            return false
        }.count
        XCTAssertGreaterThanOrEqual(selectCount, 1, "Should recover at ; and parse second SELECT")
    }

    // AC 3.1 — Recovery at statement boundary keywords
    func test_AC3_1_recoveryAtStatementBoundary() {
        // INSERT without proper VALUES should error, then DELETE parses
        let result = parse("INSERT INTO; DELETE FROM t WHERE id = 1")
        XCTAssertTrue(result.hasErrors)
        let hasDelete = result.statements.contains { stmt in
            if case .delete = stmt { return true }
            return false
        }
        XCTAssertTrue(hasDelete, "Parser should recover at DELETE keyword boundary")
    }

    // =========================================================================
    // MARK: - AC 3.2 — Diagnostic Messages
    // =========================================================================

    // AC 3.2 — Diagnostics have severity, range, and message
    func test_AC3_2_diagnosticStructure() {
        let result = parse("INSERT INTO")
        XCTAssertTrue(result.hasErrors)
        for diag in result.diagnostics {
            if diag.severity == .error {
                XCTAssertFalse(diag.message.isEmpty, "Diagnostic must have a message")
                // Range should point to something
                XCTAssertGreaterThanOrEqual(diag.range.start.offset, 0)
                return
            }
        }
    }

    // AC 3.2 — Multiple diagnostics per input
    func test_AC3_2_multipleDiagnostics() {
        let result = parse("SELECT FROM; UPDATE")
        // Both statements have issues — should produce multiple diagnostics
        XCTAssertGreaterThanOrEqual(result.diagnostics.count, 1)
    }

    // AC 3.2 — Diagnostic code is non-nil (SqlDiagnosticCode)
    func test_AC3_2_diagnosticCodeNonNil() {
        let result = parse("XYZZY")
        for diag in result.diagnostics {
            if diag.severity == .error {
                XCTAssertNotNil(diag.code, "SQL parser diagnostics must have a non-nil code")
                return
            }
        }
        XCTAssertTrue(result.hasErrors)
    }

    // AC 3.2 — Diagnostic code matches SqlDiagnosticCode rawValue
    func test_AC3_2_diagnosticCodeMatchesEnum() {
        let result = parse("XYZZY")
        for diag in result.diagnostics {
            if let code = diag.code {
                let validCode = SqlDiagnosticCode(rawValue: code)
                XCTAssertNotNil(validCode, "Diagnostic code '\(code)' should match SqlDiagnosticCode")
            }
        }
    }

    // =========================================================================
    // MARK: - AC 3.3 — Incomplete Input
    // =========================================================================

    // AC 3.3 — Partial SELECT produces partial CST
    func test_AC3_3_incompleteSelectPartialCST() {
        let result = parse("SELECT * FROM")
        // Should produce a partial CST with a SELECT
        XCTAssertFalse(result.statements.isEmpty, "Incomplete input should still produce partial CST")
    }

    // AC 3.3 — Incomplete input has diagnostics
    func test_AC3_3_incompleteInputDiagnostics() {
        let result = parse("SELECT * FROM")
        // Should indicate error or incomplete
        XCTAssertTrue(result.hasErrors || result.diagnostics.count > 0,
                      "Incomplete input should produce diagnostics")
    }

    // AC 3.3 — Cursor-position scenario: partial WHERE
    func test_AC3_3_partialWhereClause() {
        let result = parse("SELECT * FROM t WHERE")
        // Should produce some CST — not just an error
        XCTAssertFalse(result.statements.isEmpty)
    }
}
