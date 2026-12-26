import Foundation
import ParserCore
import Testing

/// Files in other encodings than UTF-8, and files that are read part by part.
struct SourceFileEncodingTests {
  private static let marks: [(mark: [UInt8], encoding: String.Encoding)] = [
    ([], .utf8), ([0xEF, 0xBB, 0xBF], .utf8), ([0xFF, 0xFE], .utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian),
    ([0xFF, 0xFE, 0, 0], .utf32LittleEndian), ([0, 0, 0xFE, 0xFF], .utf32BigEndian),
  ]

  /// Runs the code with a file that holds these bytes.
  @discardableResult
  private func withFile<Result>(_ bytes: some Sequence<UInt8>, _ body: (URL) throws -> Result) throws -> Result {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try Data(bytes).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    return try body(url)
  }

  private func read(_ bytes: some Sequence<UInt8>, _ encoding: String.Encoding? = nil) throws -> String {
    try withFile(bytes) { try SourceFileReader().read(at: $0, encoding: encoding) }
  }

  @Test("AC-FIL-005, AC-FIL-012: a byte order mark names the encoding, and is no part of the text", arguments: marks)
  func byteOrderMark(mark: [UInt8], encoding: String.Encoding) throws {
    let text = "Größe\r\n😀"
    #expect(try read(mark + #require(text.data(using: encoding))) == text)
    #expect(try read(mark) == "")
    #expect(try read(mark + #require("a\u{feff}".data(using: encoding))) == "a\u{feff}")
  }

  @Test("AC-FIL-013: with a named encoding, only the byte order mark of this encoding is no part of the text", arguments: [
    (.isoLatin1, [0xF6, 0x78], "öx"), (.isoLatin1, [0xFF, 0xFE], "ÿþ"), (.windowsCP1252, [0x80], "€"), (.isoLatin1, [], ""),
    (.utf16BigEndian, [0, 0x41], "A"), (.utf16BigEndian, [0xFE, 0xFF, 0, 0x41], "A"), (.utf16LittleEndian, [0xFF, 0xFE, 0, 0, 0x41, 0], "\0A"),
    (.utf8, [0xEF, 0xBB, 0xBF, 0x41], "A"),
  ] as [(String.Encoding, [UInt8], String)])
  func namedEncoding(encoding: String.Encoding, bytes: [UInt8], text: String) throws {
    #expect(try read(bytes, encoding) == text)
  }

  @Test("AC-FIL-004: bytes that do not fit to the encoding cannot be read", arguments: [
    (nil, [0x47, 0xF6]), (.utf8, [0xFF, 0xFE, 0x41, 0]), (.ascii, [0xC3, 0xB6]), (.utf32BigEndian, [1, 2, 3, 4]), (nil, [0xFF, 0xFE, 0, 0xD8]),
  ] as [(String.Encoding?, [UInt8])])
  func wrongEncoding(encoding: String.Encoding?, bytes: [UInt8]) throws {
    try withFile(bytes) { url in
      #expect(throws: SourceFileError.invalidEncoding(url)) { try SourceFileReader().read(at: url, encoding: encoding) }
    }
  }

  @Test("AC-FIL-003, AC-FIL-011: what is missing, a folder, and what may not be read have an error each")
  func unreadable() throws {
    let reader = SourceFileReader(), folder = FileManager.default.temporaryDirectory, missing = folder.appending(path: UUID().uuidString)
    for url in [missing, folder] {
      #expect(throws: SourceFileError.fileNotFound(url)) { try reader.read(at: url) }
      #expect(throws: SourceFileError.fileNotFound(url)) { try reader.parts(of: url, size: 8) }
    }
    guard getuid() != 0 else { return } // The administrator may read all files.
    try withFile([0x41]) { url in
      try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
      #expect(throws: SourceFileError.permissionDenied(url)) { try reader.read(at: url) }
      #expect(throws: SourceFileError.permissionDenied(url)) { try reader.parts(of: url, size: 8) }
    }
  }

  @Test("The parts of a file add up to the file, and the first one tells its encoding", arguments: marks)
  func parts(mark: [UInt8], encoding: String.Encoding) throws {
    let bytes = try mark + #require("Größe\r\n😀".data(using: encoding))
    try withFile(bytes) { url in
      for size in [4, 5, 1000] {
        let file = try SourceFileReader().parts(of: url, size: size)
        #expect(file.encoding == (mark.isEmpty ? nil : encoding))
        var all = file.first, last = file.first
        while !last.isEmpty {
          #expect(last.count <= size)
          last = try file.next()
          all += last
        }
        #expect(Array(all) == bytes)
        #expect(try file.next().isEmpty)
      }
    }
    try withFile([]) { url in
      let file = try SourceFileReader().parts(of: url, size: 8)
      #expect(file.first.isEmpty && file.encoding == nil)
      #expect(try file.next().isEmpty)
    }
  }
}
