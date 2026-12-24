/// A parser that can yield its output one element at a time.
///
/// Standalone on purpose: it does not refine `ParserProtocol`, so parsers
/// without tokens or an AST (CSV, Markdown) can adopt it.
public protocol StreamableParserProtocol: Sendable {
  associatedtype StreamElement: Sendable

  func parseStream(_ source: String) -> AsyncStream<StreamElement>
}
