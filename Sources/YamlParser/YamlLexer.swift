import ParserCore

struct YamlLexer: Sendable {
  /// A place in the source. Columns count bytes, as everywhere in this package.
  private struct Place: Sendable {
    var index: String.Index
    var offset = 0
    var line = 0
    var column = 0

    var position: SourcePosition { SourcePosition(offset: offset, line: line, column: column) }
  }

  private let utf8: String.UTF8View
  private var place: Place
  private(set) var diagnostics = DiagnosticCollection()
  private var flowLevel = 0 // > 0 when inside { } or [ ]

  init(_ source: String) {
    utf8 = source.utf8
    place = Place(index: source.utf8.startIndex)
  }

  mutating func tokenize() -> [YamlToken] {
    var tokens: [YamlToken] = []

    while !isAtEnd { tokens.append(scanToken()) }
    tokens.append(makeToken(.eof, from: place))
    return tokens
  }

  // MARK: - Main Scanner

  private mutating func scanToken() -> YamlToken {
    let start = place
    let c = peek()

    // Newline
    if c == UInt8(ascii: "\n") {
      advance()
      return makeToken(.newline, from: start)
    }
    if c == UInt8(ascii: "\r") {
      advance()
      if !isAtEnd && peek() == UInt8(ascii: "\n") { advance() }
      return makeToken(.newline, from: start)
    }

    // Whitespace (spaces and tabs, not newlines)
    if c == UInt8(ascii: " ") || c == UInt8(ascii: "\t") {
      return scanWhitespace(from: start)
    }

    // Comment
    if c == UInt8(ascii: "#") {
      return scanComment(from: start)
    }

    // Document markers
    if place.column == 0 && c == UInt8(ascii: "-") && remainingStartsWith("---") && (peekAt(3) == nil || isWhitespaceOrNewline(peekAt(3)!)) {
      advance(); advance(); advance()
      return makeToken(.documentStart, from: start)
    }
    if place.column == 0 && c == UInt8(ascii: ".") && remainingStartsWith("...") && (peekAt(3) == nil || isWhitespaceOrNewline(peekAt(3)!)) {
      advance(); advance(); advance()
      return makeToken(.documentEnd, from: start)
    }

    // Flow indicators
    if c == UInt8(ascii: "{") {
      advance(); flowLevel += 1
      return makeToken(.flowMappingStart, from: start)
    }
    if c == UInt8(ascii: "}") {
      advance(); flowLevel = max(0, flowLevel - 1)
      return makeToken(.flowMappingEnd, from: start)
    }
    if c == UInt8(ascii: "[") {
      advance(); flowLevel += 1
      return makeToken(.flowSequenceStart, from: start)
    }
    if c == UInt8(ascii: "]") {
      advance(); flowLevel = max(0, flowLevel - 1)
      return makeToken(.flowSequenceEnd, from: start)
    }
    if c == UInt8(ascii: ",") && flowLevel > 0 {
      advance()
      return makeToken(.comma, from: start)
    }

    // Mapping value indicator
    if c == UInt8(ascii: ":") && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!) || flowLevel > 0) {
      advance()
      return makeToken(.mappingValue, from: start)
    }

    // Sequence entry indicator (block only)
    if c == UInt8(ascii: "-") && flowLevel == 0 && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!)) {
      advance()
      return makeToken(.sequenceEntry, from: start)
    }

    // Block scalar indicators
    if c == UInt8(ascii: "|") && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!) || peekAt(1) == UInt8(ascii: "+") || peekAt(1) == UInt8(ascii: "-")) {
      return scanBlockScalar(from: start, style: .literal)
    }
    if c == UInt8(ascii: ">") && (isAtEnd(offset: 1) || isWhitespaceOrNewline(peekAt(1)!) || peekAt(1) == UInt8(ascii: "+") || peekAt(1) == UInt8(ascii: "-")) {
      return scanBlockScalar(from: start, style: .folded)
    }

    // Anchor
    if c == UInt8(ascii: "&") {
      return scanAnchorOrAlias(from: start, kind: .anchor)
    }

    // Alias
    if c == UInt8(ascii: "*") {
      return scanAnchorOrAlias(from: start, kind: .alias)
    }

    // Quoted strings
    if c == UInt8(ascii: "'") {
      return scanSingleQuotedString(from: start)
    }
    if c == UInt8(ascii: "\"") {
      return scanDoubleQuotedString(from: start)
    }

    // Plain scalar (everything else)
    return scanPlainScalar(from: start)
  }

  // MARK: - Scanning helpers

  private mutating func scanWhitespace(from start: Place) -> YamlToken {
    while !isAtEnd && isBlank(peek()) { advance() }
    return makeToken(.whitespace, from: start)
  }

  private mutating func scanComment(from start: Place) -> YamlToken {
    while !isAtEnd && !isNewline(peek()) { advance() }
    return makeToken(.comment, from: start)
  }

  private mutating func scanAnchorOrAlias(from start: Place, kind: YamlTokenKind) -> YamlToken {
    advance() // skip & or *
    let name = place
    while !isAtEnd {
      let c = peek()
      if isWhitespaceOrNewline(c) || c == UInt8(ascii: ",") || c == UInt8(ascii: "}") ||
         c == UInt8(ascii: "]") || c == UInt8(ascii: ":") || c == UInt8(ascii: "#") {
        break
      }
      advance()
    }
    return makeToken(kind, from: start, stringValue: text(from: name))
  }

  // MARK: - Quoted texts

  private mutating func scanSingleQuotedString(from start: Place) -> YamlToken {
    advance() // skip opening '
    var value = "", piece = place
    while !isAtEnd {
      guard peek() == UInt8(ascii: "'") else { advance(); continue }
      value += text(from: piece)
      advance()
      // Two of them are one that belongs to the text.
      guard !isAtEnd && peek() == UInt8(ascii: "'") else { return makeToken(.singleQuotedScalar, from: start, stringValue: value) }
      piece = place
      advance()
    }
    return unterminated(.singleQuotedScalar, from: start, value: value + text(from: piece))
  }

  private mutating func scanDoubleQuotedString(from start: Place) -> YamlToken {
    advance() // skip opening "
    var value = "", piece = place
    while !isAtEnd {
      switch peek() {
      case UInt8(ascii: "\""):
        value += text(from: piece)
        advance()
        return makeToken(.doubleQuotedScalar, from: start, stringValue: value)
      case UInt8(ascii: "\\"):
        value += text(from: piece)
        value += scanEscape()
        piece = place
      default:
        advance()
      }
    }
    return unterminated(.doubleQuotedScalar, from: start, value: value + text(from: piece))
  }

  private mutating func unterminated(_ kind: YamlTokenKind, from start: Place, value: String) -> YamlToken {
    diagnostics.append(.error(
      "Unterminated \(kind == .singleQuotedScalar ? "single" : "double")-quoted string",
      at: SourceRange(start: start.position, end: place.position), code: YamlDiagnosticCode.unterminatedString.rawValue
    ))
    return makeToken(kind, from: start, stringValue: value)
  }

  // MARK: - Escapes

  /// The text of an escape such as `\n`. What is none stays as it is.
  private mutating func scanEscape() -> String {
    let start = place
    advance() // skip the backslash
    guard !isAtEnd else { return text(from: start) }
    let c = peek()
    switch c {
    case UInt8(ascii: "x"): if let character = scanCode(digits: 2) { return character }
    case UInt8(ascii: "u"): if let character = scanCode(digits: 4) { return character }
    case UInt8(ascii: "U"): if let character = scanCode(digits: 8) { return character }
    default:
      if let character = Self.escapes[c] {
        advance()
        return character
      }
    }
    // The next character can have several bytes. All of them belong to the text behind it.
    if c < 0x80 { advance() }
    let range = SourceRange(start: start.position, end: place.position)
    diagnostics.append(.error("Invalid escape sequence '\(text(from: start))'", at: range, code: YamlDiagnosticCode.invalidEscapeSequence.rawValue))
    return text(from: start)
  }

  private static let escapes: [UInt8: String] = [
    UInt8(ascii: "0"): "\0", UInt8(ascii: "a"): "\u{7}", UInt8(ascii: "b"): "\u{8}", UInt8(ascii: "t"): "\t", UInt8(ascii: "\t"): "\t",
    UInt8(ascii: "n"): "\n", UInt8(ascii: "v"): "\u{B}", UInt8(ascii: "f"): "\u{C}", UInt8(ascii: "r"): "\r", UInt8(ascii: "e"): "\u{1B}",
    UInt8(ascii: " "): " ", UInt8(ascii: "\""): "\"", UInt8(ascii: "/"): "/", UInt8(ascii: "\\"): "\\", UInt8(ascii: "N"): "\u{85}",
    UInt8(ascii: "_"): "\u{A0}", UInt8(ascii: "L"): "\u{2028}", UInt8(ascii: "P"): "\u{2029}",
  ]

  /// The character of `x41`, `u00e9` or `U0001F600`. As in JSON, two codes behind each other can stand for one character.
  /// Nil if there is none; then nothing is read.
  private mutating func scanCode(digits: Int) -> String? {
    let start = place
    if let code = scanHex(digits: digits) {
      if let character = Unicode.Scalar(code) { return String(character) }
      if digits == 4, (0xD800..<0xDC00).contains(code), !isAtEnd, peek() == UInt8(ascii: "\\"), peekAt(1) == UInt8(ascii: "u") {
        advance()
        if let low = scanHex(digits: 4), (0xDC00..<0xE000).contains(low), let character = Unicode.Scalar(0x10000 + (code - 0xD800) << 10 + low - 0xDC00) {
          return String(character)
        }
      }
    }
    place = start
    return nil
  }

  /// The number behind an `x` or a `u`, with exactly so many digits.
  private mutating func scanHex(digits: Int) -> UInt32? {
    advance() // skip the letter
    var code: UInt32 = 0
    for _ in 0..<digits {
      guard !isAtEnd, let digit = Character(Unicode.Scalar(peek())).hexDigitValue else { return nil }
      code = code << 4 + UInt32(digit)
      advance()
    }
    return code
  }

  // MARK: - Block texts

  private mutating func scanBlockScalar(from start: Place, style: BlockScalarStyle) -> YamlToken {
    let kind: YamlTokenKind = style == .literal ? .literalBlockScalar : .foldedBlockScalar
    advance() // skip | or >

    // Optional chomping indicator (+ or -)
    if !isAtEnd && (peek() == UInt8(ascii: "+") || peek() == UInt8(ascii: "-")) {
      advance()
    }

    // Skip to end of header line
    while !isAtEnd && !isNewline(peek()) { advance() }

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
    let saved = place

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
    place = saved

    if blockIndent <= 0 {
      return makeToken(kind, from: start, stringValue: "")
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
      let line = place
      while !isAtEnd && !isNewline(peek()) { advance() }
      content += text(from: line)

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

    let trimmed = content.hasSuffix("\n") ? String(content.dropLast()) : content
    return makeToken(kind, from: start, stringValue: trimmed)
  }

  // MARK: - Plain texts

  private mutating func scanPlainScalar(from start: Place) -> YamlToken {
    // The blanks behind the text are no part of it.
    var end = start
    while !isAtEnd {
      let c = peek()
      if isNewline(c) { break }
      if isBlank(c) { advance(); continue }
      // A comment has a blank before it.
      if c == UInt8(ascii: "#") && end.index != place.index { break }
      if flowLevel > 0 && isFlowIndicator(c) && c != UInt8(ascii: "[") && c != UInt8(ascii: "{") { break }
      // A colon with a blank behind it ends a key.
      if c == UInt8(ascii: ":") {
        guard let next = peekAt(1), !isWhitespaceOrNewline(next) else { break }
        if flowLevel > 0 && isFlowIndicator(next) && next != UInt8(ascii: "[") && next != UInt8(ascii: "{") { break }
      }
      advance()
      end = place
    }
    place = end
    return makeToken(.plainScalar, from: start, stringValue: text(from: start))
  }

  // MARK: - Position Helpers

  private var isAtEnd: Bool { place.index >= utf8.endIndex }

  private func isAtEnd(offset off: Int) -> Bool {
    var idx = place.index
    for _ in 0..<off {
      guard idx < utf8.endIndex else { return true }
      idx = utf8.index(after: idx)
    }
    return idx >= utf8.endIndex
  }

  private func peek() -> UInt8 { utf8[place.index] }

  private func peekAt(_ off: Int) -> UInt8? {
    var idx = place.index
    for _ in 0..<off {
      guard idx < utf8.endIndex else { return nil }
      idx = utf8.index(after: idx)
    }
    guard idx < utf8.endIndex else { return nil }
    return utf8[idx]
  }

  private mutating func advance() {
    guard !isAtEnd else { return }
    if peek() == UInt8(ascii: "\n") {
      place.line += 1
      place.column = 0
    } else {
      place.column += 1
    }
    place.offset += 1
    place.index = utf8.index(after: place.index)
  }

  /// The source from a place up to here.
  private func text(from start: Place) -> String { String(Substring(utf8[start.index..<place.index])) }

  private func makeToken(_ kind: YamlTokenKind, from start: Place, stringValue: String? = nil) -> YamlToken {
    YamlToken(kind: kind, literal: text(from: start), range: SourceRange(start: start.position, end: place.position), stringValue: stringValue)
  }

  private func remainingStartsWith(_ prefix: String) -> Bool {
    var idx = place.index
    for byte in prefix.utf8 {
      guard idx < utf8.endIndex, utf8[idx] == byte else { return false }
      idx = utf8.index(after: idx)
    }
    return true
  }

  private func isBlank(_ c: UInt8) -> Bool { c == UInt8(ascii: " ") || c == UInt8(ascii: "\t") }
  private func isNewline(_ c: UInt8) -> Bool { c == UInt8(ascii: "\n") || c == UInt8(ascii: "\r") }
  private func isWhitespaceOrNewline(_ c: UInt8) -> Bool { isBlank(c) || isNewline(c) }
  private func isFlowIndicator(_ c: UInt8) -> Bool { ",[]{}".utf8.contains(c) }

  private enum BlockScalarStyle { case literal, folded }
}
