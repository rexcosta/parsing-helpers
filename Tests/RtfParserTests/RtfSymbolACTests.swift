import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfSymbolACTests: XCTestCase {
    private let parser = RtfParser()

    private func firstRunText(_ source: String) -> String? {
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        guard let body = result.value?.body, let first = body.first, case .paragraph(let para) = first else { return nil }
        return para.runs.first?.text
    }

    // AC-SYM-001: \~ → non-breaking space
    func test_nonBreakingSpace() { XCTAssertEqual(firstRunText("{\\rtf1\\~}"), "\u{00A0}") }

    // AC-SYM-002: \_ → non-breaking hyphen
    func test_nonBreakingHyphen() { XCTAssertEqual(firstRunText("{\\rtf1\\_}"), "\u{2011}") }

    // AC-SYM-003: \- → soft hyphen
    func test_softHyphen() { XCTAssertEqual(firstRunText("{\\rtf1\\-}"), "\u{00AD}") }

    // AC-SYM-004: \{ → literal {
    func test_escapedOpenBrace() { XCTAssertEqual(firstRunText("{\\rtf1\\{}"), "{") }

    // AC-SYM-005: \} → literal }
    func test_escapedCloseBrace() { XCTAssertEqual(firstRunText("{\\rtf1\\}}"), "}") }

    // AC-SYM-006: \\ → literal backslash
    func test_escapedBackslash() { XCTAssertEqual(firstRunText("{\\rtf1\\\\}"), "\\") }

    // AC-SYM-007: \'xx hex byte in body decodes to character
    func test_hexByteInBody() {
        let result = parser.parse("{\\rtf1\\'41}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs.first?.text, "A") // 0x41 = 'A'
        } else { XCTFail("Expected paragraph") }
    }

    // AC-SYM-009: \uN → the character N; a number that stands for no character → U+FFFD
    func test_unicodeNumber() {
        XCTAssertEqual(firstRunText("{\\rtf1\\u233}"), "é")
        XCTAssertEqual(firstRunText("{\\rtf1\\u-3913}"), "\u{F0B7}") // above 32,767, so written as a negative number
        for number in ["-65537", "-32769", "1114112", "-9223372036854775808"] {
            XCTAssertEqual(firstRunText("{\\rtf1\\u\(number)}"), "\u{FFFD}", number)
        }
        XCTAssertEqual(parser.parse("{\\rtf1{\\info{\\title a\\u-65537 b}}}").value?.metadata?.title, "ab")
    }

    // AC-SYM-008: control symbols in non-body destinations are suppressed
    func test_controlSymbolSuppressedInNonBody() {
        let result = parser.parse("{\\rtf1{\\info{\\title Test\\~Doc}}Body}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            let bodyText = para.runs.map(\.text).joined()
            XCTAssertEqual(bodyText, "Body")
        } else { XCTFail("Expected paragraph") }
    }
}
