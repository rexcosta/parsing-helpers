import XCTest
import ParserCore

final class DiagnosticTests: XCTestCase {

    let testRange = SourceRange(
        start: SourcePosition(offset: 10, line: 1, column: 5),
        end: SourcePosition(offset: 15, line: 1, column: 10)
    )

    func test_DIA001_fields() {
        let diag = Diagnostic(severity: .error, message: "test", range: testRange, code: "E001")
        XCTAssertEqual(diag.severity, .error)
        XCTAssertEqual(diag.message, "test")
        XCTAssertEqual(diag.range, testRange)
        XCTAssertEqual(diag.code, "E001")
    }

    func test_DIA001_codeDefaultsToNil() {
        let diag = Diagnostic(severity: .error, message: "test", range: testRange)
        XCTAssertNil(diag.code)
    }

    func test_DIA002_equatable() {
        let a = Diagnostic(severity: .error, message: "test", range: testRange, code: "E001")
        let b = Diagnostic(severity: .error, message: "test", range: testRange, code: "E001")
        XCTAssertEqual(a, b)
    }

    func test_DIA003_descriptionWithoutCode() {
        let diag = Diagnostic(severity: .error, message: "Unexpected token", range: testRange)
        XCTAssertEqual(diag.description, "error: Unexpected token (at 2:6)")
    }

    func test_DIA003_descriptionWithCode() {
        let diag = Diagnostic(severity: .warning, message: "Trailing comma", range: testRange, code: "trailingComma")
        XCTAssertEqual(diag.description, "warning: Trailing comma (at 2:6) [trailingComma]")
    }

    func test_DIA004_errorConvenience() {
        let diag = Diagnostic.error("bad", at: testRange, code: "E001")
        XCTAssertEqual(diag.severity, .error)
        XCTAssertEqual(diag.message, "bad")
        XCTAssertEqual(diag.code, "E001")
    }

    func test_DIA004_warningConvenience() {
        let diag = Diagnostic.warning("meh", at: testRange)
        XCTAssertEqual(diag.severity, .warning)
        XCTAssertNil(diag.code)
    }

    func test_DIA004_infoConvenience() {
        let diag = Diagnostic.info("fyi", at: testRange, code: "I001")
        XCTAssertEqual(diag.severity, .info)
        XCTAssertEqual(diag.code, "I001")
    }

    func test_codableRoundTrip() throws {
        let diag = Diagnostic.error("test", at: testRange, code: "E001")
        let data = try JSONEncoder().encode(diag)
        let decoded = try JSONDecoder().decode(Diagnostic.self, from: data)
        XCTAssertEqual(diag, decoded)
    }
}
