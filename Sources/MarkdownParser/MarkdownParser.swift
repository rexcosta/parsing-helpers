// MarkdownParser — Public API for two-phase Markdown parsing.

import Foundation
import ParserCore

/// A CommonMark-ish Markdown parser with two-phase parsing (block-level then inline).
///
/// Produces `[MarkdownBlock]` directly. Does not conform to `ParserProtocol` because
/// it does not produce tokens or AST in the ParserCore sense.
public struct MarkdownParser: StreamableParserProtocol, Sendable {

  public init() {}

  /// Parse a Markdown source string into an array of block elements.
  /// Never throws; degrades gracefully to `.text` for unrecognized content.
  public func parse(_ source: String) -> [MarkdownBlock] {
    let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
                           .replacingOccurrences(of: "\r", with: "\n")
    return MarkdownBlockParser(stack: StackLimit()).parse(normalized)
  }

  /// Parse a Markdown source string, yielding block elements as an `AsyncStream`.
  /// Produces the same sequence as `parse(_:)` but yields each element individually.
  public func parseStream(_ source: String) -> AsyncStream<MarkdownBlock> {
    let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
                           .replacingOccurrences(of: "\r", with: "\n")
    return AsyncStream { continuation in
      let blocks = MarkdownBlockParser(stack: StackLimit()).parse(normalized)
      for block in blocks {
        continuation.yield(block)
      }
      continuation.finish()
    }
  }

  /// Parse a string for inline content only.
  /// Useful for parsing inline formatting within a known context.
  public func parseInline(_ text: String) -> [InlineContent] {
    MarkdownInlineParser(stack: StackLimit()).parse(text)
  }

  /// Parse a Markdown file at the given URL.
  /// Throws `SourceFileError` if the file cannot be read.
  public func parseFile(at url: URL) throws -> [MarkdownBlock] {
    let reader = SourceFileReader()
    let source = try reader.read(at: url)
    return parse(source)
  }
}
