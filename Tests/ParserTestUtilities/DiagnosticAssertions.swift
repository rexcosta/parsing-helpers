import XCTest
import ParserCore

public func assertDiagnostic(
    _ diagnostics: DiagnosticCollection,
    severity: Severity,
    code: String,
    messageContaining substring: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let matching = diagnostics.all.filter { $0.severity == severity && $0.code == code }
    guard !matching.isEmpty else {
        XCTFail(
            "No diagnostic with severity \(severity) and code '\(code)' found. " +
            "All diagnostics: \(diagnostics.all.map(\.description))",
            file: file, line: line
        )
        return
    }
    let withMessage = matching.filter { $0.message.contains(substring) }
    if withMessage.isEmpty {
        XCTFail(
            "Diagnostic with code '\(code)' found but message does not contain '\(substring)'. " +
            "Messages: \(matching.map(\.message))",
            file: file, line: line
        )
    }
}

public func assertNoErrors(
    _ diagnostics: DiagnosticCollection,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    if diagnostics.hasErrors {
        XCTFail(
            "Expected no errors, but found: \(diagnostics.errors.map(\.description))",
            file: file, line: line
        )
    }
}
