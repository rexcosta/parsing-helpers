import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfLexerACTests: XCTestCase {
    private func tokenize(_ source: String) -> [RtfToken] {
        var lexer = RtfLexer(source: source)
        return lexer.tokenize()
    }

    private func lexerDiagnostics(_ source: String) -> DiagnosticCollection {
        var lexer = RtfLexer(source: source)
        _ = lexer.tokenize()
        return lexer.diagnostics
    }

    func test_cumulativeOffsets() {
        let tokens = tokenize("{\\b A}")
        XCTAssertEqual(tokens[0].range.start.offset, 0)
        XCTAssertTrue(tokens[1].range.start.offset > tokens[0].range.start.offset)
        XCTAssertTrue(tokens[2].range.start.offset > tokens[1].range.start.offset)
        XCTAssertTrue(tokens[3].range.start.offset > tokens[2].range.start.offset)
    }

    func test_crlfCountsAsOneLine() {
        let tokens = tokenize("A\r\nB")
        XCTAssertEqual(tokens[0].range.start.line, 0)
        XCTAssertEqual(tokens[1].range.start.line, 0) // newline token starts on line 0
        XCTAssertEqual(tokens[2].range.start.line, 1)
    }

    func test_controlWordRangeSpan() {
        let source = "\\par "
        let tokens = tokenize(source)
        XCTAssertEqual(tokens[0].range.start.offset, 0)
        XCTAssertEqual(tokens[0].range.end.offset, 5) // \par + space = 5 chars
    }

    func test_groupTokenSingleCharRange() {
        let tokens = tokenize("{}")
        let openRange = tokens[0].range
        XCTAssertEqual(openRange.end.offset - openRange.start.offset, 1)
        let closeRange = tokens[1].range
        XCTAssertEqual(closeRange.end.offset - closeRange.start.offset, 1)
    }

    func test_textTokenRangeSpansContent() {
        let tokens = tokenize("{Hello World}")
        let textToken = tokens[1]
        XCTAssertEqual(textToken.range.end.offset - textToken.range.start.offset, 11)
    }

    func test_truncatedHexByteOnlyOneDigit() {
        let diagnostics = lexerDiagnostics("\\'a")
        assertDiagnostic(diagnostics, severity: .error, code: RtfDiagnosticCode.malformedHexByte.rawValue, messageContaining: "hex")
    }

    func test_malformedInputDoesNotBlockSubsequentTokens() {
        let tokens = tokenize("\\'GZ{\\b Hello}")
        let hasGroupOpen = tokens.contains { $0.kind == .groupOpen }
        let hasControlWord = tokens.contains { if case .controlWord("b", _) = $0.kind { return true }; return false }
        let hasText = tokens.contains { if case .text("Hello") = $0.kind { return true }; return false }
        XCTAssertTrue(hasGroupOpen, "GroupOpen should be lexed after malformed hex")
        XCTAssertTrue(hasControlWord, "Control word should be lexed after malformed hex")
        XCTAssertTrue(hasText, "Text should be lexed after malformed hex")
    }
}
