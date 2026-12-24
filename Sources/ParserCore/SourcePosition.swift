import Foundation

public struct SourcePosition: Sendable, Equatable, Hashable, Comparable, Codable, CustomStringConvertible {
  public let offset: Int
  public let line: Int
  public let column: Int

  public init(offset: Int, line: Int, column: Int) {
    self.offset = offset
    self.line = line
    self.column = column
  }

  public static let zero = SourcePosition(offset: 0, line: 0, column: 0)

  public var description: String {
    "\(line + 1):\(column + 1)"
  }

  public static func < (lhs: SourcePosition, rhs: SourcePosition) -> Bool {
    lhs.offset < rhs.offset
  }
}
