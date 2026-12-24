import ParserCore

/// Machine-readable diagnostic codes for Mermaid parsing errors, warnings, and info.
///
/// Each case maps to a string code used in `Diagnostic.code`.
public enum MermaidDiagnosticCode: String, Sendable, Equatable, Codable {
  /// Unknown diagram type (no valid declaration found).
  case unknownDiagramType
  /// Empty input (no tokens or only EOF).
  case emptyInput
  /// Unexpected token encountered during parsing.
  case unexpectedToken
  /// Expected a specific token that was not found.
  case expectedToken
  /// Duplicate node identifier in flowchart.
  case duplicateNodeId
  /// Reference to an undefined node.
  case undefinedNodeReference
  /// Duplicate participant declaration in sequence diagram.
  case duplicateParticipant
  /// Invalid arrow type for the current diagram context.
  case invalidArrowType
  /// Unclosed block (subgraph, loop, etc.).
  case unclosedBlock
  /// Invalid nesting of blocks.
  case invalidNesting
  /// Blocks nested too deeply to parse.
  case depthLimitExceeded
  /// Deprecated syntax usage.
  case deprecatedSyntax
  /// Invalid direction modifier.
  case invalidDirection
  /// Unrecognized token in the input.
  case unknownToken
  /// Fatal error (no diagram content, unrecoverable).
  case fatalError
  /// Syntax error during parsing.
  case syntaxError
  /// Semantic error (valid syntax but invalid meaning).
  case semanticError
  /// A kind of diagram that can be read but not drawn.
  case unsupportedDiagram
}
