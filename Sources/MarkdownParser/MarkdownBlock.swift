// MarkdownBlock — Block-level element enum for Markdown parsing.

/// Represents a block-level element in a parsed Markdown document.
public indirect enum MarkdownBlock: Sendable, Equatable, Codable {
  case heading(level: Int, content: [InlineContent])
  case paragraph([InlineContent])
  case codeBlock(language: String?, code: String)
  case blockquote([MarkdownBlock])
  case unorderedList([ListItem])
  case orderedList([ListItem])
  case table(header: [TableCell], alignments: [TableAlignment], rows: [[TableCell]])
  case horizontalRule
  case html(String)
  case blank
}
