import XCTest
@testable import JsonParser
import ParserCore
import ParserTestUtilities
import Foundation

// MARK: - AC-traced integration and end-to-end tests
// Covers: FR-01..FR-05 (5), IN-01..IN-10 + IN-11 (11), E2E-01..E2E-07 (7) = 23 tests
// Note: IN-11 is included because it was listed in the AC document

final class JsonIntegrationACTests: XCTestCase {

  private let parser = JsonParser()

  // MARK: - Helpers

  private func fixtureURL(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .appendingPathComponent("Fixtures")
      .appendingPathComponent(name)
  }

  private func writeTempFile(name: String, data: Data) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent(name)
    try data.write(to: url)
    return url
  }

  private func writeTempFile(name: String, string: String) throws -> URL {
    try writeTempFile(name: name, data: Data(string.utf8))
  }

  // ============================================================
  // MARK: - FR-01..FR-05: File Reader
  // ============================================================

  // MARK: FR-01 — Valid UTF-8 JSON file is read and parsed

  func test_FR01_validFileRead() throws {
    let url = fixtureURL("simple_object.json")
    let result = try parser.parseFile(at: url)
    XCTAssertNotNil(result.value)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    // simple_object.json has name, version, active
    let keys = pairs.map(\.key)
    XCTAssertTrue(keys.contains("name"))
    XCTAssertTrue(keys.contains("version"))
    XCTAssertTrue(keys.contains("active"))
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: FR-02 — Non-existent file throws fileNotFound

  func test_FR02_nonExistentFileThrows() {
    let url = URL(fileURLWithPath: "/nonexistent/does_not_exist.json")
    XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
      guard case SourceFileError.fileNotFound = error else {
        XCTFail("Expected SourceFileError.fileNotFound, got \(error)")
        return
      }
    }
  }

  // MARK: FR-03 — Invalid UTF-8 file throws invalidEncoding

  func test_FR03_invalidUTF8Throws() throws {
    let invalidUTF8: [UInt8] = [0x22, 0xFF, 0xFE, 0x22]
    let url = try writeTempFile(name: "bad_utf8.json", data: Data(invalidUTF8))
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
      guard case SourceFileError.invalidEncoding = error else {
        XCTFail("Expected SourceFileError.invalidEncoding, got \(error)")
        return
      }
    }
  }

  // MARK: FR-04 — UTF-8 BOM silently stripped

  func test_FR04_utf8BOMStripped() throws {
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    var data = Data(bom)
    data.append(Data("{}".utf8))
    let url = try writeTempFile(name: "with_bom.json", data: data)
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let result = try parser.parseFile(at: url)
    XCTAssertEqual(result.value, .object([]))
    XCTAssertFalse(result.hasErrors, "UTF-8 BOM should be silently stripped, no diagnostics")
    // First token's range should start at offset 0 (BOM is stripped before lexer)
    let firstNonEOF = result.tokens.first { !$0.isEOF }
    XCTAssertEqual(firstNonEOF?.range.start.offset, 0)
  }

  // MARK: FR-05 — Zero-byte file produces nil value, [eof], error diagnostic

  func test_FR05_zeroByteFile() throws {
    let url = try writeTempFile(name: "empty.json", data: Data())
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let result = try parser.parseFile(at: url)
    XCTAssertNil(result.value)
    XCTAssertNil(result.ast)
    // tokens should contain at least EOF
    XCTAssertFalse(result.tokens.isEmpty)
    XCTAssertTrue(result.tokens.last?.isEOF == true)
    XCTAssertTrue(result.hasErrors)
  }

  // ============================================================
  // MARK: - IN-01..IN-11: Integration
  // ============================================================

  // MARK: IN-01 — Fixture simple_object.json

  func test_IN01_simpleObjectFixture() throws {
    let url = fixtureURL("simple_object.json")
    let result = try parser.parseFile(at: url)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    // {"name": "Parser", "version": 1, "active": true}
    let nameVal = pairs.first { $0.key == "name" }?.value
    XCTAssertEqual(nameVal, .string("Parser"))
    let versionVal = pairs.first { $0.key == "version" }?.value
    XCTAssertEqual(versionVal, .number(1))
    let activeVal = pairs.first { $0.key == "active" }?.value
    XCTAssertEqual(activeVal, .bool(true))
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: IN-02 — Fixture nested.json

  func test_IN02_nestedFixture() throws {
    let url = fixtureURL("nested.json")
    let result = try parser.parseFile(at: url)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    // users array
    let usersVal = pairs.first { $0.key == "users" }?.value
    guard case .array(let users)? = usersVal else {
      XCTFail("Expected users array")
      return
    }
    XCTAssertEqual(users.count, 2)
    // metadata: null
    let metaVal = pairs.first { $0.key == "metadata" }?.value
    XCTAssertEqual(metaVal, .null)
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: IN-03 — Fixture all_types.json

  func test_IN03_allTypesFixture() throws {
    let url = fixtureURL("all_types.json")
    let result = try parser.parseFile(at: url)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    // Verify each of the six types plus empty containers
    let keys = pairs.map(\.key)
    XCTAssertTrue(keys.contains("string"))
    XCTAssertTrue(keys.contains("integer"))
    XCTAssertTrue(keys.contains("decimal"))
    XCTAssertTrue(keys.contains("bool_true"))
    XCTAssertTrue(keys.contains("bool_false"))
    XCTAssertTrue(keys.contains("null_val"))
    XCTAssertTrue(keys.contains("empty_object"))
    XCTAssertTrue(keys.contains("empty_array"))

    XCTAssertEqual(pairs.first { $0.key == "string" }?.value, .string("hello"))
    XCTAssertEqual(pairs.first { $0.key == "integer" }?.value, .number(42))
    XCTAssertEqual(pairs.first { $0.key == "decimal" }?.value, .number(3.14))
    XCTAssertEqual(pairs.first { $0.key == "bool_true" }?.value, .bool(true))
    XCTAssertEqual(pairs.first { $0.key == "bool_false" }?.value, .bool(false))
    XCTAssertEqual(pairs.first { $0.key == "null_val" }?.value, .null)
    XCTAssertEqual(pairs.first { $0.key == "empty_object" }?.value, .object([]))
    XCTAssertEqual(pairs.first { $0.key == "empty_array" }?.value, .array([]))
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: IN-04 — Fixture unicode.json

  func test_IN04_unicodeFixture() throws {
    let url = fixtureURL("unicode.json")
    let result = try parser.parseFile(at: url)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    // {"cjk": "日本語", "emoji": "😀", "escaped": "\u0041\u00E9", "surrogate": "\uD83D\uDE00"}
    XCTAssertEqual(pairs.first { $0.key == "cjk" }?.value, .string("日本語"))
    XCTAssertEqual(pairs.first { $0.key == "emoji" }?.value, .string("\u{1F600}"))
    XCTAssertEqual(pairs.first { $0.key == "escaped" }?.value, .string("A\u{00E9}"))
    XCTAssertEqual(pairs.first { $0.key == "surrogate" }?.value, .string("\u{1F600}"))
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: IN-05 — Fixture empty_object.json

  func test_IN05_emptyObjectFixture() throws {
    let url = fixtureURL("empty_object.json")
    let result = try parser.parseFile(at: url)
    XCTAssertEqual(result.value, .object([]))
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: IN-06 — Fixture empty_array.json

  func test_IN06_emptyArrayFixture() throws {
    let url = fixtureURL("empty_array.json")
    let result = try parser.parseFile(at: url)
    XCTAssertEqual(result.value, .array([]))
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: IN-07 — parseFile(at:) with non-existent path throws fileNotFound

  func test_IN07_parseFileNonExistent() {
    let url = URL(fileURLWithPath: "/tmp/nonexistent_\(UUID().uuidString).json")
    XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
      guard case SourceFileError.fileNotFound = error else {
        XCTFail("Expected fileNotFound, got \(error)")
        return
      }
    }
  }

  // MARK: IN-08 — tokenize API returns correct token kinds and count

  func test_IN08_tokenizeAPI() {
    let tokens = parser.tokenize(#"{"a":1}"#)
    XCTAssertEqual(tokens.count, 6) // { "a" : 1 } EOF
    XCTAssertEqual(tokens[0].kind, .leftBrace)
    XCTAssertEqual(tokens[1].kind, .string)
    XCTAssertEqual(tokens[2].kind, .colon)
    XCTAssertEqual(tokens[3].kind, .number)
    XCTAssertEqual(tokens[4].kind, .rightBrace)
    XCTAssertEqual(tokens[5].kind, .eof)
  }

  // MARK: IN-09 — parse API returns complete JsonParseResult

  func test_IN09_parseReturnsCompleteResult() {
    let result = parser.parse(#"{"key":"value"}"#)
    XCTAssertNotNil(result.value)
    XCTAssertNotNil(result.ast)
    XCTAssertFalse(result.tokens.isEmpty)
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: IN-10 — parse returns partial result with hasErrors for malformed input

  func test_IN10_malformedInputPartialResult() {
    let result = parser.parse(#"{"a":1,"b" 2}"#)
    // Should have some value (possibly partial)
    XCTAssertNotNil(result.value)
    XCTAssertTrue(result.hasErrors)
  }

  // MARK: IN-11 — hasErrors false for valid, true for empty

  func test_IN11_hasErrorsValidVsEmpty() {
    let valid = parser.parse("{}")
    XCTAssertFalse(valid.hasErrors)
    let empty = parser.parse("")
    XCTAssertTrue(empty.hasErrors)
  }

  // ============================================================
  // MARK: - E2E-01..E2E-07: End-to-End
  // ============================================================

  // MARK: E2E-01 — Valid JSON round-trip: non-nil value, non-nil AST, no errors

  func test_E2E01_validRoundTrip() {
    let input = #"{"name":"test","items":[1,2,3],"active":true}"#
    let result = parser.parse(input)
    XCTAssertNotNil(result.value)
    XCTAssertNotNil(result.ast)
    XCTAssertFalse(result.hasErrors)
  }

  // MARK: E2E-02 — AST root node range covers entire input

  func test_E2E02_astRangeCoversInput() {
    let input = #"{"a":1}"#
    let result = parser.parse(input)
    XCTAssertNotNil(result.ast)
    XCTAssertEqual(result.ast?.range.start.offset, 0)
    XCTAssertEqual(result.ast?.range.end.offset, input.utf8.count)
  }

  // MARK: E2E-03 — Non-EOF tokens span entire input

  func test_E2E03_tokensCoverInput() {
    let input = #"{"a":1}"#
    let result = parser.parse(input)
    let nonEOF = result.tokens.filter { !$0.isEOF }
    XCTAssertFalse(nonEOF.isEmpty)
    let minOffset = nonEOF.map(\.range.start.offset).min()!
    let maxOffset = nonEOF.map(\.range.end.offset).max()!
    XCTAssertEqual(minOffset, 0)
    XCTAssertEqual(maxOffset, input.utf8.count)
  }

  // MARK: E2E-04 — JsonValue and JsonASTNode are structurally consistent

  func test_E2E04_valueAndASTConsistent() {
    let input = #"{"a":[1,2],"b":"hello"}"#
    let result = parser.parse(input)

    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object value")
      return
    }
    XCTAssertNotNil(result.ast)
    XCTAssertEqual(result.ast?.kind, .object)

    // Object has 2 members
    XCTAssertEqual(pairs.count, 2)
    let memberNodes = result.ast?.children.filter {
      if case .member = $0.kind { return true }
      return false
    } ?? []
    XCTAssertEqual(memberNodes.count, 2)

    // First member "a" has an array value
    guard case .array(let arr) = pairs[0].value else {
      XCTFail("Expected array for key 'a'")
      return
    }
    XCTAssertEqual(arr.count, 2)
    // The member's child AST for the array should have matching element count
    let arrayChild = memberNodes[0].children.first { $0.kind == .array }
    XCTAssertEqual(arrayChild?.children.count, 2)
  }

  // MARK: E2E-05 — Complex multi-level nested JSON fully accessible

  func test_E2E05_complexNested() {
    let input = """
    {
      "level1": {
        "level2": {
          "array": [1, true, null, "text", {"nested": false}],
          "number": 42.5
        }
      }
    }
    """
    let result = parser.parse(input)
    XCTAssertFalse(result.hasErrors)
    guard case .object(let l1)? = result.value else {
      XCTFail("Expected root object")
      return
    }
    guard case .object(let l2) = l1.first?.value else {
      XCTFail("Expected level1 object")
      return
    }
    guard case .object(let l3) = l2.first?.value else {
      XCTFail("Expected level2 object")
      return
    }
    let arrayPair = l3.first { $0.key == "array" }
    guard case .array(let arr)? = arrayPair?.value else {
      XCTFail("Expected array")
      return
    }
    XCTAssertEqual(arr.count, 5)
    XCTAssertEqual(arr[0], .number(1))
    XCTAssertEqual(arr[1], .bool(true))
    XCTAssertEqual(arr[2], .null)
    XCTAssertEqual(arr[3], .string("text"))
    guard case .object(let innerObj) = arr[4] else {
      XCTFail("Expected nested object in array")
      return
    }
    XCTAssertEqual(innerObj.first?.key, "nested")
    XCTAssertEqual(innerObj.first?.value, .bool(false))

    let numberPair = l3.first { $0.key == "number" }
    XCTAssertEqual(numberPair?.value, .number(42.5))
  }

  // MARK: E2E-06 — Malformed input with recoverable errors still produces partial value

  func test_E2E06_malformedPartialRecovery() {
    let input = #"{"a":1,"b" 2,"c":3}"#
    let result = parser.parse(input)
    XCTAssertTrue(result.hasErrors)
    XCTAssertNotNil(result.value, "Should produce partial value despite errors")
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected partial object")
      return
    }
    // At minimum, "c":3 should be recovered
    let cPair = pairs.first { $0.key == "c" }
    XCTAssertEqual(cPair?.value, .number(3))
  }

  // MARK: E2E-07 — Surrogate pair round-trip via parseFile

  func test_E2E07_surrogatePairRoundTrip() throws {
    let json = #"{"emoji": "\uD83D\uDE00"}"#
    let url = try writeTempFile(name: "surrogate_test.json", string: json)
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let result = try parser.parseFile(at: url)
    guard case .object(let pairs)? = result.value else {
      XCTFail("Expected object")
      return
    }
    let emojiVal = pairs.first { $0.key == "emoji" }?.value
    XCTAssertEqual(emojiVal, .string("\u{1F600}"))
  }
}
