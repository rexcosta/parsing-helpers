import Foundation

public struct SourceRange: Sendable, Equatable, Hashable, Codable {
  public let start: SourcePosition
  public let end: SourcePosition

  public init(start: SourcePosition, end: SourcePosition) {
    self.start = start
    self.end = end
  }

  public static let empty = SourceRange(start: .zero, end: .zero)

  public var length: Int {
    end.offset - start.offset
  }

  public var isEmpty: Bool {
    start.offset == end.offset
  }

  public func contains(_ position: SourcePosition) -> Bool {
    position.offset >= start.offset && position.offset < end.offset
  }

  public func overlaps(_ other: SourceRange) -> Bool {
    start.offset < other.end.offset && other.start.offset < end.offset
  }

  public func union(_ other: SourceRange) -> SourceRange {
    let newStart = start.offset <= other.start.offset ? start : other.start
    let newEnd = end.offset >= other.end.offset ? end : other.end
    return SourceRange(start: newStart, end: newEnd)
  }

  public func intersection(_ other: SourceRange) -> SourceRange? {
    let newStartOffset = max(start.offset, other.start.offset)
    let newEndOffset = min(end.offset, other.end.offset)
    guard newStartOffset < newEndOffset else { return nil }
    let newStart = start.offset >= other.start.offset ? start : other.start
    let newEnd = end.offset <= other.end.offset ? end : other.end
    return SourceRange(start: newStart, end: newEnd)
  }

  /// The text between `start` and `end`.
  ///
  /// It also takes a range that does not fit the text, for example one of an older version of it:
  /// - An offset inside a character stands for the start of that character, as it does in Swift's own strings. So ranges
  ///   side by side give the whole text, with nothing missing and nothing twice, and the result never has a character
  ///   that is not in the text.
  /// - An offset before the text stands for its start, and one behind the text for its end.
  /// - If `end` is before `start`, the result is empty.
  ///
  /// For many ranges of one text from `NSString`, such as that of a text view, keep the text in a constant. It can be stored as
  /// UTF-16. Then the first call goes through all of it, and only the next ones for the same string are fast.
  public func substring(from source: String) -> String {
    let utf8 = source.utf8
    let first = max(start.offset, 0), last = max(end.offset, first)
    guard source.isContiguousUTF8 else {
      // `NSString` can give UTF-16, and there the way to a byte is long. Swift keeps the UTF-8 that it makes for `span`.
      let bytes = utf8.span
      let characters = Self.startOfCharacter(first, in: bytes)..<Self.startOfCharacter(last, in: bytes)
      return bytes.extracting(characters).withUnsafeBufferPointer { String(decoding: $0, as: UTF8.self) }
    }
    let startIndex = utf8.index(utf8.startIndex, offsetBy: first, limitedBy: utf8.endIndex) ?? utf8.endIndex
    let endIndex = utf8.index(startIndex, offsetBy: last - first, limitedBy: utf8.endIndex) ?? utf8.endIndex
    return String(source[startIndex..<endIndex]) // not a part of `utf8`: that one can end inside a character
  }

  /// Where the character begins that has the byte at `offset`. Behind the text, its end.
  private static func startOfCharacter(_ offset: Int, in bytes: Span<UInt8>) -> Int {
    var start = min(offset, bytes.count)
    while start < bytes.count && bytes[start] & 0xC0 == 0x80 { start -= 1 }
    return start
  }
}
