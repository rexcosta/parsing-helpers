// XmlFileReaderACTests.swift
// AC: FR-01 through FR-09 — File Reader acceptance criteria

import Foundation
import Testing

@testable import ParserCore
@testable import XmlParser

@Suite("File Reader AC Tests")
struct XmlFileReaderACTests {
  private let parser = XmlParser()

  private func makeTempFile(
    contents: Data, extension ext: String = "xml"
  ) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("test_\(UUID()).\(ext)")
    try contents.write(to: url)
    return url
  }

  // MARK: - FR-01: Valid UTF-8 XML file is read and parsed

  @Test("FR-01: Valid UTF-8 XML file on disk is read and its content is returned as a string for parsing")
  func fr01_validUtf8FileRead() throws {
    let xml = "<?xml version=\"1.0\"?><root>Hello</root>"
    let url = try makeTempFile(contents: Data(xml.utf8))
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    #expect(!result.hasErrors)
    if case .document(_, _, _, let root, _) = result.value {
      if case .element(_, let localName, _, _, let children) = root {
        #expect(localName == "root")
        if case .text(let text) = children.first {
          #expect(text == "Hello")
        }
      }
    }
  }

  // MARK: - FR-02: UTF-8 BOM is stripped before parsing

  @Test("FR-02: Valid UTF-8 file with BOM (EF BB BF) is read and BOM is stripped before parsing")
  func fr02_utf8BomStripped() throws {
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    let xml = "<?xml version=\"1.0\"?><root>BOM test</root>"
    var data = Data(bom)
    data.append(Data(xml.utf8))
    let url = try makeTempFile(contents: data)
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    // The BOM should not appear as content or cause errors
    if case .document(_, _, _, let root, _) = result.value {
      if case .element(_, let localName, _, _, _) = root {
        #expect(localName == "root")
      }
    }
  }

  // MARK: - FR-03: UTF-16 LE file with BOM is detected and transcoded

  @Test("FR-03: UTF-16 LE file with BOM (FF FE) is detected, transcoded to a string, and returned for parsing")
  func fr03_utf16LEBom() throws {
    let xml = "<?xml version=\"1.0\"?><root>UTF16LE</root>"
    let bom: [UInt8] = [0xFF, 0xFE]
    var data = Data(bom)
    // Encode the XML string as UTF-16 LE (without adding another BOM)
    for scalar in xml.unicodeScalars {
      let value = UInt16(scalar.value)
      data.append(UInt8(value & 0xFF))
      data.append(UInt8(value >> 8))
    }
    let url = try makeTempFile(contents: data)
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    if case .document(_, _, _, let root, _) = result.value {
      if case .element(_, let localName, _, _, _) = root {
        #expect(localName == "root")
      }
    }
  }

  // MARK: - FR-04: UTF-16 BE file with BOM is detected and transcoded

  @Test("FR-04: UTF-16 BE file with BOM (FE FF) is detected, transcoded to a string, and returned for parsing")
  func fr04_utf16BEBom() throws {
    let xml = "<?xml version=\"1.0\"?><root>UTF16BE</root>"
    let bom: [UInt8] = [0xFE, 0xFF]
    var data = Data(bom)
    // Encode the XML string as UTF-16 BE (without adding another BOM)
    for scalar in xml.unicodeScalars {
      let value = UInt16(scalar.value)
      data.append(UInt8(value >> 8))
      data.append(UInt8(value & 0xFF))
    }
    let url = try makeTempFile(contents: data)
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    if case .document(_, _, _, let root, _) = result.value {
      if case .element(_, let localName, _, _, _) = root {
        #expect(localName == "root")
      }
    }
  }

  // MARK: - FR-05: Non-existent file throws fileNotFound

  @Test("FR-05: Attempting to read a non-existent file path throws a fileNotFound error")
  func fr05_nonExistentFileThrows() throws {
    let url = URL(fileURLWithPath: "/tmp/nonexistent_\(UUID()).xml")
    #expect(throws: SourceFileError.self) {
      _ = try parser.parseFile(at: url)
    }
  }

  // MARK: - FR-06: Invalid encoding throws invalidEncoding

  @Test("FR-06: Attempting to read a file with invalid/corrupted encoding throws an invalidEncoding error")
  func fr06_invalidEncodingThrows() throws {
    // Write bytes that are not valid in any supported encoding
    // Invalid UTF-8 sequence without a recognized BOM
    let invalidBytes: [UInt8] = [0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87]
    let url = try makeTempFile(contents: Data(invalidBytes))
    defer { try? FileManager.default.removeItem(at: url) }

    #expect(throws: SourceFileError.self) {
      _ = try parser.parseFile(at: url)
    }
  }

  // MARK: - FR-07: Encoding declared in XML declaration is respected

  @Test("FR-07: Encoding declared in XML declaration is respected")
  func fr07_encodingDeclaredInXmlDeclaration() throws {
    // Write a UTF-8 file with encoding="UTF-8" in the declaration
    let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><root>Encoded</root>"
    let url = try makeTempFile(contents: Data(xml.utf8))
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    if case .document(let decl, _, _, _, _) = result.value {
      #expect(decl?.encoding == "UTF-8")
    }
  }

  /// Parses a file with this declared encoding, and with this text in the root element.
  private func parseFile(declared: String, _ text: String, _ encoding: String.Encoding, mark: [UInt8] = []) throws -> XmlParseResult {
    let xml = "<?xml version='1.0' encoding='\(declared)'?><root>\(text)</root>"
    let url = try makeTempFile(contents: Data(mark) + #require(xml.data(using: encoding)))
    defer { try? FileManager.default.removeItem(at: url) }
    return try parser.parseFile(at: url)
  }

  private func rootText(_ result: XmlParseResult) -> String? {
    guard case .document(_, _, _, .element(_, "root", _, _, let children)?, _) = result.value, case .text(let text) = children.first else { return nil }
    return text
  }

  @Test("FR-07: A file that is not in UTF-8 is read in its declared encoding", arguments: [
    ("ISO-8859-1", .isoLatin1, "Größe"), ("iso-8859-2", .isoLatin2, "łódź"), ("windows-1252", .windowsCP1252, "5 €"), ("Shift_JIS", .shiftJIS, "日本"),
    ("ISO-2022-JP", .iso2022JP, "日本"),
  ] as [(String, String.Encoding, String)])
  func fr07_readsInTheDeclaredEncoding(declared: String, encoding: String.Encoding, text: String) throws {
    let result = try parseFile(declared: declared, text, encoding)
    #expect(rootText(result) == text)
    #expect(result.diagnostics.map(\.message) == [])
    guard case .document(let declaration, _, _, _, _) = result.value else { return }
    #expect(declaration?.encoding == declared)
  }

  @Test("FR-07: A declared encoding that the file does not have is reported, and the text is still right", arguments: [
    ("UTF-16", .utf8, []), ("ISO-8859-1", .utf8, []), ("US-ASCII", .utf8, []), ("foo", .utf8, []), ("windows-1252", .utf8, [0xEF, 0xBB, 0xBF]), ("encoding", .utf8, []),
    ("UTF-8", .utf16LittleEndian, [0xFF, 0xFE]), ("UTF-16BE", .utf16LittleEndian, [0xFF, 0xFE]), ("ISO-8859-1", .utf16BigEndian, [0xFE, 0xFF]),
  ] as [(String, String.Encoding, [UInt8])])
  func fr07_otherEncodingThanDeclared(declared: String, encoding: String.Encoding, mark: [UInt8]) throws {
    let result = try parseFile(declared: declared, "Größe", encoding, mark: mark)
    #expect(rootText(result) == "Größe")
    #expect(result.diagnostics.map(\.code) == ["encodingMismatch"])
    #expect(result.diagnostics.all.first?.severity == .warning)
    #expect(result.diagnostics.all.first?.message.contains("'\(declared)'") == true)
    #expect(result.diagnostics.all.first?.range.start.column == "<?xml version='1.0' encoding=".count)
  }

  @Test("FR-07: A text in ASCII is no UTF-16, although its bytes can be read so", arguments: ["size", "sizes"])
  func fr07_asciiDeclaredAsUTF16(text: String) throws {
    let result = try parseFile(declared: "UTF-16", text, .utf8)
    #expect(rootText(result) == text)
    #expect(result.diagnostics.map(\.code) == ["encodingMismatch"])
  }

  @Test("FR-07: The declared encoding fits to the file", arguments: [
    ("utf-8", .utf8, [], "Größe"), ("UTF-8", .utf8, [0xEF, 0xBB, 0xBF], "Größe"), ("UTF-16", .utf16LittleEndian, [0xFF, 0xFE], "Größe"),
    ("UTF-16", .utf16BigEndian, [0xFE, 0xFF], "Größe"), ("UTF-16LE", .utf16LittleEndian, [0xFF, 0xFE], "Größe"),
    ("UTF-32", .utf32BigEndian, [0, 0, 0xFE, 0xFF], "Größe"), ("ISO-8859-1", .utf8, [], "size"), ("US-ASCII", .utf8, [], "size"),
  ] as [(String, String.Encoding, [UInt8], String)])
  func fr07_declaredEncodingFits(declared: String, encoding: String.Encoding, mark: [UInt8], text: String) throws {
    let result = try parseFile(declared: declared, text, encoding, mark: mark)
    #expect(rootText(result) == text)
    #expect(result.diagnostics.map(\.message) == [])
  }

  @Test("FR-06, FR-07: Bytes that do not fit to the declared encoding either", arguments: ["UTF-8", "US-ASCII", "foo", "UTF-16"])
  func fr07_neitherUTF8NorDeclared(declared: String) throws {
    var url: URL?
    let error = #expect(throws: SourceFileError.self) { _ = try parseFile(declared: declared, "Größe", .isoLatin1) }
    if case .invalidEncoding(let file) = error { url = file }
    #expect(url != nil)
  }

  @Test("FR-07: A text in memory has no encoding that could differ")
  func fr07_textInMemory() {
    #expect(parser.parse("<?xml version='1.0' encoding='UTF-16'?><root>Größe</root>").diagnostics.isEmpty)
  }

  // MARK: - FR-08: No BOM and no XML declaration defaults to UTF-8

  @Test("FR-08: An XML file with no BOM and no XML declaration defaults to UTF-8 encoding")
  func fr08_defaultsToUtf8() throws {
    let xml = "<root>No declaration</root>"
    let url = try makeTempFile(contents: Data(xml.utf8))
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    if case .document(_, _, _, let root, _) = result.value {
      if case .element(_, let localName, _, _, _) = root {
        #expect(localName == "root")
      }
    }
  }

  // MARK: - FR-09: File with only BOM and no content produces empty document error

  @Test("FR-09: A file containing only a BOM and no other content produces an appropriate error (empty document)")
  func fr09_bomOnlyFileProducesError() throws {
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    let url = try makeTempFile(contents: Data(bom))
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    // Should produce an empty document error
    #expect(result.hasErrors)
    #expect(result.value == nil || {
      if case .document(_, _, _, let root, _) = result.value {
        return root == nil
      }
      return true
    }())
  }
}
