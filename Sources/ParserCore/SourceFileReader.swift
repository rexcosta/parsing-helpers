import Foundation

public struct SourceFileReader: Sendable {
  /// The signs that can stand at the beginning of a file. That of UTF-32 comes first, because that of UTF-16 is a part of it.
  private static let marks: [(bytes: [UInt8], encoding: String.Encoding)] = [
    ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian), ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
    ([0xFF, 0xFE], .utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian), ([0xEF, 0xBB, 0xBF], .utf8),
  ]

  public init() {}

  /// Reads a whole file.
  ///
  /// - Parameter encoding: How the bytes are read. Nil means as the byte order mark says, or as UTF-8 without one.
  /// - Returns: The text without the byte order mark of its encoding. It is stored as UTF-8, whatever the encoding of the file is.
  public func read(at url: URL, encoding: String.Encoding? = nil) throws -> String {
    try check(url)
    guard let data = try? Data(contentsOf: url) else { throw SourceFileError.readFailed(url) }
    let mark = Self.marks.first { data.starts(with: $0.bytes) && $0.encoding == encoding ?? $0.encoding }
    let bytes = Data(data.dropFirst(mark?.bytes.count ?? 0))
    guard var text = String(data: bytes, encoding: encoding ?? mark?.encoding ?? .utf8) else { throw SourceFileError.invalidEncoding(url) }
    text.makeContiguousUTF8() // Foundation stores some as UTF-16, and there the way to a byte is long
    return text
  }

  /// Reads a file part by part.
  ///
  /// - Returns: The first part, the encoding that its byte order mark names, and a function for the next part. It gives no bytes
  ///   at the end of the file.
  package func parts(
    of url: URL, size: Int
  ) throws -> (first: Data, encoding: String.Encoding?, next: @Sendable () throws -> Data) {
    try check(url)
    guard let file = try? FileHandle(forReadingFrom: url), let first = try? file.read(upToCount: size) ?? Data() else {
      throw SourceFileError.readFailed(url)
    }
    let mark = Self.marks.first { first.starts(with: $0.bytes) }
    // Without a pool of its own, each part would stay in memory until the task ends.
    return (first, mark?.encoding, { try autoreleasepool { try file.read(upToCount: size) ?? Data() } })
  }

  /// Throws if the file is missing or may not be read. A URL that is no file URL names no file, so nothing is opened, not on the network either.
  private func check(_ url: URL) throws {
    guard url.isFileURL else { throw SourceFileError.fileNotFound(url) }
    guard access(url.path, R_OK) != 0 else { return }
    throw errno == EACCES || errno == EPERM ? SourceFileError.permissionDenied(url) : .fileNotFound(url)
  }
}
