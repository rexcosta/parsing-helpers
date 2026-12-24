// ListItem — List item struct for Markdown parsing.

/// Represents a single item in a Markdown list.
public struct ListItem: Sendable, Equatable, Codable {
  /// The inline content of this list item.
  public let content: [InlineContent]
  /// The start number for ordered list items; `nil` for unordered list items.
  public let startNumber: Int?

  public init(content: [InlineContent], startNumber: Int? = nil) {
    self.content = content
    self.startNumber = startNumber
  }
}
