import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlIntegrationTests: XCTestCase {
  private let parser = DbmlParser()
  private var fixtureDir: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
  }

  // MARK: - AC-E2E: Integration Tests

  // AC-E2E-001
  func test_AC_E2E_001_validRoundTrip() {
    let source = "Table users {\n  id integer [pk]\n  name varchar [not null]\n}"
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema)
    XCTAssertNotNil(result.ast)
    XCTAssertFalse(result.diagnostics.hasErrors)
  }

  // AC-E2E-002
  func test_AC_E2E_002_astRootCoversEntireInput() {
    let source = "Table t { id int }"
    let result = parser.parse(source)
    let ast = result.ast!
    XCTAssertEqual(ast.range.start.offset, 0)
    XCTAssertEqual(ast.range.end.offset, source.utf8.count)
  }

  // AC-E2E-003
  func test_AC_E2E_003_tokensCoverEntireInput() {
    let source = "Table t { id int }"
    let result = parser.parse(source)
    let nonEof = result.tokens.filter { $0.kind != .eof }
    XCTAssertFalse(nonEof.isEmpty)
    XCTAssertEqual(nonEof.first!.range.start.offset, 0)
  }

  // AC-E2E-004
  func test_AC_E2E_004_schemaAndASTConsistent() {
    let source = "Table t { id int }\nEnum e { a }"
    let result = parser.parse(source)
    XCTAssertEqual(result.schema!.tables.count, 1)
    XCTAssertEqual(result.schema!.enums.count, 1)
    let astKinds = result.ast!.children.map(\.kind)
    XCTAssertTrue(astKinds.contains(.table))
    XCTAssertTrue(astKinds.contains(.enumDefinition))
  }

  // AC-E2E-005
  func test_AC_E2E_005_complexFileAllValuesAccessible() {
    let source = """
    Project p { database_type: 'PostgreSQL' }
    Table users { id int [pk] }
    Enum status { active }
    Ref: users.id < users.id
    TableGroup g { users }
    Note: 'file note'
    """
    let result = parser.parse(source)
    let schema = result.schema!
    XCTAssertNotNil(schema.project)
    XCTAssertEqual(schema.tables.count, 1)
    XCTAssertEqual(schema.enums.count, 1)
    XCTAssertFalse(schema.relationships.isEmpty)
    XCTAssertEqual(schema.tableGroups.count, 1)
    XCTAssertEqual(schema.notes.count, 1)
  }

  // AC-E2E-006
  func test_AC_E2E_006_malformedInputPartialResults() {
    let source = "Table valid { id int }\nBROKEN\nTable also { name varchar }"
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema)
    XCTAssertTrue(result.diagnostics.hasErrors)
    XCTAssertGreaterThanOrEqual(result.schema!.tables.count, 1)
  }

  // AC-E2E-007
  func test_AC_E2E_007_simpleSchemaFixture() throws {
    let url = fixtureDir.appendingPathComponent("simple_schema.dbml")
    let source = try String(contentsOf: url, encoding: .utf8)
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema)
    XCTAssertFalse(result.diagnostics.hasErrors)
    XCTAssertEqual(result.schema!.tables.count, 2)
  }

  // AC-E2E-008
  func test_AC_E2E_008_fullSchemaFixture() throws {
    let url = fixtureDir.appendingPathComponent("full_schema.dbml")
    let source = try String(contentsOf: url, encoding: .utf8)
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema)
    let schema = result.schema!
    XCTAssertNotNil(schema.project)
    XCTAssertFalse(schema.tables.isEmpty)
    XCTAssertFalse(schema.enums.isEmpty)
    XCTAssertFalse(schema.relationships.isEmpty)
    XCTAssertFalse(schema.tableGroups.isEmpty)
    XCTAssertFalse(schema.tablePartials.isEmpty)
    XCTAssertFalse(schema.notes.isEmpty)
  }

  // AC-E2E-009
  func test_AC_E2E_009_multiSchemaFixture() throws {
    let url = fixtureDir.appendingPathComponent("multi_schema.dbml")
    let source = try String(contentsOf: url, encoding: .utf8)
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema)
    let schema = result.schema!
    let schemas = Set(schema.tables.compactMap(\.schema))
    XCTAssertTrue(schemas.count >= 2)
  }

  // AC-E2E-010
  func test_AC_E2E_010_errorRecoveryFixture() throws {
    let url = fixtureDir.appendingPathComponent("error_recovery.dbml")
    let source = try String(contentsOf: url, encoding: .utf8)
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema)
    XCTAssertTrue(result.diagnostics.hasErrors)
    XCTAssertFalse(result.schema!.tables.isEmpty)
  }

  // AC-E2E-011
  func test_AC_E2E_011_tokenizeReturnsCorrectTokens() {
    let tokens = parser.tokenize("Table t { id int }")
    let kinds = tokens.map(\.kind)
    XCTAssertEqual(kinds.first, .kwTable)
    XCTAssertEqual(kinds.last, .eof)
  }

  // AC-E2E-012
  func test_AC_E2E_012_validInputNoErrors() {
    let result = parser.parse("Table t { id int }")
    XCTAssertFalse(result.diagnostics.hasErrors)
  }

  // AC-E2E-013
  func test_AC_E2E_013_invalidInputHasErrors() {
    let result = parser.parse("Table t { id }")
    XCTAssertTrue(result.diagnostics.hasErrors)
  }

  // AC-E2E-014
  func test_AC_E2E_014_parseFileNonExistent() {
    let url = URL(fileURLWithPath: "/nonexistent/file.dbml")
    XCTAssertThrowsError(try parser.parseFile(at: url))
  }

  // MARK: - AC-FIL: File I/O

  // AC-FIL-001
  func test_AC_FIL_001_validUTF8File() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    try "Table t { id int }".write(to: tmp, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let result = try parser.parseFile(at: tmp)
    XCTAssertNotNil(result.schema)
    XCTAssertFalse(result.diagnostics.hasErrors)
  }

  // AC-FIL-002
  func test_AC_FIL_002_nonExistentPath() {
    let url = URL(fileURLWithPath: "/does/not/exist.dbml")
    XCTAssertThrowsError(try parser.parseFile(at: url))
  }

  func test_AC_FIL_002_folder() {
    let folder = FileManager.default.temporaryDirectory
    XCTAssertThrowsError(try parser.parseFile(at: folder)) { error in
      XCTAssertEqual(error as? SourceFileError, .readFailed(folder))
    }
  }

  // AC-FIL-003
  func test_AC_FIL_003_invalidUTF8() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    let invalid: [UInt8] = [0x80, 0x81, 0xFE, 0xFF]
    try Data(invalid).write(to: tmp)
    defer { try? FileManager.default.removeItem(at: tmp) }
    XCTAssertThrowsError(try parser.parseFile(at: tmp))
  }

  // AC-FIL-004
  func test_AC_FIL_004_utf8BOMStripped() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    var data = Data(bom)
    data.append("Table t { id int }".data(using: .utf8)!)
    try data.write(to: tmp)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let result = try parser.parseFile(at: tmp)
    XCTAssertNotNil(result.schema)
    XCTAssertFalse(result.diagnostics.hasErrors)
  }

  // AC-FIL-005
  func test_AC_FIL_005_emptyFile() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    try "".write(to: tmp, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let result = try parser.parseFile(at: tmp)
    XCTAssertNil(result.schema)
    let hasEmpty = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.emptyInput.rawValue }
    XCTAssertTrue(hasEmpty)
  }

  // AC-FIL-006 — UTF-16 BOM files are now transcoded successfully by SourceFileReader
  func test_AC_FIL_006_utf16BOMTranscoded() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    // UTF-16 LE BOM + "Table t { id int }" in UTF-16 LE
    let content = "Table t { id int }"
    var data = Data([0xFF, 0xFE])
    data.append(content.data(using: .utf16LittleEndian)!)
    try data.write(to: tmp)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let result = try parser.parseFile(at: tmp)
    XCTAssertNotNil(result.schema)
  }

  // AC-FIL-007
  func test_AC_FIL_007_fileAndStringProduceSameResult() throws {
    let source = "Table t { id int }"
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).dbml")
    try source.write(to: tmp, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let stringResult = parser.parse(source)
    let fileResult = try parser.parseFile(at: tmp)
    XCTAssertEqual(stringResult.schema, fileResult.schema)
  }
}
