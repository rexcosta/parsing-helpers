public struct SqlTrivia: Sendable, Equatable, Codable {
  public enum Piece: Sendable, Equatable, Codable {
    case whitespace(String)
    case singleLineComment(String)
    case blockComment(String)
    case newline(String)
  }

  public let pieces: [Piece]

  public init(pieces: [Piece] = []) {
    self.pieces = pieces
  }

  public static let empty = SqlTrivia(pieces: [])

  public var isEmpty: Bool { pieces.isEmpty }

  /// Concatenate the raw text of all trivia pieces.
  public var text: String {
    pieces.map { piece in
      switch piece {
      case .whitespace(let s): return s
      case .singleLineComment(let s): return s
      case .blockComment(let s): return s
      case .newline(let s): return s
      }
    }.joined()
  }
}
