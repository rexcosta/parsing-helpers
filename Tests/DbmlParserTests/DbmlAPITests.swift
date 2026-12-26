import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlAPITests: XCTestCase {
  // AC-API-001
  func test_AC_API_001_conformsToParserProtocol() {
    let parser: any ParserProtocol = DbmlParser()
    _ = parser
  }

  // AC-API-002
  func test_AC_API_002_parseReturnsDbmlParseResult() {
    let result = DbmlParser().parse("Table t { id int }")
    XCTAssertNotNil(result.schema)
  }

  // AC-API-003
  func test_AC_API_003_tokenizeReturnsTokens() {
    let tokens = DbmlParser().tokenize("Table t { id int }")
    XCTAssertFalse(tokens.isEmpty)
    XCTAssertEqual(tokens.last?.kind, .eof)
  }

  // AC-API-004
  func test_AC_API_004_parseFileReadsFile() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    try "Table t { id int }".write(to: tmp, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let result = try DbmlParser().parseFile(at: tmp)
    XCTAssertNotNil(result.schema)
    XCTAssertFalse(result.diagnostics.hasErrors)
  }

  // AC-API-005
  func test_AC_API_005_noArgInit() {
    let parser = DbmlParser()
    _ = parser
  }

  // AC-API-006
  func test_AC_API_006_statelessParsing() {
    let parser = DbmlParser()
    let r1 = parser.parse("Table a { id int }")
    let r2 = parser.parse("Table b { id int }")
    XCTAssertEqual(r1.schema!.tables.first!.name, "a")
    XCTAssertEqual(r2.schema!.tables.first!.name, "b")
  }

  // AC-API-007
  func test_AC_API_007_parseNeverThrows() {
    let result = DbmlParser().parse("!@#$%^&*()")
    XCTAssertNotNil(result)
  }

  // AC-API-008
  func test_AC_API_008_hasErrors() {
    let good = DbmlParser().parse("Table t { id int }")
    XCTAssertFalse(good.diagnostics.hasErrors)
    let bad = DbmlParser().parse("Table t { id }")
    XCTAssertTrue(bad.diagnostics.hasErrors)
  }

  // AC-API-009
  func test_AC_API_009_tokensAlwaysPopulated() {
    let result = DbmlParser().parse("")
    XCTAssertFalse(result.tokens.isEmpty)
    XCTAssertEqual(result.tokens.last?.kind, .eof)
  }

  // AC-API-010
  func test_AC_API_010_sendableConformance() {
    let parser = DbmlParser()
    let exp = expectation(description: "sendable")
    Task {
      let result = parser.parse("Table t { id int }")
      XCTAssertNotNil(result.schema)
      exp.fulfill()
    }
    wait(for: [exp], timeout: 60)
  }

  // AC-API-011
  func test_AC_API_011_equatableHashable() {
    let r1 = DbmlParser().parse("Table t { id int }")
    let r2 = DbmlParser().parse("Table t { id int }")
    XCTAssertEqual(r1.schema, r2.schema)
  }

  // AC-API-012
  func test_AC_API_012_valueTypes() {
    let source = """
      Project p { note: 'n' }
      Enum e { a [note: 'n'] }
      TablePartial q { at timestamp }
      Table t as x [note: 'n'] { id int [pk, default: 1, ref: > t.id]
        ~q
        `id > 0` [name: 'c']
        indexes { (id, `at`) [unique] }
        Records { 1 } }
      Ref r: t.id > t.id [delete: cascade]
      TableGroup g [color: #FFF] { t }
      """
    func classes(in value: Any) -> [String] {
      let mirror = Mirror(reflecting: value)
      return (mirror.displayStyle == .class ? ["\(mirror.subjectType)"] : []) + mirror.children.flatMap { classes(in: $0.value) }
    }
    let result = DbmlParser().parse(source)
    XCTAssertEqual(result.diagnostics.map(\.message), [])
    XCTAssertEqual(classes(in: DbmlParser()) + classes(in: result), [])
  }

  // AC-API-013
  func test_AC_API_013_schemaAccessor() {
    let result = DbmlParser().parse("Table t { id int }")
    XCTAssertNotNil(result.schema)
    let empty = DbmlParser().parse("")
    XCTAssertNil(empty.schema)
  }

  // AC-API-014
  func test_AC_API_014_astAccessor() {
    let result = DbmlParser().parse("Table t { id int }")
    XCTAssertNotNil(result.ast)
    XCTAssertEqual(result.ast!.kind, .document)
  }

  // AC-API-015
  func test_AC_API_015_fileNotFound() {
    let url = URL(fileURLWithPath: "/nonexistent/path/file.dbml")
    XCTAssertThrowsError(try DbmlParser().parseFile(at: url))
  }

  // AC-API-016
  func test_AC_API_016_nonUTF8Throws() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    let invalidBytes: [UInt8] = [0x80, 0x81, 0x82, 0x83, 0x84, 0x85]
    try Data(invalidBytes).write(to: tmp)
    defer { try? FileManager.default.removeItem(at: tmp) }
    XCTAssertThrowsError(try DbmlParser().parseFile(at: tmp))
  }

  // AC-API-017
  func test_AC_API_017_diagnosticCodesNotNil() {
    let result = DbmlParser().parse("Table t { id }")
    for diag in result.diagnostics {
      XCTAssertNotNil(diag.code)
    }
  }
}
