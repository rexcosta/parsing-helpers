import ParserCore

struct YamlLexer: Sendable {
  let source: String
  private let utf8: String.UTF8View
  private var index: String.UTF8View.Index
  private var offset: Int
  private var line: Int
  private var column: Int
  var diagnostics: DiagnosticCollection
  private var flowLevel: Int // > 0 when inside { } or [ ]

  init(_ source: String) {
    self.source = source
    self.utf8 = source.utf8
    self.index = source.utf8.startIndex
    self.offset = 0
    self.line = 0
    self.column = 0
    self.diagnostics = DiagnosticCollection()
    self.flowLevel = 0
  }

  mutating func tokenize() -> [YamlToken] {
    var tokens: [YamlToken] = []

    while !isAtEnd {
      let token = scanToken()
      tokens.append(token)
      if token.kind == .eof { break }
    }

    if tokens.last?.kind != .eof {
      tokens.append(makeToken(.eof, literal: "", start: currentPosition))
    }
    return tokens
  }

  // MARK: - Main Scanner

  private mutating func scanToken() -> YamlToken {
    guard !isAtEnd else {
      return makeToken(.eof, literal: "", start: currentPosition)
    }

    let start = currentPosition
    let c = peek()

    // Newline
    if c == UInt8(ascii: "\n") {
      advance()
      return makeToken(.newline, literal: "\n", start: start)
    }
    if c == UInt8(ascii: "\r") {
      advance()
      if !isAtEnd && peek() == UInt8(ascii: "\n") { advance() }
      return makeToken(.newline, literal: "\r\n", start: start)
    }

    // Whitespace (spaces and tabs, not newlines)
    if c == UInt8(ascii: " ") || c == UInt8(ascii: "\t") {
      return scanWhitespace(start: start)
    }

    // Comment
    if c == UInt8(ascii: "#") {
      return scanComment(start: start)
    }

    // Document markers
    if column == 0 && c == UInt8(ascii: "-") && remainingStartsWith("---") && (peekAt(3) == nil || isWhitespaceOrNewline(peekAt(3)!)) {
      advance(); advance(); advance()
      return makeToken(.documentStart, literal: "---", start: start)
    }
    if column == 0 && c == UInt8(ascii: ".") && remainingStartsWith("...") && (peekAt(3) == nil || isWhitespaceOrNewline(peekAt(3)!)) {
      advance(); advance(); advance()
      return makeToken(.documentEnd, literal: "...", start: start)
    }

    // Flow indicators
    if c == UInt8(ascii: "{") {
      advance(); flowLevel += 1
      return makeToken(.flowMappingStart, literal: "{", start: start)
    }
    if c == UInt8(ascii: "}") {
      advance(); flowLevel = max(0, flowLevel - 1)
      return makeToken(.flowMappingEnd, literal: "}", start: start)
    }
    if c == UInt8(ascii: "[") {
      advance(); flowLevel += 1
      return makeToken(.flowSequenceStart, literal: "[", start: start)
    }
    if c == UInt8(ascii: "]") {
      advance(); flowLevel = max(0, flowLevel - 1)
      return makeToken(.flowSequenceEnd, literal: "]", start: start)
    }
    if c == UInt8(ascii: ",") && flowLevel > 0 {
      advance()
      return makeToken(.comma, literal: ",", start: start)
    }

    // Mapping value indicator
    if c == UInt8(ascii: ":") && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!) || flowLevel > 0) {
      advance()
      return makeToken(.mappingValue, literal: ":", start: start)
    }

    // Sequence entry indicator (block only)
    if c == UInt8(ascii: "-") && flowLevel == 0 && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!)) {
      advance()
      return makeToken(.sequenceEntry, literal: "-", start: start)
    }

    // Block scalar indicators
    if c == UInt8(ascii: "|") && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!) || peekAt(1) == UInt8(ascii: "+") || peekAt(1) == UInt8(ascii: "-")) {
      return scanBlockScalar(start: start, style: .literal)
    }
    if c == UInt8(ascii: ">") && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!) || peekAt(1) == UInt8(ascii: "+") || peekAt(1) == UInt8(ascii: "-")) {
      return scanBlockScalar(start: start, style: .folded)
    }

    // Anchor
    if c == UInt8(ascii: "&") {
      return scanAnchorOrAlias(start: start, kind: .anchor)
    }

    // Alias
    if c == UInt8(ascii: "*") {
      return scanAnchorOrAlias(start: start, kind: .alias)
    }

    // Quoted strings
    if c == UInt8(ascii: "'") {
      return scanSingleQuotedString(start: start)
    }
    if c == UInt8(ascii: "\"") {
      return scanDoubleQuotedString(start: start)
    }

    // Plain scalar (everything else)
    return scanPlainScalar(start: start)
  }

  // MARK: - Scanning helpers

  private mutating func scanWhitespace(start: SourcePosition) -> YamlToken {
    var text = ""
    while !isAtEnd {
      let c = peek()
      if c == UInt8(ascii: " ") || c == UInt8(ascii: "\t") {
        text.append(Character(UnicodeScalar(c)))
        advance()
      } else {
        break
      }
    }
    return makeToken(.whitespace, literal: text, start: start)
  }

  private mutating func scanComment(start: SourcePosition) -> YamlToken {
    var text = ""
    while !isAtEnd && peek() != UInt8(ascii: "\n") && peek() != UInt8(ascii: "\r") {
      text.append(Character(UnicodeScalar(peek())))
      advance()
    }
    return makeToken(.comment, literal: text, start: start)
  }

  private mutating func scanAnchorOrAlias(start: SourcePosition, kind: YamlTokenKind) -> YamlToken {
    advance() // skip & or *
    var name = ""
    while !isAtEnd {
      let c = peek()
      if isWhitespaceOrNewline(c) || c == UInt8(ascii: ",") || c == UInt8(ascii: "}") ||
         c == UInt8(ascii: "]") || c == UInt8(ascii: ":") || c == UInt8(ascii: "#") {
        break
      }
      name.append(Character(UnicodeScalar(c)))
      advance()
    }
    let prefix = kind == .anchor ? "&" : "*"
    return makeToken(kind, literal: prefix + name, start: start, stringValue: name)
  }

  private mutating func scanSingleQuotedString(start: SourcePosition) -> YamlToken {
    advance() // skip opening '
    var value = ""
    var literal = "'"
    while !isAtEnd {
      let c = peek()
      if c == UInt8(ascii: "'") {
        advance()
        literal.append("'")
        // Escaped single quote ('')
        if !isAtEnd && peek() == UInt8(ascii: "'") {
          value.append("'")
          literal.append("'")
          advance()
        } else {
          return makeToken(.singleQuotedScalar, literal: literal, start: start, stringValue: value)
        }
      } else {
        value.append(Character(UnicodeScalar(c)))
        literal.append(Character(UnicodeScalar(c)))
        advance()
      }
    }
    diagnostics.append(.error("Unterminated single-quoted string", at: SourceRange(start: start, end: currentPosition), code: YamlDiagnosticCode.unterminatedString.rawValue))
    return makeToken(.singleQuotedScalar, literal: literal, start: start, stringValue: value)
  }

  private mutating func scanDoubleQuotedString(start: SourcePosition) -> YamlToken {
    advance() // skip opening "
    var value = ""
    var literal = "\""
    while !isAtEnd {
      let c = peek()
      if c == UInt8(ascii: "\"") {
        advance()
        literal.append("\"")
        return makeToken(.doubleQuotedScalar, literal: literal, start: start, stringValue: value)
      } else if c == UInt8(ascii: "\\") {
        advance()
        literal.append("\\")
        if !isAtEnd {
          let escaped = peek()
          literal.append(Character(UnicodeScalar(escaped)))
          advance()
          switch escaped {
          case UInt8(ascii: "n"): value.append("\n")
          case UInt8(ascii: "t"): value.append("\t")
          case UInt8(ascii: "\\"): value.append("\\")
          case UInt8(ascii: "\""): value.append("\"")
          case UInt8(ascii: "/"): value.append("/")
          case UInt8(ascii: "r"): value.append("\r")
          case UInt8(ascii: "0"): value.append("\0")
          default:
            value.append("\\")
            value.append(Character(UnicodeScalar(escaped)))
          }
        }
      } else {
        value.append(Character(UnicodeScalar(c)))
        literal.append(Character(UnicodeScalar(c)))
        advance()
      }
    }
    diagnostics.append(.error("Unterminated double-quoted string", at: SourceRange(start: start, end: currentPosition), code: YamlDiagnosticCode.unterminatedString.rawValue))
    return makeToken(.doubleQuotedScalar, literal: literal, start: start, stringValue: value)
  }

  private mutating func scanBlockScalar(start: SourcePosition, style: BlockScalarStyle) -> YamlToken {
    let kind: YamlTokenKind = style == .literal ? .literalBlockScalar : .foldedBlockScalar
    advance() // skip | or >

    // Optional chomping indicator (+ or -)
    var headerLiteral = style == .literal ? "|" : ">"
    if !isAtEnd && (peek() == UInt8(ascii: "+") || peek() == UInt8(ascii: "-")) {
      headerLiteral.append(Character(UnicodeScalar(peek())))
      advance()
    }

    // Skip to end of header line
    while !isAtEnd && peek() != UInt8(ascii: "\n") && peek() != UInt8(ascii: "\r") {
      let c = peek()
      if c == UInt8(ascii: "#") {
        // Comment after header
        while !isAtEnd && peek() != UInt8(ascii: "\n") && peek() != UInt8(ascii: "\r") { advance() }
        break
      }
      headerLiteral.append(Character(UnicodeScalar(c)))
      advance()
    }

    // Skip the newline after header
    if !isAtEnd && peek() == UInt8(ascii: "\n") {
      advance()
    } else if !isAtEnd && peek() == UInt8(ascii: "\r") {
      advance()
      if !isAtEnd && peek() == UInt8(ascii: "\n") { advance() }
    }

    // Determine block indentation from first non-empty line
    var blockIndent = -1
    var content = ""
    var literal = headerLiteral

    let savedIndex = index
    let savedOffset = offset
    let savedLine = line
    let savedColumn = column

    // Peek ahead to find indent
    while !isAtEnd {
      var lineIndent = 0
      while !isAtEnd && peek() == UInt8(ascii: " ") {
        lineIndent += 1
        advance()
      }
      if isAtEnd || peek() == UInt8(ascii: "\n") || peek() == UInt8(ascii: "\r") {
        // Empty line — skip
        if !isAtEnd && peek() == UInt8(ascii: "\n") { advance() }
        else if !isAtEnd && peek() == UInt8(ascii: "\r") {
          advance()
          if !isAtEnd && peek() == UInt8(ascii: "\n") { advance() }
        }
        continue
      }
      blockIndent = lineIndent
      break
    }

    // Restore position
    index = savedIndex
    offset = savedOffset
    line = savedLine
    column = savedColumn

    if blockIndent <= 0 {
      return makeToken(kind, literal: literal, start: start, stringValue: "")
    }

    // Scan block content
    while !isAtEnd {
      // Count leading spaces
      var lineIndent = 0
      while !isAtEnd && peek() == UInt8(ascii: " ") && lineIndent < blockIndent {
        lineIndent += 1
        advance()
      }

      // Check if line has less indent than block (end of block)
      if !isAtEnd && peek() != UInt8(ascii: "\n") && peek() != UInt8(ascii: "\r") && lineIndent < blockIndent {
        // Back up the spaces we consumed
        // This is tricky — for simplicity, we break here
        break
      }

      // Collect rest of line (including extra indent beyond blockIndent)
      while !isAtEnd && peek() != UInt8(ascii: "\n") && peek() != UInt8(ascii: "\r") {
        content.append(Character(UnicodeScalar(peek())))
        advance()
      }

      // Newline
      if !isAtEnd && peek() == UInt8(ascii: "\n") {
        content.append("\n")
        advance()
      } else if !isAtEnd && peek() == UInt8(ascii: "\r") {
        content.append("\n")
        advance()
        if !isAtEnd && peek() == UInt8(ascii: "\n") { advance() }
      }
    }

    literal += "\n" + content
    let trimmed = content.hasSuffix("\n") ? String(content.dropLast()) : content
    return makeToken(kind, literal: literal, start: start, stringValue: trimmed)
  }

  private mutating func scanPlainScalar(start: SourcePosition) -> YamlToken {
    var text = ""
    while !isAtEnd {
      let c = peek()

      // Stop at newlines
      if c == UInt8(ascii: "\n") || c == UInt8(ascii: "\r") { break }

      // Stop at comment preceded by space
      if c == UInt8(ascii: "#") && !text.isEmpty && text.last == " " {
        // Remove trailing space from text
        text = String(text.dropLast())
        break
      }

      // Stop at flow indicators in flow context
      if flowLevel > 0 && (c == UInt8(ascii: ",") || c == UInt8(ascii: "}") || c == UInt8(ascii: "]")) {
        break
      }

      // Stop at colon followed by whitespace (mapping value)
      if c == UInt8(ascii: ":") && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!) || (flowLevel > 0 && (peekAt(1) == UInt8(ascii: ",") || peekAt(1) == UInt8(ascii: "}") || peekAt(1) == UInt8(ascii: "]")))) {
        break
      }

      text.append(Character(UnicodeScalar(c)))
      advance()
    }

    // Trim trailing whitespace
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    return makeToken(.plainScalar, literal: text, start: start, stringValue: trimmed)
  }

  // MARK: - Position Helpers

  private var isAtEnd: Bool { index >= utf8.endIndex }

  private func isAtEnd(offset off: Int) -> Bool {
    var idx = index
    for _ in 0..<off {
      guard idx < utf8.endIndex else { return true }
      idx = utf8.index(after: idx)
    }
    return idx >= utf8.endIndex
  }

  private func peek() -> UInt8 { utf8[index] }

  private func peekAt(_ off: Int) -> UInt8? {
    var idx = index
    for _ in 0..<off {
      guard idx < utf8.endIndex else { return nil }
      idx = utf8.index(after: idx)
    }
    guard idx < utf8.endIndex else { return nil }
    return utf8[idx]
  }

  private mutating func advance() {
    guard index < utf8.endIndex else { return }
    let c = utf8[index]
    if c == UInt8(ascii: "\n") {
      line += 1
      column = 0
    } else {
      column += 1
    }
    offset += 1
    index = utf8.index(after: index)
  }

  private var currentPosition: SourcePosition {
    SourcePosition(offset: offset, line: line, column: column)
  }

  private func makeToken(_ kind: YamlTokenKind, literal: String, start: SourcePosition, stringValue: String? = nil) -> YamlToken {
    YamlToken(
      kind: kind,
      literal: literal,
      range: SourceRange(start: start, end: currentPosition),
      stringValue: stringValue
    )
  }

  private func remainingStartsWith(_ prefix: String) -> Bool {
    var idx = index
    for byte in prefix.utf8 {
      guard idx < utf8.endIndex, utf8[idx] == byte else { return false }
      idx = utf8.index(after: idx)
    }
    return true
  }

  private func isWhitespaceOrNewline(_ c: UInt8) -> Bool {
    c == UInt8(ascii: " ") || c == UInt8(ascii: "\t") || c == UInt8(ascii: "\n") || c == UInt8(ascii: "\r")
  }

  private enum BlockScalarStyle { case literal, folded }
}
