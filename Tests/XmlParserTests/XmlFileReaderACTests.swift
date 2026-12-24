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
