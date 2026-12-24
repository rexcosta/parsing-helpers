// TableTypes — Table-related types for Markdown parsing.

/// Represents a single cell in a Markdown table.
public struct TableCell: Sendable, Equatable, Codable {
  /// The inline content of this table cell.
  public let content: [InlineContent]

  public init(content: [InlineContent]) {
    self.content = content
  }
}

/// Represents the alignment of a column in a Markdown table.
public enum TableAlignment: String, Sendable, Equatable, Codable {
  case left
  case center
  case right
  case none
}
