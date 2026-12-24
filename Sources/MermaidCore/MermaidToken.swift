import ParserCore

/// A single token produced by the Mermaid lexer.
///
/// Conforms to `TokenProtocol` from ParserCore. Each token records the kind,
/// the exact source lexeme, and the source range where it appears.
public struct MermaidToken: TokenProtocol, Sendable, Equatable, Codable {
  /// The token kind, determining how this token is interpreted.
  public let kind: MermaidTokenKind

  /// The exact source text that produced this token.
  public let lexeme: String

  /// The source range (start and end positions) of this token.
  public let range: SourceRange

  // MARK: - TokenProtocol

  /// The literal text of this token (same as `lexeme`).
  public var literal: String { lexeme }

  /// Whether this token marks the end of input.
  public var isEOF: Bool {
    if case .eof = kind { return true }
    return false
  }

  // MARK: - Initializer

  public init(kind: MermaidTokenKind, lexeme: String, range: SourceRange) {
    self.kind = kind
    self.lexeme = lexeme
    self.range = range
  }
}

package extension MermaidToken {
  /// An identifier or a keyword.
  var isWord: Bool {
    switch kind {
    case .arrow, .classArrowInherit, .classArrowRealization, .classArrowComposition, .classArrowAggregation,
      .erCardZeroOrOneRight, .erCardZeroOrMoreRight:
      false // `x--x`, `o--`, `o{`
    default:
      lexeme.unicodeScalars.first?.isIdentifierStart ?? false
    }
  }

  /// Whether this token, directly behind a part of a name, belongs to the name too, as `.` and `1` in `a.1`.
  var isPartOfName: Bool {
    switch kind {
    case .integerLiteral, .floatLiteral, .colorLiteral, .minus, .plus, .asterisk, .hash, .dollar: true
    case .unknown: lexeme != "<"
    default: isWord
    }
  }
}

package extension Array where Element == MermaidToken {
  /// These tokens with an `.eof` at the end. The lexer always adds one, but a caller may have left it out. Then a
  /// parser would see the last token again and again, and a loop that waits for the next one would never end.
  var endingWithEOF: [MermaidToken] {
    if last?.isEOF == true { return self }
    let end = last?.range.end ?? .zero
    return self + [MermaidToken(kind: .eof, lexeme: "", range: SourceRange(start: end, end: end))]
  }
}
