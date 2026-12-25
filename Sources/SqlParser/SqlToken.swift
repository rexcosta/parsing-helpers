import ParserCore

public struct SqlToken: TokenProtocol, Sendable, Equatable, Codable {
  public let kind: SqlTokenKind
  public let text: String              // Raw source text (excluding trivia)
  public let range: SourceRange        // Range of `text` in source
  public let leadingTrivia: SqlTrivia
  public let trailingTrivia: SqlTrivia

  public init(
    kind: SqlTokenKind,
    text: String,
    range: SourceRange,
    leadingTrivia: SqlTrivia = .empty,
    trailingTrivia: SqlTrivia = .empty
  ) {
    self.kind = kind
    self.text = text
    self.range = range
    self.leadingTrivia = leadingTrivia
    self.trailingTrivia = trailingTrivia
  }

  // MARK: - TokenProtocol

  public var literal: String { text }

  public var isEOF: Bool {
    if case .eof = kind { return true }
    return false
  }

  /// The word in capital letters, or "" if the token is none or stands in quotes.
  var word: String {
    switch kind {
    case .keyword(let word): word
    case .identifier(let name): name.uppercased()
    default: ""
    }
  }

  /// Full text including trivia, for round-trip reconstruction.
  public var fullText: String {
    leadingTrivia.text + text + trailingTrivia.text
  }
}
