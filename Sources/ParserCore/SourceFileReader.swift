import Foundation

public struct SourceFileReader: Sendable {

  public init() {}

  public func read(at url: URL) throws -> String {
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw SourceFileError.fileNotFound(url)
    }

    guard FileManager.default.isReadableFile(atPath: url.path) else {
      throw SourceFileError.permissionDenied(url)
    }

    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch {
      throw SourceFileError.fileNotFound(url)
    }

    if data.isEmpty {
      return ""
    }

    // Check for UTF-32 LE BOM (FF FE 00 00) — must be checked BEFORE UTF-16 LE
    if data.count >= 4 && data[data.startIndex] == 0xFF && data[data.startIndex + 1] == 0xFE
        && data[data.startIndex + 2] == 0x00 && data[data.startIndex + 3] == 0x00 {
      let utf32Data = data.dropFirst(4)
      guard let string = String(data: Data(utf32Data), encoding: .utf32LittleEndian) else {
        throw SourceFileError.invalidEncoding(url)
      }
      return string
    }

    // Check for UTF-32 BE BOM (00 00 FE FF)
    if data.count >= 4 && data[data.startIndex] == 0x00 && data[data.startIndex + 1] == 0x00
        && data[data.startIndex + 2] == 0xFE && data[data.startIndex + 3] == 0xFF {
      let utf32Data = data.dropFirst(4)
      guard let string = String(data: Data(utf32Data), encoding: .utf32BigEndian) else {
        throw SourceFileError.invalidEncoding(url)
      }
      return string
    }

    // Check for UTF-16 LE BOM (FF FE)
    if data.count >= 2 && data[data.startIndex] == 0xFF && data[data.startIndex + 1] == 0xFE {
      let utf16Data = data.dropFirst(2)
      guard let string = String(data: Data(utf16Data), encoding: .utf16LittleEndian) else {
        throw SourceFileError.invalidEncoding(url)
      }
      return string
    }

    // Check for UTF-16 BE BOM (FE FF)
    if data.count >= 2 && data[data.startIndex] == 0xFE && data[data.startIndex + 1] == 0xFF {
      let utf16Data = data.dropFirst(2)
      guard let string = String(data: Data(utf16Data), encoding: .utf16BigEndian) else {
        throw SourceFileError.invalidEncoding(url)
      }
      return string
    }

    var bytes = data
    // Strip UTF-8 BOM if present
    if bytes.count >= 3 && bytes[bytes.startIndex] == 0xEF && bytes[bytes.startIndex + 1] == 0xBB && bytes[bytes.startIndex + 2] == 0xBF {
      bytes = bytes.dropFirst(3)
    }

    if bytes.isEmpty {
      return ""
    }

    guard let string = String(data: bytes, encoding: .utf8) else {
      throw SourceFileError.invalidEncoding(url)
    }

    return string
  }
}
