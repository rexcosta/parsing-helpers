import ParserCore

struct JsonLexer: Sendable {
  let source: String
  var diagnostics: DiagnosticCollection

  var utf8: String.UTF8View
  var index: String.UTF8View.Index
  var offset: Int
  var line: Int
  var column: Int

  init(_ source: String) {
    var source = source
    source.makeContiguousUTF8() // `NSString` can give UTF-16, and there the way to a byte is long
    self.source = source
    self.diagnostics = DiagnosticCollection()
    self.utf8 = source.utf8
    self.index = source.utf8.startIndex
    self.offset = 0
    self.line = 0
    self.column = 0
  }

  mutating func tokenize() -> [JsonToken] {
    var tokens: [JsonToken] = []

    while !isAtEnd {
      skipWhitespace()
      guard !isAtEnd else { break }

      let token = scanNextToken()
      tokens.append(token)
    }

    let eofPos = currentPosition()
    let eofRange = SourceRange(start: eofPos, end: eofPos)
    tokens.append(JsonToken(
      kind: .eof, literal: "", range: eofRange
    ))

    return tokens
  }

  private mutating func scanNextToken() -> JsonToken {
    let char = currentByte

    if let structural = structuralTokenKind(for: char) {
      return makeStructuralToken(structural.kind, literal: structural.literal)
    }

    switch char {
    case UInt8(ascii: "\""):
      return scanString()
    case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"):
      return scanNumber()
    case UInt8(ascii: "+"):
      return scanLeadingPlus()
    default:
      return isWordByte(char) ? scanWord(from: currentPosition()) : scanUnknown()
    }
  }

  private func structuralTokenKind(
    for byte: UInt8
  ) -> (kind: JsonTokenKind, literal: String)? {
    switch byte {
    case UInt8(ascii: "{"): return (.leftBrace, "{")
    case UInt8(ascii: "}"): return (.rightBrace, "}")
    case UInt8(ascii: "["): return (.leftBracket, "[")
    case UInt8(ascii: "]"): return (.rightBracket, "]")
    case UInt8(ascii: ":"): return (.colon, ":")
    case UInt8(ascii: ","): return (.comma, ",")
    default: return nil
    }
  }

  // MARK: - Position Helpers

  var isAtEnd: Bool {
    index >= utf8.endIndex
  }

  var currentByte: UInt8 {
    utf8[index]
  }

  func currentPosition() -> SourcePosition {
    SourcePosition(offset: offset, line: line, column: column)
  }

  mutating func advance() {
    guard !isAtEnd else { return }
    let byte = utf8[index]
    index = utf8.index(after: index)
    offset += 1
    if byte == UInt8(ascii: "\n") {
      line += 1
      column = 0
    } else if byte == UInt8(ascii: "\r") {
      // Check for \r\n
      if !isAtEnd && utf8[index] == UInt8(ascii: "\n") {
        index = utf8.index(after: index)
        offset += 1
      }
      line += 1
      column = 0
    } else {
      column += 1
    }
  }

  mutating func advanceSimple() {
    guard !isAtEnd else { return }
    index = utf8.index(after: index)
    offset += 1
    column += 1
  }

  func peek() -> UInt8? {
    guard !isAtEnd else { return nil }
    return utf8[index]
  }

  func peekNext() -> UInt8? {
    guard !isAtEnd else { return nil }
    let next = utf8.index(after: index)
    guard next < utf8.endIndex else { return nil }
    return utf8[next]
  }

  // MARK: - Whitespace

  private mutating func skipWhitespace() {
    while !isAtEnd {
      let byte = currentByte
      switch byte {
      case UInt8(ascii: " "), UInt8(ascii: "\t"):
        advanceSimple()
      case UInt8(ascii: "\n"):
        index = utf8.index(after: index)
        offset += 1
        line += 1
        column = 0
      case UInt8(ascii: "\r"):
        index = utf8.index(after: index)
        offset += 1
        // Check for \r\n
        if !isAtEnd && utf8[index] == UInt8(ascii: "\n") {
          index = utf8.index(after: index)
          offset += 1
        }
        line += 1
        column = 0
      default:
        return
      }
    }
  }

  // MARK: - Structural Tokens

  mutating func makeStructuralToken(
    _ kind: JsonTokenKind, literal: String
  ) -> JsonToken {
    let start = currentPosition()
    advanceSimple()
    let end = currentPosition()
    return JsonToken(
      kind: kind, literal: literal,
      range: SourceRange(start: start, end: end)
    )
  }
}
