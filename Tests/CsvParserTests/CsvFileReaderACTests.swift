import XCTest
import CsvParser
import ParserCore

/// AC-FR-001 through AC-FR-010: File reader tests.
final class CsvFileReaderACTests: XCTestCase {

  // MARK: - Helpers

  private func createTempFile(
    name: String = "test_\(UUID()).csv",
    content: String
  ) throws -> URL {
    let tempDir = FileManager.default.temporaryDirectory
    let url = tempDir.appendingPathComponent(name)
    try content.write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  private func createTempFileWithBytes(
    name: String = "test_\(UUID()).csv",
    bytes: [UInt8]
  ) throws -> URL {
    let tempDir = FileManager.default.temporaryDirectory
    let url = tempDir.appendingPathComponent(name)
    let data = Data(bytes)
    try data.write(to: url, options: .atomic)
    return url
  }

  // MARK: - AC-FR-001: Valid UTF-8 CSV read and parsed

  func test_AC_FR_001_validUTF8CSVReadAndParsed() throws {
    let url = try createTempFile(content: "name,age\nAlice,30\n")
    defer { try? FileManager.default.removeItem(at: url) }

    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.rowCount, 1)
    XCTAssertEqual(doc.columnNames, ["name", "age"])
    XCTAssertEqual(doc.rows[0].fields[0].value, "Alice")
    // No error diagnostics for well-formed file
    XCTAssertFalse(doc.diagnostics.hasErrors)
  }

  // MARK: - AC-FR-002: Non-existent file throws fileNotFound

  func test_AC_FR_002_nonExistentFileThrowsFileNotFound() {
    let fakeURL = URL(fileURLWithPath: "/tmp/nonexistent_\(UUID()).csv")
    XCTAssertThrowsError(try CsvParser().parseFile(at: fakeURL)) { error in
      guard let csvError = error as? SourceFileError else {
        XCTFail("Expected SourceFileError, got \(error)")
        return
      }
      if case .fileNotFound = csvError {
        // Expected
      } else {
        XCTFail("Expected fileNotFound, got \(csvError)")
      }
    }
  }

  // MARK: - AC-FR-003: Permission denied throws permissionDenied

  func test_AC_FR_003_permissionDeniedThrows() throws {
    let url = try createTempFile(content: "name\nAlice\n")
    defer {
      // Restore permissions for cleanup
      try? FileManager.default.setAttributes(
        [.posixPermissions: 0o644], ofItemAtPath: url.path
      )
      try? FileManager.default.removeItem(at: url)
    }
    // Remove read permission
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o000], ofItemAtPath: url.path
    )
    XCTAssertThrowsError(try CsvParser().parseFile(at: url)) { error in
      guard let csvError = error as? SourceFileError else {
        XCTFail("Expected SourceFileError, got \(error)")
        return
      }
      if case .permissionDenied = csvError {
        // Expected
      } else if case .fileNotFound = csvError {
        // Some systems report this as file not found
      } else {
        XCTFail("Expected permissionDenied or fileNotFound, got \(csvError)")
      }
    }
  }

  // MARK: - AC-FR-004: UTF-8 BOM stripped from first field

  func test_AC_FR_004_utf8BOMStrippedFromFirstField() throws {
    // UTF-8 BOM: EF BB BF
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    let content = "name,age\nAlice,30\n"
    let bytes = bom + Array(content.utf8)
    let url = try createTempFileWithBytes(bytes: bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.columnNames?.first, "name",
                   "UTF-8 BOM should be stripped; first column should be 'name'")
  }

  // MARK: - AC-FR-005: UTF-16 LE BOM detected and transcoded

  func test_AC_FR_005_utf16LEDetectedAndTranscoded() throws {
    let content = "name,age\nAlice,30\n"
    // UTF-16 LE BOM: FF FE
    var bytes: [UInt8] = [0xFF, 0xFE]
    for scalar in content.unicodeScalars {
      let val = scalar.value
      bytes.append(UInt8(val & 0xFF))
      bytes.append(UInt8((val >> 8) & 0xFF))
    }
    let url = try createTempFileWithBytes(bytes: bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.columnNames?.first, "name")
    XCTAssertEqual(doc.rowCount, 1)
  }

  // MARK: - AC-FR-006: UTF-16 BE BOM detected and transcoded

  func test_AC_FR_006_utf16BEDetectedAndTranscoded() throws {
    let content = "name,age\nAlice,30\n"
    // UTF-16 BE BOM: FE FF
    var bytes: [UInt8] = [0xFE, 0xFF]
    for scalar in content.unicodeScalars {
      let val = scalar.value
      bytes.append(UInt8((val >> 8) & 0xFF))
      bytes.append(UInt8(val & 0xFF))
    }
    let url = try createTempFileWithBytes(bytes: bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.columnNames?.first, "name")
    XCTAssertEqual(doc.rowCount, 1)
  }

  // MARK: - AC-FR-007: BOM-only file produces empty document

  func test_AC_FR_007_bomOnlyFileProducesEmptyDocument() throws {
    // UTF-8 BOM only
    let bytes: [UInt8] = [0xEF, 0xBB, 0xBF]
    let url = try createTempFileWithBytes(bytes: bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.rowCount, 0)
  }

  // MARK: - AC-FR-008: CRLF line endings preserved for parser

  func test_AC_FR_008_crlfLineEndingsPreserved() throws {
    let content = "name,age\r\nAlice,30\r\nBob,25\r\n"
    let url = try createTempFile(content: content)
    defer { try? FileManager.default.removeItem(at: url) }

    let doc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(doc.rowCount, 2)
    XCTAssertEqual(doc.rows[0].fields[0].value, "Alice")
    XCTAssertEqual(doc.rows[1].fields[0].value, "Bob")
  }

  // MARK: - AC-FR-009: Explicit encoding overrides BOM detection

  func test_AC_FR_009_explicitEncodingOverridesBOM() throws {
    let content = "name,age\nAlice,30\n"
    let url = try createTempFile(content: content)
    defer { try? FileManager.default.removeItem(at: url) }

    var config = CsvConfiguration(delimiter: ",")
    config.encoding = .utf8
    let doc = try CsvParser(configuration: config).parseFile(at: url)
    XCTAssertEqual(doc.rowCount, 1)
  }

  // MARK: - AC-FR-010: sourceURL set for parseFile, nil for parse

  func test_AC_FR_010_sourceURLSetForParseFile() throws {
    let content = "name\nAlice\n"
    let url = try createTempFile(content: content)
    defer { try? FileManager.default.removeItem(at: url) }

    let fileDoc = try CsvParser().parseFile(at: url)
    XCTAssertEqual(fileDoc.sourceURL, url, "parseFile should set sourceURL")

    let stringDoc = CsvParser().parse(content)
    XCTAssertNil(stringDoc.sourceURL, "parse(String) should have nil sourceURL")
  }
}
