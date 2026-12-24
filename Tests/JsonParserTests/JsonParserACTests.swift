import XCTest
@testable import JsonParser
import ParserCore
import ParserTestUtilities

// MARK: - AC-traced parser tests
// Covers: P-01..P-18 = 18 tests

final class JsonParserACTests: XCTestCase {

  private let parser = JsonParser()

  private func parse(_ source: String) -> JsonParseResult {
    parser.parse(source)
  }

  // MARK: P-01 — Empty object

  func test_P01_emptyObject() {
    let result = parse("{}")
    XCTAssertEqual(result.value, .object([]))
    XCTAssertNotNil(result.ast)
    XCTAssertEqual(result.ast?.kind, .object)
    XCTAssertEqual(result.ast?.range.start.offset, 0)
    XCTAssertEqual(result.ast?.range.end.offset, 2)
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-02 — Empty array

  func test_P02_emptyArray() {
    let result = parse("[]")
    XCTAssertEqual(result.value, .array([]))
    XCTAssertNotNil(result.ast)
    XCTAssertEqual(result.ast?.kind, .array)
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-03 — Simple key-value object

  func test_P03_simpleKeyValue() {
    let result = parse(#"{"key":"value"}"#)
    XCTAssertEqual(result.value, .object([(key: "key", value: .string("value"))]))
    XCTAssertNotNil(result.ast)
    XCTAssertEqual(result.ast?.kind, .object)
    XCTAssertEqual(result.ast?.children.count, 1)
    XCTAssertEqual(result.ast?.children.first?.kind, .member(key: "key"))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-04 — Object with multiple keys

  func test_P04_multipleKeys() {
    let result = parse(#"{"a":1,"b":2,"c":3}"#)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object value")
      return
    }
    XCTAssertEqual(pairs.count, 3)
    XCTAssertEqual(pairs[0].key, "a")
    XCTAssertEqual(pairs[0].value, .number(1))
    XCTAssertEqual(pairs[1].key, "b")
    XCTAssertEqual(pairs[1].value, .number(2))
    XCTAssertEqual(pairs[2].key, "c")
    XCTAssertEqual(pairs[2].value, .number(3))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-05 — Nested structure

  func test_P05_nestedStructure() {
    let result = parse(#"{"a":[1,{"b":true}]}"#)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    XCTAssertEqual(pairs.count, 1)
    XCTAssertEqual(pairs[0].key, "a")
    guard case .array(let arr) = pairs[0].value else {
      XCTFail("Expected array")
      return
    }
    XCTAssertEqual(arr.count, 2)
    XCTAssertEqual(arr[0], .number(1))
    guard case .object(let inner) = arr[1] else {
      XCTFail("Expected inner object")
      return
    }
    XCTAssertEqual(inner.count, 1)
    XCTAssertEqual(inner[0].key, "b")
    XCTAssertEqual(inner[0].value, .bool(true))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-06 — Duplicate keys (last-wins, warning diagnostic)

  func test_P06_duplicateKeys() {
    let result = parse(#"{"a":1,"a":2}"#)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    // Last-wins: the value for "a" should be 2
    let aValues = pairs.filter { $0.key == "a" }
    XCTAssertEqual(aValues.last?.value, .number(2))
    // Warning diagnostic with code duplicateKey
    assertDiagnostic(result.diagnostics, severity: .warning,
                     code: JsonDiagnosticCode.duplicateKey.rawValue,
                     messageContaining: "Duplicate")
  }

  // MARK: P-07 — Simple array

  func test_P07_simpleArray() {
    let result = parse("[1,2,3]")
    XCTAssertEqual(result.value, .array([.number(1), .number(2), .number(3)]))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-08 — Array with all six JSON value types

  func test_P08_arrayAllValueTypes() {
    let result = parse(#"[1,2.5,"hi",true,false,null]"#)
    guard case .array(let arr)? = result.value else {
      XCTFail("Expected array")
      return
    }
    XCTAssertEqual(arr.count, 6)
    XCTAssertEqual(arr[0], .number(1))
    XCTAssertEqual(arr[1], .number(2.5))
    XCTAssertEqual(arr[2], .string("hi"))
    XCTAssertEqual(arr[3], .bool(true))
    XCTAssertEqual(arr[4], .bool(false))
    XCTAssertEqual(arr[5], .null)
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-09 — Nested arrays

  func test_P09_nestedArrays() {
    let result = parse("[[1,2],[3,4]]")
    XCTAssertEqual(result.value, .array([
      .array([.number(1), .number(2)]),
      .array([.number(3), .number(4)]),
    ]))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-10 — Standalone string

  func test_P10_standaloneString() {
    let result = parse(#""hello""#)
    XCTAssertEqual(result.value, .string("hello"))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-11 — Standalone integer

  func test_P11_standaloneInteger() {
    let result = parse("42")
    XCTAssertEqual(result.value, .number(42))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-12 — Standalone decimal with exponent

  func test_P12_standaloneDecimalExponent() {
    let result = parse("-3.14e2")
    XCTAssertEqual(result.value, .number(-314.0))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-13 — Standalone true

  func test_P13_standaloneTrue() {
    let result = parse("true")
    XCTAssertEqual(result.value, .bool(true))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-14 — Standalone false

  func test_P14_standaloneFalse() {
    let result = parse("false")
    XCTAssertEqual(result.value, .bool(false))
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-15 — Standalone null

  func test_P15_standaloneNull() {
    let result = parse("null")
    XCTAssertEqual(result.value, .null)
    assertNoErrors(result.diagnostics)
  }

  // MARK: P-16 — AST range for {}

  func test_P16_astRangeEmptyObject() {
    let result = parse("{}")
    XCTAssertEqual(result.ast?.range.start.offset, 0)
    XCTAssertEqual(result.ast?.range.end.offset, 2)
  }

  // MARK: P-17 — AST member ranges

  func test_P17_astMemberRanges() {
    let result = parse(#"{"key":"value"}"#)
    XCTAssertNotNil(result.ast)
    // The AST should have a member child for "key"
    let members = result.ast?.children.filter { if case .member = $0.kind { return true }; return false }
    XCTAssertEqual(members?.count, 1)
    let member = members?.first
    XCTAssertNotNil(member)
    // The member range should start at the key's position
    // "key" starts at offset 1
    XCTAssertEqual(member?.range.start.offset, 1)
  }

  // MARK: P-18 — Overflow/underflow: 1e309, 5e-325, -1e309

  func test_P18_overflowUnderflow() {
    // 1e309 -> infinity
    let r1 = parse("1e309")
    XCTAssertEqual(r1.value, .number(Double.infinity))
    let infoDiags1 = r1.diagnostics.all.filter {
      $0.code == JsonDiagnosticCode.precisionLoss.rawValue && $0.severity == .info
    }
    XCTAssertFalse(infoDiags1.isEmpty, "Expected .info diagnostic for overflow")

    // 5e-325 -> 0.0
    let r2 = parse("5e-325")
    XCTAssertEqual(r2.value, .number(0.0))
    let infoDiags2 = r2.diagnostics.all.filter {
      $0.code == JsonDiagnosticCode.precisionLoss.rawValue && $0.severity == .info
    }
    XCTAssertFalse(infoDiags2.isEmpty, "Expected .info diagnostic for underflow")

    // -1e309 -> -infinity
    let r3 = parse("-1e309")
    XCTAssertEqual(r3.value, .number(-Double.infinity))
    let infoDiags3 = r3.diagnostics.all.filter {
      $0.code == JsonDiagnosticCode.precisionLoss.rawValue && $0.severity == .info
    }
    XCTAssertFalse(infoDiags3.isEmpty, "Expected .info diagnostic for negative overflow")
  }
}
