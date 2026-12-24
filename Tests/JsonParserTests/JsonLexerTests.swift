import XCTest
@testable import JsonParser
import ParserCore
import ParserTestUtilities

final class JsonLexerTests: XCTestCase {

    // MARK: - Helper

    private func tokenize(_ source: String) -> (tokens: [JsonToken], diagnostics: DiagnosticCollection) {
        var lexer = JsonLexer(source)
        let tokens = lexer.tokenize()
        return (tokens, lexer.diagnostics)
    }

    // MARK: - L-01: Structural Tokens

    func test_L01_structuralTokens() {
        let (tokens, diagnostics) = tokenize("{ } [ ] : ,")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens.count, 7) // 6 structural + EOF
        XCTAssertEqual(tokens[0].kind, .leftBrace)
        XCTAssertEqual(tokens[0].literal, "{")
        XCTAssertEqual(tokens[1].kind, .rightBrace)
        XCTAssertEqual(tokens[1].literal, "}")
        XCTAssertEqual(tokens[2].kind, .leftBracket)
        XCTAssertEqual(tokens[2].literal, "[")
        XCTAssertEqual(tokens[3].kind, .rightBracket)
        XCTAssertEqual(tokens[3].literal, "]")
        XCTAssertEqual(tokens[4].kind, .colon)
        XCTAssertEqual(tokens[4].literal, ":")
        XCTAssertEqual(tokens[5].kind, .comma)
        XCTAssertEqual(tokens[5].literal, ",")
        assertLastTokenIsEOF(tokens)
    }

    // MARK: - L-02: Structural Token Positions

    func test_L02_structuralTokenPositions() {
        let (tokens, _) = tokenize("{ } [ ] : ,")
        // {  at offset 0, col 0
        assertRange(tokens[0].range, startOffset: 0, endOffset: 1, startLine: 0, startColumn: 0)
        // }  at offset 2, col 2
        assertRange(tokens[1].range, startOffset: 2, endOffset: 3, startLine: 0, startColumn: 2)
        // [  at offset 4, col 4
        assertRange(tokens[2].range, startOffset: 4, endOffset: 5, startLine: 0, startColumn: 4)
        // ]  at offset 6, col 6
        assertRange(tokens[3].range, startOffset: 6, endOffset: 7, startLine: 0, startColumn: 6)
        // :  at offset 8, col 8
        assertRange(tokens[4].range, startOffset: 8, endOffset: 9, startLine: 0, startColumn: 8)
        // ,  at offset 10, col 10
        assertRange(tokens[5].range, startOffset: 10, endOffset: 11, startLine: 0, startColumn: 10)
    }

    // MARK: - L-03: Simple String

    func test_L03_simpleString() {
        let (tokens, diagnostics) = tokenize("\"hello world\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].literal, "\"hello world\"")
        XCTAssertEqual(tokens[0].stringValue, "hello world")
    }

    // MARK: - L-04: Empty String

    func test_L04_emptyString() {
        let (tokens, diagnostics) = tokenize("\"\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "")
        XCTAssertEqual(tokens[0].literal, "\"\"")
    }

    // MARK: - L-05: Common Escape Sequences

    func test_L05_commonEscapeSequences() {
        let (tokens, diagnostics) = tokenize("\"a\\nb\\tc\\\\d\\\"e\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "a\nb\tc\\d\"e")
    }

    // MARK: - L-06: All Eight Escape Sequences

    func test_L06_allEightEscapeSequences() {
        let (tokens, diagnostics) = tokenize("\"\\b\\f\\n\\r\\t\\\\\\/\\\"\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        let expected = "\u{08}\u{0C}\n\r\t\\/"  + "\""
        XCTAssertEqual(tokens[0].stringValue, expected)
    }

    // MARK: - L-07: Basic Unicode Escape

    func test_L07_basicUnicodeEscape() {
        let (tokens, diagnostics) = tokenize("\"\\u0041\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "A")
    }

    // MARK: - L-08: Surrogate Pair

    func test_L08_surrogatePair() {
        let (tokens, diagnostics) = tokenize("\"\\uD83D\\uDE00\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "\u{1F600}")
    }

    // MARK: - L-09: Non-ASCII Unicode Escape

    func test_L09_nonAsciiUnicodeEscape() {
        let (tokens, diagnostics) = tokenize("\"\\u00E9\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "\u{00E9}")
    }

    // MARK: - L-10: Integer

    func test_L10_integer() {
        let (tokens, diagnostics) = tokenize("42")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "42")
    }

    // MARK: - L-11: Negative Integer

    func test_L11_negativeInteger() {
        let (tokens, diagnostics) = tokenize("-42")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "-42")
    }

    // MARK: - L-12: Decimal Number

    func test_L12_decimalNumber() {
        let (tokens, diagnostics) = tokenize("3.14")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "3.14")
    }

    // MARK: - L-13: Number with Exponent

    func test_L13_numberWithExponent() {
        let (tokens, diagnostics) = tokenize("-3.14e2")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "-3.14e2")
    }

    // MARK: - L-14: Explicit Positive Exponent

    func test_L14_explicitPositiveExponent() {
        let (tokens, diagnostics) = tokenize("1.5E+10")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "1.5E+10")
    }

    // MARK: - L-15: Zero

    func test_L15_zero() {
        let (tokens, diagnostics) = tokenize("0")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "0")
    }

    // MARK: - L-16: Negative Zero

    func test_L16_negativeZero() {
        let (tokens, diagnostics) = tokenize("-0")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "-0")
    }

    // MARK: - L-17: Keywords

    func test_L17_keywords() {
        let (tokens, diagnostics) = tokenize("true false null")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens.count, 4) // 3 keywords + EOF
        XCTAssertEqual(tokens[0].kind, .boolTrue)
        XCTAssertEqual(tokens[0].literal, "true")
        XCTAssertEqual(tokens[1].kind, .boolFalse)
        XCTAssertEqual(tokens[1].literal, "false")
        XCTAssertEqual(tokens[2].kind, .null)
        XCTAssertEqual(tokens[2].literal, "null")
    }

    // MARK: - L-18: Multiline Tracking

    func test_L18_multilineTracking() {
        let source = "{\n  \"key\"\n}"
        let (tokens, _) = tokenize(source)
        // { at line 0, col 0
        assertRange(tokens[0].range, startOffset: 0, endOffset: 1, startLine: 0, startColumn: 0)
        // "key" at line 1, col 2
        assertRange(tokens[1].range, startOffset: 4, endOffset: 9, startLine: 1, startColumn: 2)
        // } at line 2, col 0
        assertRange(tokens[2].range, startOffset: 10, endOffset: 11, startLine: 2, startColumn: 0)
    }

    // MARK: - L-19: Byte Offsets

    func test_L19_byteOffsets() {
        let (tokens, _) = tokenize("[1, 2]")
        // [ at offset 0
        XCTAssertEqual(tokens[0].range.start.offset, 0)
        XCTAssertEqual(tokens[0].range.end.offset, 1)
        // 1 at offset 1
        XCTAssertEqual(tokens[1].range.start.offset, 1)
        XCTAssertEqual(tokens[1].range.end.offset, 2)
        // , at offset 2
        XCTAssertEqual(tokens[2].range.start.offset, 2)
        XCTAssertEqual(tokens[2].range.end.offset, 3)
        // 2 at offset 4
        XCTAssertEqual(tokens[3].range.start.offset, 4)
        XCTAssertEqual(tokens[3].range.end.offset, 5)
        // ] at offset 5
        XCTAssertEqual(tokens[4].range.start.offset, 5)
        XCTAssertEqual(tokens[4].range.end.offset, 6)
    }

    // MARK: - L-20: Escaped Null

    func test_L20_escapedNull() {
        let (tokens, diagnostics) = tokenize("\"\\u0000\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "\u{0000}")
        XCTAssertEqual(tokens[0].stringValue?.unicodeScalars.first, Unicode.Scalar(0))
    }

    // MARK: - LE-01: Empty Input

    func test_LE01_emptyInput() {
        let (tokens, diagnostics) = tokenize("")
        XCTAssertEqual(tokens.count, 1)
        assertLastTokenIsEOF(tokens)
        assertNoErrors(diagnostics)
    }

    // MARK: - LE-02: Whitespace Only

    func test_LE02_whitespaceOnly() {
        let (tokens, diagnostics) = tokenize("   \t  \n  \r  \r\n  ")
        XCTAssertEqual(tokens.count, 1)
        assertLastTokenIsEOF(tokens)
        assertNoErrors(diagnostics)
    }

    // MARK: - LE-03: Consecutive Structurals

    func test_LE03_consecutiveStructurals() {
        let (tokens, diagnostics) = tokenize("{}[]")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens.count, 5) // 4 tokens + EOF
        XCTAssertEqual(tokens[0].kind, .leftBrace)
        XCTAssertEqual(tokens[1].kind, .rightBrace)
        XCTAssertEqual(tokens[2].kind, .leftBracket)
        XCTAssertEqual(tokens[3].kind, .rightBracket)
    }

    // MARK: - LE-04: CRLF

    func test_LE04_crlf() {
        let source = "{\r\n}"
        let (tokens, _) = tokenize(source)
        // { at line 0
        XCTAssertEqual(tokens[0].range.start.line, 0)
        // } at line 1
        XCTAssertEqual(tokens[1].range.start.line, 1)
        XCTAssertEqual(tokens[1].range.start.column, 0)
    }

    // MARK: - LE-05: Multiple Strings

    func test_LE05_multipleStrings() {
        let (tokens, diagnostics) = tokenize("\"hello\" \"world\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens.count, 3) // 2 strings + EOF
        XCTAssertEqual(tokens[0].stringValue, "hello")
        XCTAssertEqual(tokens[1].stringValue, "world")
    }

    // MARK: - LE-06: Multiple Numbers

    func test_LE06_multipleNumbers() {
        let (tokens, diagnostics) = tokenize("42 -3 3.14 1e10")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens.count, 5) // 4 numbers + EOF
        XCTAssertEqual(tokens[0].literal, "42")
        XCTAssertEqual(tokens[1].literal, "-3")
        XCTAssertEqual(tokens[2].literal, "3.14")
        XCTAssertEqual(tokens[3].literal, "1e10")
        for i in 0..<4 {
            XCTAssertEqual(tokens[i].kind, .number)
        }
    }

    // MARK: - LE-07: Escape-Only String

    func test_LE07_escapeOnlyString() {
        let (tokens, diagnostics) = tokenize("\"\\n\\t\\r\"")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "\n\t\r")
    }

    // MARK: - LE-08: Large Integer

    func test_LE08_largeInteger() {
        let (tokens, diagnostics) = tokenize("9007199254740993")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "9007199254740993")
    }

    // MARK: - LE-09: Zero Point Zero

    func test_LE09_zeroPointZero() {
        let (tokens, diagnostics) = tokenize("0.0")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "0.0")
    }

    // MARK: - LE-10: Negative Exponent

    func test_LE10_negativeExponent() {
        let (tokens, diagnostics) = tokenize("1e-10")
        assertNoErrors(diagnostics)
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "1e-10")
    }

    // MARK: - LR-01: Unterminated String

    func test_LR01_unterminatedString() {
        let (tokens, diagnostics) = tokenize("\"hello")
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "hello")
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.unterminatedString.rawValue, messageContaining: "Unterminated")
    }

    // MARK: - LR-02: Invalid Escape

    func test_LR02_invalidEscape() {
        let (tokens, diagnostics) = tokenize("\"a\\xb\"")
        XCTAssertEqual(tokens[0].kind, .string)
        // \x -> x literally (without backslash)
        XCTAssertEqual(tokens[0].stringValue, "axb")
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.invalidEscapeSequence.rawValue, messageContaining: "Invalid escape")
    }

    // MARK: - LR-03: Leading Zeros

    func test_LR03_leadingZeros() {
        let (tokens, diagnostics) = tokenize("007")
        XCTAssertEqual(tokens[0].kind, .number)
        XCTAssertEqual(tokens[0].literal, "007")
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.leadingZeros.rawValue, messageContaining: "Leading zeros")
    }

    // MARK: - LR-04: Unexpected Character

    func test_LR04_unexpectedCharacter() {
        let (tokens, diagnostics) = tokenize("@")
        XCTAssertEqual(tokens[0].kind, .unknown)
        XCTAssertEqual(tokens[0].literal, "@")
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.unexpectedCharacter.rawValue, messageContaining: "Unexpected character")
    }

    // MARK: - LR-05: Multiple Unknown Characters

    func test_LR05_multipleUnknownCharacters() {
        let (tokens, diagnostics) = tokenize("@#$")
        // Each unknown char should get its own token
        XCTAssertEqual(tokens.count, 4) // 3 unknown + EOF
        XCTAssertEqual(tokens[0].kind, .unknown)
        XCTAssertEqual(tokens[1].kind, .unknown)
        XCTAssertEqual(tokens[2].kind, .unknown)
        XCTAssertEqual(diagnostics.errors.count, 3)
    }

    // MARK: - LR-06: Incomplete Keyword

    func test_LR06_incompleteKeyword() {
        let (tokens, diagnostics) = tokenize("tru")
        XCTAssertEqual(tokens[0].kind, .unknown)
        XCTAssertEqual(tokens[0].literal, "tru")
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.invalidLiteral.rawValue, messageContaining: "Invalid literal")
    }

    // MARK: - LR-07: Lone Surrogate

    func test_LR07_loneSurrogate() {
        let (tokens, diagnostics) = tokenize("\"\\uD800\"")
        XCTAssertEqual(tokens[0].kind, .string)
        XCTAssertEqual(tokens[0].stringValue, "\u{FFFD}")
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.loneSurrogate.rawValue, messageContaining: "surrogate")
    }

    // MARK: - LR-08: Invalid Unicode Escape

    func test_LR08_invalidUnicodeEscape() {
        let (tokens, diagnostics) = tokenize("\"\\uZZZZ\"")
        XCTAssertEqual(tokens[0].kind, .string)
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.invalidEscapeSequence.rawValue, messageContaining: "Unicode escape")
    }

    // MARK: - LR-09: Trailing Dot

    func test_LR09_trailingDot() {
        let (tokens, diagnostics) = tokenize("3.")
        XCTAssertEqual(tokens[0].kind, .number)
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.trailingDot.rawValue, messageContaining: "decimal point")
    }

    // MARK: - LR-10: Empty Exponent

    func test_LR10_emptyExponent() {
        let (tokens, diagnostics) = tokenize("3e")
        XCTAssertEqual(tokens[0].kind, .number)
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.emptyExponent.rawValue, messageContaining: "exponent")
    }

    // MARK: - LR-11: Lone Minus

    func test_LR11_loneMinus() {
        let (tokens, diagnostics) = tokenize("- ")
        XCTAssertEqual(tokens[0].kind, .number)
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.loneMinus.rawValue, messageContaining: "minus")
    }

    // MARK: - LR-12: Exactly 2 Diagnostics for @#

    func test_LR12_exactlyTwoDiagnostics() {
        let (tokens, diagnostics) = tokenize("@#")
        XCTAssertEqual(diagnostics.errors.count, 2, "Expected exactly 2 error diagnostics")
        XCTAssertEqual(tokens.count, 3) // 2 unknown + EOF
        for diag in diagnostics.errors {
            XCTAssertEqual(diag.code, JsonDiagnosticCode.unexpectedCharacter.rawValue)
        }
    }

    // MARK: - LR-13: Control Character in String

    func test_LR13_controlCharacterInString() {
        // Tab (0x09) raw in string - but tab should be escaped in JSON
        // Use a raw control character < 0x20 that isn't \t\n\r
        let source = "\"hello\u{01}world\""
        let (tokens, diagnostics) = tokenize(source)
        XCTAssertEqual(tokens[0].kind, .string)
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.unescapedControlCharacter.rawValue, messageContaining: "Control character")
    }

    // MARK: - LR-14: Leading Plus Sign

    func test_LR14_leadingPlusSign() {
        let (tokens, diagnostics) = tokenize("+42")
        XCTAssertEqual(tokens[0].kind, .unknown)
        assertDiagnostic(diagnostics, severity: .error, code: JsonDiagnosticCode.leadingPlusSign.rawValue, messageContaining: "Leading plus sign not permitted in JSON numbers")
    }

    // MARK: - LR-15: NaN, Infinity, -Infinity

    func test_LR15_nanInfinityNegativeInfinity() {
        // NaN
        let (nanTokens, nanDiag) = tokenize("NaN")
        XCTAssertEqual(nanTokens[0].kind, .unknown)
        assertDiagnostic(nanDiag, severity: .error, code: JsonDiagnosticCode.invalidLiteral.rawValue, messageContaining: "Invalid literal")

        // Infinity
        let (infTokens, infDiag) = tokenize("Infinity")
        XCTAssertEqual(infTokens[0].kind, .unknown)
        assertDiagnostic(infDiag, severity: .error, code: JsonDiagnosticCode.invalidLiteral.rawValue, messageContaining: "Invalid literal")

        // -Infinity
        let (negInfTokens, negInfDiag) = tokenize("-Infinity")
        XCTAssertEqual(negInfTokens[0].kind, .unknown)
        assertDiagnostic(negInfDiag, severity: .error, code: JsonDiagnosticCode.invalidLiteral.rawValue, messageContaining: "Invalid literal")
    }
}
