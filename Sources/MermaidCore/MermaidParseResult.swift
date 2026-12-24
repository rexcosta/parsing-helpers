import ParserCore

/// The result of parsing a Mermaid diagram.
///
/// Contains the parsed diagram AST (if successful), all tokens produced by the lexer,
/// and any diagnostics collected during lexing and parsing.
///
/// Note: This type deliberately does not conform to `ParseResultProtocol` because the
/// Mermaid parser has a different shape — it produces a `Diagram` enum instead of
/// separate `value` and `ast` properties.
public struct MermaidParseResult: Sendable, Equatable, Codable {
  /// The parsed diagram AST. Nil if parsing failed fatally (unknown diagram type, empty input).
  public let diagram: Diagram?
  /// All tokens produced by the lexer.
  public let tokens: [MermaidToken]
  /// All diagnostics (errors, warnings, info) collected during lexing and parsing.
  public let diagnostics: DiagnosticCollection
  /// Whether the parse result is valid (no error-severity diagnostics).
  public var isValid: Bool { !diagnostics.hasErrors }

  public init(diagram: Diagram?, tokens: [MermaidToken], diagnostics: DiagnosticCollection) {
    self.diagram = diagram
    self.tokens = tokens
    self.diagnostics = diagnostics
  }
}
