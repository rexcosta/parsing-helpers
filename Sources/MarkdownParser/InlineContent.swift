// InlineContent — Inline content enum for Markdown parsing.

/// Represents inline-level content within a Markdown block element.
public indirect enum InlineContent: Sendable, Equatable, Codable {
  case text(String)
  case bold([InlineContent])
  case italic([InlineContent])
  case strikethrough([InlineContent])
  case code(String)
  case link(text: [InlineContent], url: String)
  case image(alt: [InlineContent], url: String)
  case hardBreak
}
