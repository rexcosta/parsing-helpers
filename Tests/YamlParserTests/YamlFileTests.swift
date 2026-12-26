import Testing
import Foundation
import ParserCore
import YamlParser

/// `YamlParser.parseFile(at:)` follows the package file rule:
/// it reads through `SourceFileReader` and throws `SourceFileError`.
@Suite("YamlParser file reading")
struct YamlFileTests {

  private let plainSource = "key: Zoë 👍\n"

  private func temporaryFile(_ bytes: [UInt8]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).yaml")
    try Data(bytes).write(to: url)
    return url
  }

  @Test("A missing file throws SourceFileError.fileNotFound")
  func parseFile_missingFile_throwsFileNotFound() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).yaml")
    #expect(throws: SourceFileError.fileNotFound(url)) {
      try YamlParser().parseFile(at: url)
    }
  }

  @Test("A folder throws SourceFileError.readFailed")
  func parseFile_folder_throwsReadFailed() {
    let url = FileManager.default.temporaryDirectory
    #expect(throws: SourceFileError.readFailed(url)) {
      try YamlParser().parseFile(at: url)
    }
  }

  @Test("A UTF-8 file with a BOM parses like the plain source")
  func parseFile_utf8BOM_parsesLikePlainSource() throws {
    let url = try temporaryFile([0xEF, 0xBB, 0xBF] + Array(plainSource.utf8))
    defer { try? FileManager.default.removeItem(at: url) }
    let result = try YamlParser().parseFile(at: url)
    #expect(result.value == YamlParser().parse(plainSource).value)
    #expect(!result.hasErrors)
  }

  @Test("A UTF-16 file with a BOM parses like the plain source", arguments: [false, true])
  func parseFile_utf16WithBOM_parsesLikePlainSource(isBigEndian: Bool) throws {
    let bytes = "\u{FEFF}\(plainSource)".utf16.flatMap { isBigEndian ? [UInt8($0 >> 8), UInt8($0 & 0xFF)] : [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
    let url = try temporaryFile(bytes)
    defer { try? FileManager.default.removeItem(at: url) }
    let result = try YamlParser().parseFile(at: url)
    #expect(result.value == YamlParser().parse(plainSource).value)
    #expect(!result.hasErrors)
  }

  @Test("Invalid UTF-8 bytes throw SourceFileError.invalidEncoding")
  func parseFile_invalidUTF8_throwsInvalidEncoding() throws {
    let url = try temporaryFile([0x6B, 0x3A, 0x20, 0xFF, 0xFE, 0xFD])
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(throws: SourceFileError.invalidEncoding(url)) {
      try YamlParser().parseFile(at: url)
    }
  }
}
