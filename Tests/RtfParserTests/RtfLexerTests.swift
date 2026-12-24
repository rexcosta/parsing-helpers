import XCTest
import ParserCore
@testable import RtfParser

final class RtfLexerTests: XCTestCase {

    // MARK: - Token Construction

    func test_token_groupOpen() {
        let range = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 1, line: 0, column: 1)
        )
        let token = RtfToken(kind: .groupOpen, literal: "{", range: range)
        XCTAssertEqual(token.kind, .groupOpen)
        XCTAssertEqual(token.literal, "{")
        XCTAssertFalse(token.isEOF)
    }

    func test_token_eof() {
        let range = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        let token = RtfToken(kind: .eof, literal: "", range: range)
        XCTAssertTrue(token.isEOF)
    }

    func test_token_controlWord() {
        let range = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 4, line: 0, column: 4)
        )
        let token = RtfToken(kind: .controlWord("rtf", 1), literal: "\\rtf1", range: range)
        XCTAssertEqual(token.kind, .controlWord("rtf", 1))
        XCTAssertEqual(token.literal, "\\rtf1")
        XCTAssertFalse(token.isEOF)
    }

    // MARK: - Basic Lexing

    private func tokenize(_ source: String) -> [RtfToken] {
        var lexer = RtfLexer(source: source)
        return lexer.tokenize()
    }

    func test_lex_emptyInput() {
        let tokens = tokenize("")
        XCTAssertEqual(tokens.count, 1)
        XCTAssertTrue(tokens.last!.isEOF)
    }

    func test_lex_singleGroupOpen() {
        let tokens = tokenize("{")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .groupOpen)
        XCTAssertEqual(tokens[0].literal, "{")
        XCTAssertTrue(tokens[1].isEOF)
    }

    func test_lex_singleGroupClose() {
        let tokens = tokenize("}")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .groupClose)
        XCTAssertEqual(tokens[0].literal, "}")
    }

    func test_lex_nestedGroups() {
        let tokens = tokenize("{{}}")
        XCTAssertEqual(tokens.count, 5)
        XCTAssertEqual(tokens[0].kind, .groupOpen)
        XCTAssertEqual(tokens[1].kind, .groupOpen)
        XCTAssertEqual(tokens[2].kind, .groupClose)
        XCTAssertEqual(tokens[3].kind, .groupClose)
        XCTAssertTrue(tokens[4].isEOF)
    }

    func test_lex_plainText() {
        let tokens = tokenize("Hello World")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .text("Hello World"))
        XCTAssertEqual(tokens[0].literal, "Hello World")
    }

    func test_lex_textBetweenGroups() {
        let tokens = tokenize("{Hello}")
        XCTAssertEqual(tokens.count, 4)
        XCTAssertEqual(tokens[0].kind, .groupOpen)
        XCTAssertEqual(tokens[1].kind, .text("Hello"))
        XCTAssertEqual(tokens[2].kind, .groupClose)
    }

    func test_lex_newlines() {
        let tokens = tokenize("A\nB")
        XCTAssertEqual(tokens.count, 4)
        XCTAssertEqual(tokens[0].kind, .text("A"))
        XCTAssertEqual(tokens[1].kind, .newline)
        XCTAssertEqual(tokens[2].kind, .text("B"))
    }

    func test_lex_positionTracking() {
        let tokens = tokenize("{A}")
        XCTAssertEqual(tokens[0].range.start.offset, 0)
        XCTAssertEqual(tokens[0].range.start.column, 0)
        XCTAssertEqual(tokens[1].range.start.offset, 1)
        XCTAssertEqual(tokens[1].range.start.column, 1)
        XCTAssertEqual(tokens[2].range.start.offset, 2)
        XCTAssertEqual(tokens[2].range.start.column, 2)
    }

    // MARK: - Control Words

    func test_lex_controlWordNoParam() {
        let tokens = tokenize("\\par")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlWord("par", nil))
        XCTAssertEqual(tokens[0].literal, "\\par")
    }

    func test_lex_controlWordWithParam() {
        let tokens = tokenize("\\f2")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlWord("f", 2))
        XCTAssertEqual(tokens[0].literal, "\\f2")
    }

    func test_lex_controlWordNegativeParam() {
        let tokens = tokenize("\\li-720")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlWord("li", -720))
        XCTAssertEqual(tokens[0].literal, "\\li-720")
    }

    func test_lex_controlWordSpaceDelimiter() {
        let tokens = tokenize("\\b Hello")
        XCTAssertEqual(tokens.count, 3)
        XCTAssertEqual(tokens[0].kind, .controlWord("b", nil))
        XCTAssertEqual(tokens[0].literal, "\\b")
        XCTAssertEqual(tokens[1].kind, .text("Hello"))
    }

    func test_lex_controlWordParamSpaceDelimiter() {
        let tokens = tokenize("\\fs24 text")
        XCTAssertEqual(tokens.count, 3)
        XCTAssertEqual(tokens[0].kind, .controlWord("fs", 24))
        XCTAssertEqual(tokens[0].literal, "\\fs24")
        XCTAssertEqual(tokens[1].kind, .text("text"))
    }

    // MARK: - Control Symbols

    func test_lex_controlSymbolBackslash() {
        let tokens = tokenize("\\\\")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlSymbol("\\"))
        XCTAssertEqual(tokens[0].literal, "\\\\")
    }

    func test_lex_controlSymbolOpenBrace() {
        let tokens = tokenize("\\{")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlSymbol("{"))
        XCTAssertEqual(tokens[0].literal, "\\{")
    }

    func test_lex_controlSymbolCloseBrace() {
        let tokens = tokenize("\\}")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlSymbol("}"))
        XCTAssertEqual(tokens[0].literal, "\\}")
    }

    func test_lex_controlSymbolTilde() {
        let tokens = tokenize("\\~")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlSymbol("~"))
    }

    func test_lex_controlSymbolUnderscore() {
        let tokens = tokenize("\\_")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlSymbol("_"))
    }

    func test_lex_controlSymbolHyphen() {
        let tokens = tokenize("\\-")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlSymbol("-"))
    }

    // MARK: - Hex Bytes

    func test_lex_hexByte() {
        let tokens = tokenize("\\'41")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .hexByte(0x41))
        XCTAssertEqual(tokens[0].literal, "\\'41")
    }

    func test_lex_hexByteLowercase() {
        let tokens = tokenize("\\'e9")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .hexByte(0xE9))
    }

    func test_lex_malformedHexByte() {
        let tokens = tokenize("\\'GZ")
        XCTAssertTrue(tokens.contains { token in
            if case .text = token.kind { return true }
            return false
        })
    }

    // MARK: - Binary Data

    func test_lex_binaryData() {
        let tokens = tokenize("\\bin5")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .binaryData(5))
        XCTAssertEqual(tokens[0].literal, "\\bin5")
    }

    // MARK: - Asterisk Destination

    func test_lex_asteriskDestination() {
        let tokens = tokenize("\\*")
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .controlSymbol("*"))
    }

    // MARK: - Complex Sequences

    func test_lex_minimalRtfDocument() {
        let source = "{\\rtf1 Hello}"
        let tokens = tokenize(source)
        XCTAssertEqual(tokens[0].kind, .groupOpen)
        XCTAssertEqual(tokens[1].kind, .controlWord("rtf", 1))
        XCTAssertEqual(tokens[2].kind, .text("Hello"))
        XCTAssertEqual(tokens[3].kind, .groupClose)
        XCTAssertTrue(tokens[4].isEOF)
    }

    func test_lex_backslashAtEOF() {
        let tokens = tokenize("\\")
        XCTAssertTrue(tokens.last!.isEOF)
    }

    // MARK: - Multi-byte UTF-8

    func test_lex_multiByteLatin() {
        let tokens = tokenize("caf\u{00E9}")
        XCTAssertEqual(tokens[0].kind, .text("caf\u{00E9}"))
        XCTAssertEqual(tokens[0].literal, "caf\u{00E9}")
    }

    func test_lex_multiByteEmoji() {
        let tokens = tokenize("\u{1F600}")
        XCTAssertEqual(tokens[0].kind, .text("\u{1F600}"))
    }

    func test_lex_mixedASCIIAndMultiByte() {
        let tokens = tokenize("Hello\u{00E9}World")
        XCTAssertEqual(tokens[0].kind, .text("Hello\u{00E9}World"))
    }

    func test_lex_multiByteBeforeDelimiter() {
        let tokens = tokenize("\u{00E9}{")
        XCTAssertEqual(tokens.count, 3) // text, groupOpen, eof
        XCTAssertEqual(tokens[0].kind, .text("\u{00E9}"))
        XCTAssertEqual(tokens[1].kind, .groupOpen)
    }

    func test_lex_cjkCharacters() {
        let tokens = tokenize("\u{4E16}\u{754C}")
        XCTAssertEqual(tokens[0].kind, .text("\u{4E16}\u{754C}"))
    }
}
