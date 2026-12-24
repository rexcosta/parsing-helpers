import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfDiagnosticACTests: XCTestCase {
    private let parser = RtfParser()

    private func diagnosticsFrom(_ source: String) -> [Diagnostic] {
        Array(parser.parse(source).diagnostics)
    }

    func test_allDiagnosticsHaveCode() {
        let sources = ["{\\rtf1}}", "{\\rtf1{", "{\\rtf1\\'GZ}"]
        for source in sources {
            for diag in diagnosticsFrom(source) {
                XCTAssertNotNil(diag.code, "Diagnostic missing code: \(diag.message)")
                if let code = diag.code {
                    XCTAssertFalse(code.isEmpty, "Diagnostic has empty code: \(diag.message)")
                }
            }
        }
    }

    func test_allDiagnosticsHaveValidRange() {
        let sources = ["{\\rtf1}}", "{\\rtf1{", "{\\rtf1\\'GZ}"]
        for source in sources {
            for diag in diagnosticsFrom(source) {
                XCTAssertTrue(diag.range.start.offset <= diag.range.end.offset,
                    "Invalid range for '\(diag.message)': start \(diag.range.start.offset) > end \(diag.range.end.offset)")
            }
        }
    }

    func test_allDiagnosticsHaveMessage() {
        let sources = ["{\\rtf1}}", "{\\rtf1{", "{\\rtf1\\'GZ}"]
        for source in sources {
            for diag in diagnosticsFrom(source) {
                XCTAssertFalse(diag.message.isEmpty, "Empty message with code: \(diag.code ?? "nil")")
            }
        }
    }
}
