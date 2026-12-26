import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfDestinationACTests: XCTestCase {
    private let parser = RtfParser()

    func test_unknownDestinationSkippedWithDiagnostic() {
        let result = parser.parse("{\\rtf1{\\*\\xyzunknown Some content}Body}")
        assertDiagnostic(result.diagnostics, severity: .info, code: RtfDiagnosticCode.skippedUnknownDestination.rawValue, messageContaining: "unknown")
    }

    func test_destinationContentDoesNotLeak() {
        let result = parser.parse("{\\rtf1{\\*\\xyzunknown Hidden text}Visible}")
        if case .paragraph(let para) = result.value!.body.first {
            let bodyText = para.runs.map(\.text).joined()
            XCTAssertEqual(bodyText, "Visible")
            XCTAssertFalse(bodyText.contains("Hidden"))
        } else { XCTFail("Expected paragraph") }
    }

    func test_nestedSubGroupsInDestination() {
        let result = parser.parse("{\\rtf1{\\*\\xyzunknown {nested {deep}}}Body}")
        if case .paragraph(let para) = result.value!.body.first {
            let bodyText = para.runs.map(\.text).joined()
            XCTAssertEqual(bodyText, "Body")
        } else { XCTFail("Expected paragraph") }
    }

    // AC-DST-012: the group around a destination that is left out ends with its own brace
    func test_groupAroundASkippedDestination() {
        for skipped in ["{\\*\\xyzunknown x}", "{\\*\\xyzunknown {x}}", "{\\annotation x}"] {
            let result = parser.parse("{\\rtf1 {\\b a\(skipped)}b}")
            assertNoErrors(result.diagnostics)
            if case .paragraph(let para) = result.value!.body.first {
                XCTAssertEqual(para.runs.map(\.text), ["a", "b"], skipped)
                XCTAssertEqual(para.runs.map(\.format.bold), [true, false], skipped)
            } else { XCTFail("Expected paragraph") }
        }
        assertNoErrors(parser.parse("{\\rtf1 a{\\*\\xyzunknown x}}").diagnostics)
    }
}
