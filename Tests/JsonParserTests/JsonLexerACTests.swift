import XCTest
@testable import JsonParser
import ParserCore
import ParserTestUtilities

// MARK: - AC-traced lexer tests
// Covers: L-01..L-20 (20), LE-01..LE-10 (10), LR-01..LR-15 (15) = 45 tests

final class JsonLexerACTests: XCTestCase {

  // MARK: - Helper

  private func tokenize(_ source: String) -> (tokens: [JsonToken], diagnostics: DiagnosticCollection) {
    var lexer = JsonLexer(source)
    let tokens = lexer.tokenize()
    return (tokens, lexer.diagnostics)
  }

  // ============================================================
  // MARK: - L-01..L-20: Lexer Token Recognition
  // ============================================================

  // MARK: L-01 — Structural tokens recognised with correct kinds, EOF appended, no diagnostics

  func test_L01_structuralTokenKinds() {
    let (tokens, diagnostics) = tokenize("{ } [ ] : ,")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens.count, 7, "6 structural + EOF")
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
    XCTAssertTrue(diagnostics.isEmpty)
  }

  // MARK: L-02 — Structural token positions (0-based line/column)

  func test_L02_structuralTokenPositions() {
    let (tokens, _) = tokenize("{ } [ ] : ,")
    // {  offset 0, col 0
    assertRange(tokens[0].range, startOffset: 0, endOffset: 1, startLine: 0, startColumn: 0)
    // }  offset 2, col 2
    assertRange(tokens[1].range, startOffset: 2, endOffset: 3, startLine: 0, startColumn: 2)
    // [  offset 4, col 4
    assertRange(tokens[2].range, startOffset: 4, endOffset: 5, startLine: 0, startColumn: 4)
    // ]  offset 6, col 6
    assertRange(tokens[3].range, startOffset: 6, endOffset: 7, startLine: 0, startColumn: 6)
    // :  offset 8, col 8
    assertRange(tokens[4].range, startOffset: 8, endOffset: 9, startLine: 0, startColumn: 8)
    // ,  offset 10, col 10
    assertRange(tokens[5].range, startOffset: 10, endOffset: 11, startLine: 0, startColumn: 10)
  }

  // MARK: L-03 — Simple string token

  func test_L03_simpleString() {
    let (tokens, diagnostics) = tokenize(#""hello world""#)
    assertNoErrors(diagnostics)
    let strTok = tokens[0]
    XCTAssertEqual(strTok.kind, .string)
    XCTAssertEqual(strTok.stringValue, "hello world")
    XCTAssertEqual(strTok.literal, "\"hello world\"")
  }

  // MARK: L-04 — Empty string token

  func test_L04_emptyString() {
    let (tokens, diagnostics) = tokenize(#""""#)
    assertNoErrors(diagnostics)
    let strTok = tokens[0]
    XCTAssertEqual(strTok.kind, .string)
    XCTAssertEqual(strTok.stringValue, "")
  }

  // MARK: L-05 — Common escape sequences

  func test_L05_commonEscapeSequences() {
    let input = "\"\\n\\t\\\\\\\"\"" // JSON string: "\n\t\\\""
    let (tokens, diagnostics) = tokenize(input)
    assertNoErrors(diagnostics)
    let sv = tokens[0].stringValue!
    XCTAssertTrue(sv.contains("\n"))
    XCTAssertTrue(sv.contains("\t"))
    XCTAssertTrue(sv.contains("\\"))
    XCTAssertTrue(sv.contains("\""))
  }

  // MARK: L-06 — All eight JSON escape sequences

  func test_L06_allEightEscapeSequences() {
    // \b \f \n \r \t \\ \/ \"
    let input = "\"\\b\\f\\n\\r\\t\\\\\\/\\\"\""
    let (tokens, diagnostics) = tokenize(input)
    assertNoErrors(diagnostics)
    let sv = tokens[0].stringValue!
    let expected = "\u{08}\u{0C}\n\r\t\\/" + "\""
    XCTAssertEqual(sv, expected)
  }

  // MARK: L-07 — Unicode escape \u0041 -> A

  func test_L07_unicodeEscapeBasic() {
    let (tokens, diagnostics) = tokenize(#""\u0041""#)
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].stringValue, "A")
  }

  // MARK: L-08 — Surrogate pair \uD83D\uDE00 -> grinning face

  func test_L08_surrogatePair() {
    let (tokens, diagnostics) = tokenize(#""\uD83D\uDE00""#)
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].stringValue, "\u{1F600}")
  }

  // MARK: L-09 — Unicode escape \u00E9 -> e with acute

  func test_L09_unicodeEscapeNonASCII() {
    let (tokens, diagnostics) = tokenize(#""\u00E9""#)
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].stringValue, "\u{00E9}")
  }

  // MARK: L-10 — Integer number

  func test_L10_integer() {
    let (tokens, diagnostics) = tokenize("42")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "42")
  }

  // MARK: L-11 — Negative integer

  func test_L11_negativeInteger() {
    let (tokens, diagnostics) = tokenize("-42")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "-42")
  }

  // MARK: L-12 — Decimal number

  func test_L12_decimalNumber() {
    let (tokens, diagnostics) = tokenize("3.14")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "3.14")
  }

  // MARK: L-13 — Number with exponent

  func test_L13_numberWithExponent() {
    let (tokens, diagnostics) = tokenize("-3.14e2")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "-3.14e2")
  }

  // MARK: L-14 — Positive exponent sign

  func test_L14_positiveExponentSign() {
    let (tokens, diagnostics) = tokenize("1.5E+10")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "1.5E+10")
  }

  // MARK: L-15 — Zero

  func test_L15_zero() {
    let (tokens, diagnostics) = tokenize("0")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "0")
  }

  // MARK: L-16 — Negative zero

  func test_L16_negativeZero() {
    let (tokens, diagnostics) = tokenize("-0")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "-0")
  }

  // MARK: L-17 — Keywords true, false, null

  func test_L17_keywords() {
    let (tokens, diagnostics) = tokenize("true false null")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .boolTrue)
    XCTAssertEqual(tokens[1].kind, .boolFalse)
    XCTAssertEqual(tokens[2].kind, .null)
  }

  // MARK: L-18 — Multiline line/column tracking

  func test_L18_multilineTracking() {
    let input = "{\n  \"a\"\n}"
    let (tokens, _) = tokenize(input)
    // { at line 0, col 0
    XCTAssertEqual(tokens[0].range.start.line, 0)
    XCTAssertEqual(tokens[0].range.start.column, 0)
    // "a" at line 1, col 2
    XCTAssertEqual(tokens[1].range.start.line, 1)
    XCTAssertEqual(tokens[1].range.start.column, 2)
    // } at line 2, col 0
    XCTAssertEqual(tokens[2].range.start.line, 2)
    XCTAssertEqual(tokens[2].range.start.column, 0)
  }

  // MARK: L-19 — Byte offsets tracked correctly

  func test_L19_byteOffsets() {
    let input = #"{"a":1}"#
    let (tokens, _) = tokenize(input)
    // { at 0
    XCTAssertEqual(tokens[0].range.start.offset, 0)
    XCTAssertEqual(tokens[0].range.end.offset, 1)
    // "a" at 1..4
    XCTAssertEqual(tokens[1].range.start.offset, 1)
    XCTAssertEqual(tokens[1].range.end.offset, 4)
    // : at 4
    XCTAssertEqual(tokens[2].range.start.offset, 4)
    XCTAssertEqual(tokens[2].range.end.offset, 5)
    // 1 at 5
    XCTAssertEqual(tokens[3].range.start.offset, 5)
    XCTAssertEqual(tokens[3].range.end.offset, 6)
    // } at 6
    XCTAssertEqual(tokens[4].range.start.offset, 6)
    XCTAssertEqual(tokens[4].range.end.offset, 7)
  }

  // MARK: L-20 — \u0000 is valid Unicode escape; raw 0x00 is an error (LR-13)

  func test_L20_escapedNullCharacter() {
    let (tokens, diagnostics) = tokenize(#""\u0000""#)
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .string)
    XCTAssertEqual(tokens[0].stringValue, "\u{0000}")
  }

  // ============================================================
  // MARK: - LE-01..LE-10: Lexer Edge Cases
  // ============================================================

  // MARK: LE-01 — Empty input -> only EOF, no diagnostics

  func test_LE01_emptyInput() {
    let (tokens, diagnostics) = tokenize("")
    XCTAssertEqual(tokens.count, 1)
    assertLastTokenIsEOF(tokens)
    XCTAssertTrue(diagnostics.isEmpty)
  }

  // MARK: LE-02 — Whitespace-only input -> only EOF

  func test_LE02_whitespaceOnly() {
    let (tokens, diagnostics) = tokenize("   \t\n\r\n  ")
    XCTAssertEqual(tokens.count, 1)
    assertLastTokenIsEOF(tokens)
    XCTAssertTrue(diagnostics.isEmpty)
  }

  // MARK: LE-03 — Consecutive structural tokens with no whitespace

  func test_LE03_consecutiveStructuralNoWhitespace() {
    let (tokens, diagnostics) = tokenize("{}[]")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens.count, 5) // { } [ ] EOF
    XCTAssertEqual(tokens[0].kind, .leftBrace)
    XCTAssertEqual(tokens[1].kind, .rightBrace)
    XCTAssertEqual(tokens[2].kind, .leftBracket)
    XCTAssertEqual(tokens[3].kind, .rightBracket)
    assertLastTokenIsEOF(tokens)
  }

  // MARK: LE-04 — CRLF line endings increment line counter

  func test_LE04_crlfLineEndings() {
    let input = "{\r\n\"a\"\r\n}"
    let (tokens, _) = tokenize(input)
    // { on line 0
    XCTAssertEqual(tokens[0].range.start.line, 0)
    // "a" on line 1
    XCTAssertEqual(tokens[1].range.start.line, 1)
    // } on line 2
    XCTAssertEqual(tokens[2].range.start.line, 2)
  }

  // MARK: LE-05 — Multiple consecutive string tokens

  func test_LE05_multipleStringTokens() {
    let (tokens, diagnostics) = tokenize(#""abc" "def" "ghi""#)
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .string)
    XCTAssertEqual(tokens[0].stringValue, "abc")
    XCTAssertEqual(tokens[1].kind, .string)
    XCTAssertEqual(tokens[1].stringValue, "def")
    XCTAssertEqual(tokens[2].kind, .string)
    XCTAssertEqual(tokens[2].stringValue, "ghi")
  }

  // MARK: LE-06 — Multiple number tokens with varied formats

  func test_LE06_multipleNumberFormats() {
    let (tokens, diagnostics) = tokenize("42 3.14 -7 1e5")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "42")
    XCTAssertEqual(tokens[1].kind, .number)
    XCTAssertEqual(tokens[1].literal, "3.14")
    XCTAssertEqual(tokens[2].kind, .number)
    XCTAssertEqual(tokens[2].literal, "-7")
    XCTAssertEqual(tokens[3].kind, .number)
    XCTAssertEqual(tokens[3].literal, "1e5")
  }

  // MARK: LE-07 — String containing only escape sequences

  func test_LE07_stringOfEscapesOnly() {
    let input = "\"\\n\\t\\r\""
    let (tokens, diagnostics) = tokenize(input)
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].stringValue, "\n\t\r")
  }

  // MARK: LE-08 — Very large integer literal accepted

  func test_LE08_veryLargeInteger() {
    let bigNum = "99999999999999999999999999999999"
    let (tokens, diagnostics) = tokenize(bigNum)
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, bigNum)
  }

  // MARK: LE-09 — 0.0 is valid

  func test_LE09_zeroPointZero() {
    let (tokens, diagnostics) = tokenize("0.0")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "0.0")
  }

  // MARK: LE-10 — Negative exponent

  func test_LE10_negativeExponent() {
    let (tokens, diagnostics) = tokenize("1e-10")
    assertNoErrors(diagnostics)
    XCTAssertEqual(tokens[0].kind, .number)
    XCTAssertEqual(tokens[0].literal, "1e-10")
  }

  // ============================================================
  // MARK: - LR-01..LR-15: Lexer Error Handling
  // ============================================================

  // MARK: LR-01 — Unterminated string

  func test_LR01_unterminatedString() {
    let (tokens, diagnostics) = tokenize("\"hello")
    XCTAssertEqual(tokens[0].kind, .string)
    XCTAssertEqual(tokens[0].stringValue, "hello")
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.unterminatedString.rawValue,
                     messageContaining: "Unterminated")
  }

  // MARK: LR-02 — Invalid escape sequence \x

  func test_LR02_invalidEscape() {
    let (tokens, diagnostics) = tokenize(#""\x""#)
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.invalidEscapeSequence.rawValue,
                     messageContaining: "Invalid escape")
    // stringValue contains literal "x" without the backslash
    XCTAssertEqual(tokens[0].stringValue, "x")
  }

  // MARK: LR-03 — Leading zeros

  func test_LR03_leadingZeros() {
    let (_, diagnostics) = tokenize("007")
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.leadingZeros.rawValue,
                     messageContaining: "Leading zeros")
  }

  // MARK: LR-04 — Unexpected character @

  func test_LR04_unexpectedCharacter() {
    let (tokens, diagnostics) = tokenize("@")
    XCTAssertEqual(tokens[0].kind, .unknown)
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.unexpectedCharacter.rawValue,
                     messageContaining: "Unexpected character")
  }

  // MARK: LR-05 — Multiple unexpected characters

  func test_LR05_multipleUnexpectedCharacters() {
    let (tokens, diagnostics) = tokenize("@#$")
    let unknowns = tokens.filter { $0.kind == .unknown }
    XCTAssertEqual(unknowns.count, 3)
    let unexpectedDiags = diagnostics.all.filter {
      $0.code == JsonDiagnosticCode.unexpectedCharacter.rawValue
    }
    XCTAssertEqual(unexpectedDiags.count, 3)
  }

  // MARK: LR-06 — Incomplete keyword

  func test_LR06_incompleteKeyword() {
    let (tokens, diagnostics) = tokenize("tru")
    XCTAssertEqual(tokens[0].kind, .unknown)
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.invalidLiteral.rawValue,
                     messageContaining: "Invalid literal")
  }

  // MARK: LR-07 — Lone high surrogate -> U+FFFD

  func test_LR07_loneSurrogate() {
    let (tokens, diagnostics) = tokenize(#""\uD800""#)
    XCTAssertTrue(tokens[0].stringValue?.contains("\u{FFFD}") == true)
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.loneSurrogate.rawValue,
                     messageContaining: "surrogate")
  }

  // MARK: LR-08 — Invalid Unicode escape \uZZZZ

  func test_LR08_invalidUnicodeEscape() {
    let (_, diagnostics) = tokenize(#""\uZZZZ""#)
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.invalidEscapeSequence.rawValue,
                     messageContaining: "Unicode escape")
  }

  // MARK: LR-09 — Trailing dot

  func test_LR09_trailingDot() {
    let (_, diagnostics) = tokenize("3.")
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.trailingDot.rawValue,
                     messageContaining: "digit")
  }

  // MARK: LR-10 — Empty exponent

  func test_LR10_emptyExponent() {
    let (_, diagnostics) = tokenize("3e")
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.emptyExponent.rawValue,
                     messageContaining: "digit")
  }

  // MARK: LR-11 — Lone minus

  func test_LR11_loneMinus() {
    let (_, diagnostics) = tokenize("- ")
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.loneMinus.rawValue,
                     messageContaining: "digit")
  }

  // MARK: LR-12 — Exactly 2 diagnostics for @#

  func test_LR12_exactlyTwoDiagnosticsForTwoUnknowns() {
    let (_, diagnostics) = tokenize("@#")
    let errors = diagnostics.errors
    XCTAssertEqual(errors.count, 2, "Expected exactly 2 error diagnostics for @#")
  }

  // MARK: LR-13 — Control character in string

  func test_LR13_controlCharacterInString() {
    // Inject a raw control character (0x01) inside a string
    let input = "\"\u{01}\""
    let (_, diagnostics) = tokenize(input)
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.unescapedControlCharacter.rawValue,
                     messageContaining: "Control character")
  }

  // MARK: LR-14 — Leading plus sign

  func test_LR14_leadingPlusSign() {
    let (_, diagnostics) = tokenize("+42")
    assertDiagnostic(diagnostics, severity: .error,
                     code: JsonDiagnosticCode.leadingPlusSign.rawValue,
                     messageContaining: "Leading plus")
  }

  // MARK: LR-15 — NaN, Infinity, -Infinity rejected

  func test_LR15_nanInfinityRejected() {
    for literal in ["NaN", "Infinity", "-Infinity"] {
      let (tokens, diagnostics) = tokenize(literal)
      let nonEOF = tokens.filter { !$0.isEOF }
      let hasUnknown = nonEOF.contains { $0.kind == .unknown }
      XCTAssertTrue(hasUnknown, "\(literal) should produce an .unknown token")
      XCTAssertTrue(diagnostics.hasErrors, "\(literal) should produce an error diagnostic")
    }
  }
}
