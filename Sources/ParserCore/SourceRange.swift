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

  public func substring(from source: String) -> String {
    let utf8 = source.utf8
    let startIndex = utf8.index(utf8.startIndex, offsetBy: start.offset)
    let endIndex = utf8.index(utf8.startIndex, offsetBy: end.offset)
    return String(utf8[startIndex..<endIndex])!
  }
}
