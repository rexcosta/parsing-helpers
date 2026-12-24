import XCTest
@testable import JsonParser
import ParserCore
import ParserTestUtilities

// MARK: - AC-traced edge case and error recovery tests
// Covers: PE-01..PE-08 + PE-05a (9), PR-01..PR-16 (16), PF-06 (1) = 26 tests

final class JsonEdgeCaseACTests: XCTestCase {

  private let parser = JsonParser()

  private func parse(_ source: String) -> JsonParseResult {
    parser.parse(source)
  }

  // ============================================================
  // MARK: - PE-01..PE-08 + PE-05a: Parser Edge Cases
  // ============================================================

  // MARK: PE-01 — Empty input -> nil value/ast, error diagnostic

  func test_PE01_emptyInput() {
    let result = parse("")
    XCTAssertNil(result.value)
    XCTAssertNil(result.ast)
    XCTAssertTrue(result.hasErrors)
    let errorDiags = result.diagnostics.errors
    let hasEndOfInput = errorDiags.contains { $0.message.lowercased().contains("empty") || $0.message.lowercased().contains("end of input") }
    XCTAssertTrue(hasEndOfInput, "Expected diagnostic mentioning empty or end of input, got: \(errorDiags.map(\.message))")
  }

  // MARK: PE-02 — Whitespace-only input -> nil value, error diagnostic

  func test_PE02_whitespaceOnly() {
    let result = parse("   \t\n  ")
    XCTAssertNil(result.value)
    XCTAssertTrue(result.hasErrors)
  }

  // MARK: PE-03 — Deeply nested input (100 levels of [) parses OK

  func test_PE03_deeplyNestedArrays() {
    let depth = 100
    let input = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
    let result = parse(input)
    XCTAssertNotNil(result.value)
    XCTAssertFalse(result.hasErrors, "100-deep nesting should parse without errors")
  }

  // MARK: PE-04 — 513 levels of nesting triggers depth-limit error

  func test_PE04_excessiveNesting() {
    let depth = 513
    let input = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
    let result = parse(input)
    assertDiagnostic(result.diagnostics, severity: .error,
                     code: JsonDiagnosticCode.depthLimitExceeded.rawValue,
                     messageContaining: "nesting depth")
  }

  // MARK: PE-05 — Large array with 1000 elements

  func test_PE05_largeArray() {
    let elements = (0..<1000).map { String($0) }.joined(separator: ",")
    let input = "[\(elements)]"
    let result = parse(input)
    guard case .array(let arr)? = result.value else {
      XCTFail("Expected array value")
      return
    }
    XCTAssertEqual(arr.count, 1000)
    assertNoErrors(result.diagnostics)
  }

  // MARK: PE-05a — Deeply nested objects (100 levels)

  func test_PE05a_deeplyNestedObjects() {
    let depth = 100
    var input = ""
    for _ in 0..<depth {
      input += "{\"a\":"
    }
    input += "1"
    for _ in 0..<depth {
      input += "}"
    }
    let result = parse(input)
    XCTAssertNotNil(result.value)
    XCTAssertFalse(result.hasErrors, "100-deep object nesting should parse successfully")
  }

  // MARK: PE-06 — Unicode keys and values

  func test_PE06_unicodeKeysAndValues() {
    let result = parse(#"{"日本語":"hello","émoji":"world"}"#)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    XCTAssertEqual(pairs.count, 2)
    XCTAssertEqual(pairs[0].key, "日本語")
    XCTAssertEqual(pairs[0].value, .string("hello"))
    XCTAssertEqual(pairs[1].key, "\u{00E9}moji")
    XCTAssertEqual(pairs[1].value, .string("world"))
    assertNoErrors(result.diagnostics)
  }

  // MARK: PE-07 — Standalone null as valid root-level value

  func test_PE07_standaloneNullRoot() {
    let result = parse("null")
    XCTAssertEqual(result.value, .null)
    XCTAssertNotNil(result.ast)
    assertNoErrors(result.diagnostics)
  }

  // MARK: PE-08 — JsonParseResult.tokens is populated

  func test_PE08_tokensPopulated() {
    let result = parse(#"{"a":1}"#)
    XCTAssertFalse(result.tokens.isEmpty)
    // Should have: { "a" : 1 } EOF = 6 tokens
    XCTAssertEqual(result.tokens.count, 6)
    XCTAssertTrue(result.tokens.last?.isEOF == true)
  }

  // MARK: PF-06 — 512 levels fit on a small stack, the 513th is reported

  func test_PF06_512LevelsOnASmallStack() {
    for (open, close) in [("[", "]"), ("{\"a\":", "}")] {
      func source(_ depth: Int) -> String {
        String(repeating: open, count: depth) + "1" + String(repeating: close, count: depth)
      }
      let fits = source(512)
      let tooDeep = source(513)
      XCTAssertEqual(onSmallStack { JsonParser().parse(fits).diagnostics.count }, 0)
      XCTAssertEqual(
        onSmallStack { JsonParser().parse(tooDeep).diagnostics.errors.first?.code },
        JsonDiagnosticCode.depthLimitExceeded.rawValue
      )
    }
  }

  // ============================================================
  // MARK: - PR-01..PR-16: Parser Error Recovery
  // ============================================================

  // MARK: PR-01 — Trailing content after complete value

  func test_PR01_trailingContent() {
    let result = parse("{} []")
    // First value {} should be parsed
    XCTAssertEqual(result.value, .object([]))
    assertDiagnostic(result.diagnostics, severity: .error,
                     code: JsonDiagnosticCode.trailingContent.rawValue,
                     messageContaining: "content")
  }

  // MARK: PR-02 — Trailing comma in object

  func test_PR02_trailingCommaObject() {
    let result = parse(#"{"a":1,}"#)
    // Should still parse the valid member
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object value")
      return
    }
    XCTAssertEqual(pairs.count, 1)
    XCTAssertEqual(pairs[0].key, "a")
    XCTAssertEqual(pairs[0].value, .number(1))
    assertDiagnostic(result.diagnostics, severity: .warning,
                     code: JsonDiagnosticCode.trailingComma.rawValue,
                     messageContaining: "Trailing comma")
  }

  // MARK: PR-03 — Trailing comma in array

  func test_PR03_trailingCommaArray() {
    let result = parse("[1,2,3,]")
    guard case .array(let arr)? = result.value else {
      XCTFail("Expected array")
      return
    }
    XCTAssertEqual(arr, [.number(1), .number(2), .number(3)])
    assertDiagnostic(result.diagnostics, severity: .warning,
                     code: JsonDiagnosticCode.trailingComma.rawValue,
                     messageContaining: "Trailing comma")
  }

  // MARK: PR-04 — Missing colon in object

  func test_PR04_missingColon() {
    let result = parse(#"{"a" 1}"#)
    XCTAssertTrue(result.hasErrors)
    let colonDiags = result.diagnostics.errors.filter { $0.message.contains("Expected ':'") || $0.message.contains("colon") || $0.code == JsonDiagnosticCode.expectedColon.rawValue }
    XCTAssertFalse(colonDiags.isEmpty, "Expected diagnostic about missing colon, got: \(result.diagnostics.errors.map(\.message))")
  }

  // MARK: PR-05 — Missing value in object, recovers subsequent member

  func test_PR05_missingValueInObject() {
    let result = parse(#"{"a":,"b":2}"#)
    XCTAssertTrue(result.hasErrors)
    // Should recover and parse "b":2
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object value (possibly partial)")
      return
    }
    let bPair = pairs.first { $0.key == "b" }
    XCTAssertEqual(bPair?.value, .number(2))
  }

  // MARK: PR-06 — Multiple missing colons

  func test_PR06_multipleMissingColons() {
    let result = parse(#"{"a" 1,"b" 2,"c":3}"#)
    // Exactly 2 error diagnostics about missing colon
    let colonErrors = result.diagnostics.errors.filter {
      $0.message.contains("':'") || $0.message.contains("colon") || $0.code == JsonDiagnosticCode.expectedColon.rawValue
    }
    XCTAssertEqual(colonErrors.count, 2, "Expected exactly 2 missing-colon diagnostics, got \(colonErrors.count): \(colonErrors.map(\.message))")
    // The valid member "c":3 should be parsed
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object value")
      return
    }
    let cPair = pairs.first { $0.key == "c" }
    XCTAssertEqual(cPair?.value, .number(3))
  }

  // MARK: PR-07 — Unexpected closing brace as first token

  func test_PR07_unexpectedClosingBrace() {
    let result = parse("}")
    XCTAssertNil(result.value)
    XCTAssertTrue(result.hasErrors)
  }

  // MARK: PR-08 — Unexpected comma as first token

  func test_PR08_unexpectedComma() {
    let result = parse(",")
    XCTAssertNil(result.value)
    XCTAssertTrue(result.hasErrors)
  }

  // MARK: PR-09 — Unexpected colon as first token

  func test_PR09_unexpectedColon() {
    let result = parse(":")
    XCTAssertNil(result.value)
    XCTAssertTrue(result.hasErrors)
  }

  // MARK: PR-10 — Unclosed object

  func test_PR10_unclosedObject() {
    let result = parse(#"{"a":1"#)
    XCTAssertTrue(result.hasErrors)
    let closingDiags = result.diagnostics.errors.filter {
      $0.message.contains("Expected '}'") || $0.message.contains("closing") || $0.code == JsonDiagnosticCode.expectedClosingBrace.rawValue
    }
    XCTAssertFalse(closingDiags.isEmpty, "Expected diagnostic about missing '}', got: \(result.diagnostics.errors.map(\.message))")
  }

  // MARK: PR-11 — Unclosed array

  func test_PR11_unclosedArray() {
    let result = parse("[1,2")
    XCTAssertTrue(result.hasErrors)
    let closingDiags = result.diagnostics.errors.filter {
      $0.message.contains("Expected ']'") || $0.message.contains("closing") || $0.code == JsonDiagnosticCode.expectedClosingBracket.rawValue
    }
    XCTAssertFalse(closingDiags.isEmpty, "Expected diagnostic about missing ']', got: \(result.diagnostics.errors.map(\.message))")
  }

  // MARK: PR-12 — Error position accuracy on line 2

  func test_PR12_errorPositionOnLine2() {
    let input = "{\n\"a\" 1\n}"
    let result = parse(input)
    XCTAssertTrue(result.hasErrors)
    // The error about missing colon should be on line 1 (0-based)
    let colonErrors = result.diagnostics.errors.filter {
      $0.message.contains("':'") || $0.message.contains("colon") || $0.code == JsonDiagnosticCode.expectedColon.rawValue
    }
    XCTAssertFalse(colonErrors.isEmpty)
    if let firstError = colonErrors.first {
      XCTAssertEqual(firstError.range.start.line, 1, "Error should be on line 1 (0-based), which is line 2 in 1-based")
    }
  }

  // MARK: PR-13 — Trailing comma severity is warning, not error

  func test_PR13_trailingCommaSeverityIsWarning() {
    let result = parse(#"{"a":1,}"#)
    let trailingDiags = result.diagnostics.all.filter {
      $0.code == JsonDiagnosticCode.trailingComma.rawValue
    }
    XCTAssertFalse(trailingDiags.isEmpty)
    for diag in trailingDiags {
      XCTAssertEqual(diag.severity, .warning, "Trailing comma should be .warning, not \(diag.severity)")
    }
  }

  // MARK: PR-14 — Array trailing comma (mirrors PR-03)

  func test_PR14_arrayTrailingComma() {
    let result = parse("[1, 2, 3,]")
    guard case .array(let arr)? = result.value else {
      XCTFail("Expected array")
      return
    }
    XCTAssertEqual(arr, [.number(1), .number(2), .number(3)])
    assertDiagnostic(result.diagnostics, severity: .warning,
                     code: JsonDiagnosticCode.trailingComma.rawValue,
                     messageContaining: "Trailing comma")
  }

  // MARK: PR-15 — Missing value in array [1,,2]

  func test_PR15_missingValueInArray() {
    let result = parse("[1,,2]")
    XCTAssertTrue(result.hasErrors)
    let valueDiags = result.diagnostics.errors.filter {
      $0.message.contains("Expected value") || $0.message.contains("value") || $0.code == JsonDiagnosticCode.expectedValue.rawValue
    }
    XCTAssertFalse(valueDiags.isEmpty, "Expected diagnostic about missing value, got: \(result.diagnostics.errors.map(\.message))")
    // Recovery: produces [1, 2]
    guard case .array(let arr)? = result.value else {
      XCTFail("Expected partial array result")
      return
    }
    XCTAssertEqual(arr, [.number(1), .number(2)])
  }

  // MARK: PR-16 — Non-string key {1: "value"}

  func test_PR16_nonStringKey() {
    let result = parse(#"{1: "value"}"#)
    XCTAssertTrue(result.hasErrors)
    let keyDiags = result.diagnostics.errors.filter {
      $0.message.contains("string") || $0.message.contains("key") || $0.code == JsonDiagnosticCode.nonStringKey.rawValue
    }
    XCTAssertFalse(keyDiags.isEmpty, "Expected diagnostic about non-string key, got: \(result.diagnostics.errors.map(\.message))")
  }
}
