// SqlFileReaderACTests.swift
// AC-FR-001 through AC-FR-009 — File reader acceptance criteria

import Foundation
import Testing

@testable import ParserCore
@testable import SqlParser

@Suite("File Reader AC Tests")
struct SqlFileReaderACTests {

  private let parser = SqlParser()

  private func makeTempFile(
    contents: Data, extension ext: String = "sql"
  ) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("test_fr_\(UUID()).\(ext)")
    try contents.write(to: url)
    return url
  }

  // MARK: - FR-001: Valid UTF-8 SQL file is read and parsed

  @Test("FR-001: Valid UTF-8 SQL file on disk is read and parsed correctly")
  func fr001_validUtf8FileRead() throws {
    let sql = "SELECT 1; SELECT 2;"
    let url = try makeTempFile(contents: Data(sql.utf8))
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    #expect(!result.hasErrors)
    #expect(result.statements.count >= 2)
  }

  // MARK: - FR-002: UTF-8 BOM is stripped before parsing

  @Test("FR-002: UTF-8 file with BOM (EF BB BF) is read and BOM is stripped before parsing")
  func fr002_utf8BomStripped() throws {
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    let sql = "SELECT 42;"
    var data = Data(bom)
    data.append(Data(sql.utf8))
    let url = try makeTempFile(contents: data)
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    #expect(!result.hasErrors)
    #expect(result.statements.count >= 1)
  }

  // MARK: - FR-003: UTF-16 LE file with BOM is detected and transcoded

  @Test("FR-003: UTF-16 LE file with BOM (FF FE) is detected and transcoded to string for parsing")
  func fr003_utf16LEBom() throws {
    let sql = "SELECT 1;"
    let bom: [UInt8] = [0xFF, 0xFE]
    var data = Data(bom)
    for scalar in sql.unicodeScalars {
      let value = UInt16(scalar.value)
      data.append(UInt8(value & 0xFF))
      data.append(UInt8(value >> 8))
    }
    let url = try makeTempFile(contents: data)
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    #expect(result.statements.count >= 1)
  }

  // MARK: - FR-004: UTF-16 BE file with BOM is detected and transcoded

  @Test("FR-004: UTF-16 BE file with BOM (FE FF) is detected and transcoded to string for parsing")
  func fr004_utf16BEBom() throws {
    let sql = "SELECT 1;"
    let bom: [UInt8] = [0xFE, 0xFF]
    var data = Data(bom)
    for scalar in sql.unicodeScalars {
      let value = UInt16(scalar.value)
      data.append(UInt8(value >> 8))
      data.append(UInt8(value & 0xFF))
    }
    let url = try makeTempFile(contents: data)
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    #expect(result.statements.count >= 1)
  }

  // MARK: - FR-005: Non-existent file throws fileNotFound

  @Test("FR-005: parseFile(at:) throws SourceFileError.fileNotFound for non-existent file")
  func fr005_fileNotFound() {
    let fakeURL = URL(fileURLWithPath: "/tmp/nonexistent_sql_\(UUID()).sql")
    #expect(throws: SourceFileError.fileNotFound(fakeURL)) {
      try parser.parseFile(at: fakeURL)
    }
  }

  @Test("FR-005: parseFile(at:) throws SourceFileError.readFailed for a folder")
  func fr005_folder() {
    let folder = FileManager.default.temporaryDirectory
    #expect(throws: SourceFileError.readFailed(folder)) {
      try parser.parseFile(at: folder)
    }
  }

  // MARK: - FR-006: Invalid encoding throws invalidEncoding

  @Test("FR-006: File with invalid UTF-8 bytes throws SourceFileError.invalidEncoding")
  func fr006_invalidEncoding() throws {
    // Write raw bytes that are not valid UTF-8 and have no BOM
    let invalidBytes: [UInt8] = [0x80, 0x81, 0xFE, 0xFD, 0x80, 0x81]
    let url = try makeTempFile(contents: Data(invalidBytes))
    defer { try? FileManager.default.removeItem(at: url) }

    #expect(throws: SourceFileError.invalidEncoding(url)) {
      try parser.parseFile(at: url)
    }
  }

  // MARK: - FR-007: Empty file produces empty parse result

  @Test("FR-007: Empty file produces parse result with zero statements")
  func fr007_emptyFile() throws {
    let url = try makeTempFile(contents: Data())
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.statements.count == 0)
    #expect(!result.hasErrors)
  }

  // MARK: - FR-008: File with only BOM produces empty parse result

  @Test("FR-008: File containing only UTF-8 BOM produces parse result with zero statements")
  func fr008_bomOnlyFile() throws {
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    let url = try makeTempFile(contents: Data(bom))
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.statements.count == 0)
    #expect(!result.hasErrors)
  }

  // MARK: - FR-009: Multi-statement file parses all statements

  @Test("FR-009: File with multiple SQL statements separated by semicolons parses all of them")
  func fr009_multiStatementFile() throws {
    let sql = """
    SELECT 1;
    SELECT 2;
    SELECT 3;
    """
    let url = try makeTempFile(contents: Data(sql.utf8))
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.statements.count >= 3)
    #expect(!result.hasErrors)
  }
}
