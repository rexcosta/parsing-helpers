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
  /// The closing brackets of the flow collections around this place.
  private var brackets: [YamlTokenKind] = []
  /// The columns of the mappings and lists around this place, from the outside to the inside.
  private var parents: [Int] = []
  /// The column of the first anchor in this line. A key begins with its anchors.
  private var anchorColumn: Int?
  /// The last token that is no blank, line break or comment.
  private var previous: YamlTokenKind?
  /// Whether a `---` follows the directives at this place.
  private var hasDocumentStart = false

  init(_ source: String) {
    utf8 = source.utf8
    place = Place(index: source.utf8.startIndex)
  }

  mutating func tokenize() -> [YamlToken] {
    var tokens: [YamlToken] = []

    while !isAtEnd {
      let token = scanToken()
      tokens.append(token)
      if token.kind != .whitespace && token.kind != .newline && token.kind != .comment { previous = token.kind }
    }
    tokens.append(makeToken(.eof, from: place))
    return tokens
  }

  // MARK: - Main Scanner

  private mutating func scanToken() -> YamlToken {
    let start = place
    let c = peek()

    if isNewline(c) {
      skipNewline()
      anchorColumn = nil
      return makeToken(.newline, from: start)
    }

    // Whitespace (spaces and tabs, not newlines)
    if isBlank(c) {
      return scanWhitespace(from: start)
    }

    // Comment
    if c == UInt8(ascii: "#") {
      return scanComment(from: start)
    }

    // Document markers
    if isAtDocumentMarker {
      advance(); advance(); advance()
      brackets = []
      parents = []
      return makeToken(c == UInt8(ascii: "-") ? .documentStart : .documentEnd, from: start)
    }

    // Directives
    if c == UInt8(ascii: "%") && start.column == 0, let token = scanDirective(from: start) { return token }

    // What stands farther to the left closes the collections on its right.
    while let column = parents.last, column > start.column { parents.removeLast() }

    // Flow indicators
    switch c {
    case UInt8(ascii: "{"): return scanOpeningBracket(from: start, kind: .flowMappingStart, end: .flowMappingEnd)
    case UInt8(ascii: "["): return scanOpeningBracket(from: start, kind: .flowSequenceStart, end: .flowSequenceEnd)
    case UInt8(ascii: "}"): return scanClosingBracket(from: start, kind: .flowMappingEnd)
    case UInt8(ascii: "]"): return scanClosingBracket(from: start, kind: .flowSequenceEnd)
    default: break
    }
    if c == UInt8(ascii: ",") && !brackets.isEmpty {
      advance()
      return makeToken(.comma, from: start)
    }

    // Mapping value indicator
    if isMappingValue(at: place.index) || c == UInt8(ascii: ":") && !brackets.isEmpty && isBehindQuotesOrBrackets {
      advance()
      return makeToken(.mappingValue, from: start)
    }

    // Sequence entry indicator (block only)
    if c == UInt8(ascii: "-") && brackets.isEmpty && peekAt(1).map(isWhitespaceOrNewline) != false {
      advance()
      openCollection(at: start.column)
      return makeToken(.sequenceEntry, from: start)
    }

    // Block scalars
    if brackets.isEmpty && (c == UInt8(ascii: "|") || c == UInt8(ascii: ">")) {
      if let token = scanBlockScalar(from: start, kind: c == UInt8(ascii: "|") ? .literalBlockScalar : .foldedBlockScalar) { return token }
    }

    // Texts, anchors and aliases. Each of them can be a key or stand before one.
    let isNamed = peekAt(1).map(isNameEnd) == false
    if c == UInt8(ascii: "&") && isNamed {
      anchorColumn = anchorColumn ?? start.column
      return scanAnchorOrAlias(from: start, kind: .anchor)
    }
    let token = switch c {
    case UInt8(ascii: "*") where isNamed: scanAnchorOrAlias(from: start, kind: .alias)
    case UInt8(ascii: "'"): scanQuotedScalar(from: start, kind: .singleQuotedScalar)
    case UInt8(ascii: "\""): scanQuotedScalar(from: start, kind: .doubleQuotedScalar)
    default: scanPlainScalar(from: start)
    }
    if brackets.isEmpty && start.line == place.line && isBeforeMappingValue { openCollection(at: anchorColumn ?? start.column) }
    return token
  }

  private mutating func openCollection(at column: Int) {
    if parents.last ?? -1 < column { parents.append(column) }
  }

  // MARK: - Scanning helpers

  private mutating func scanOpeningBracket(from start: Place, kind: YamlTokenKind, end: YamlTokenKind) -> YamlToken {
    advance()
    brackets.append(end)
    return makeToken(kind, from: start)
  }

  /// A closing bracket also closes what is still open inside of its collection. The parser does not read more than 64 levels.
  private mutating func scanClosingBracket(from start: Place, kind: YamlTokenKind) -> YamlToken {
    advance()
    if let i = brackets.suffix(YamlParser.maxDepth).lastIndex(of: kind) { brackets.removeSubrange(i...) }
    return makeToken(kind, from: start)
  }

  private mutating func scanWhitespace(from start: Place) -> YamlToken {
    while !isAtEnd && isBlank(peek()) { advance() }
    return makeToken(.whitespace, from: start)
  }

  private mutating func scanComment(from start: Place) -> YamlToken {
    while !isAtEnd && !isNewline(peek()) { advance() }
    return makeToken(.comment, from: start)
  }

  // MARK: - Directives

  /// A line such as `%YAML 1.2` before a document. Nil if it is a text: inside of a document, or if there is no `---` behind it.
  /// `%YAML` and `%TAG` are never a text at the beginning of a document.
  private mutating func scanDirective(from start: Place) -> YamlToken? {
    switch previous {
    case nil, .documentEnd: hasDocumentStart = isBeforeDocumentStart
    case .directive: break
    default: return nil
    }
    advance() // skip %
    let sign = SourceRange(start: start.position, end: place.position)
    let content = place
    skipPlainLine(isDirective: true)
    let directive = text(from: content)
    if hasDocumentStart || ["YAML", "TAG"].contains(directive.prefix { $0 != " " && $0 != "\t" }) {
      return makeToken(.directive, from: start, stringValue: directive)
    }
    // Behind other directives, the parser reports that the `---` is missing.
    if previous != .directive {
      diagnostics.append(.error("A document cannot begin with '%' without a '---' before it", at: sign, code: YamlDiagnosticCode.unexpectedCharacter.rawValue))
    }
    place = start
    return nil
  }

  /// Whether there is a `---` below, with nothing but directives, comments and empty lines before it.
  private var isBeforeDocumentStart: Bool {
    var rest = self
    while !rest.isAtEnd && !rest.isAtDocumentMarker {
      let isDirective = rest.peek() == UInt8(ascii: "%")
      while !rest.isAtEnd && isBlank(rest.peek()) { rest.advance() }
      guard isDirective || rest.isAtEnd || isNewline(rest.peek()) || rest.peek() == UInt8(ascii: "#") else { return false }
      rest.skipLine()
    }
    return !rest.isAtEnd && rest.peek() == UInt8(ascii: "-")
  }

  private mutating func scanAnchorOrAlias(from start: Place, kind: YamlTokenKind) -> YamlToken {
    advance() // skip & or *
    let name = place
    while !isAtEnd && !isNameEnd(peek()) { advance() }
    return makeToken(kind, from: start, stringValue: text(from: name))
  }

  // MARK: - Quoted texts

  private mutating func scanQuotedScalar(from start: Place, kind: YamlTokenKind) -> YamlToken {
    let quote = peek()
    advance()
    var value = "", piece = place
    while !isAtEnd && !isAtDocumentMarker {
      let c = peek()
      if c == quote {
        value += text(from: piece)
        advance()
        // Two single quotes are one that belongs to the text.
        guard kind == .singleQuotedScalar && !isAtEnd && peek() == quote else { return makeToken(kind, from: start, stringValue: value) }
        piece = place
        advance()
      } else if c == UInt8(ascii: "\\") && kind == .doubleQuotedScalar {
        value += text(from: piece)
        value += scanEscape()
        piece = place
      } else if isWhitespaceOrNewline(c) {
        let end = place
        let breaks = skipBreaks()
        guard breaks > 0 else { continue } // blanks inside of a line
        value += text(from: piece, to: end)
        if !isAtEnd && !isAtDocumentMarker { value += folded(breaks) }
        piece = place
      } else {
        advance()
      }
    }
    return unterminated(kind, from: start, value: value + text(from: piece))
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
    // At the end of a line it joins this one with the next.
    if isNewline(c) { return String(repeating: "\n", count: skipBreaks() - 1) }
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
    repeat { advance() } while !isAtEnd && peek() & 0xC0 == 0x80 // the other bytes of the character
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
      if (0xD800..<0xDC00).contains(code), !isAtEnd, peek() == UInt8(ascii: "\\"), peekAt(1) == UInt8(ascii: "u") {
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

  /// Nil if there is something else behind `|` or `>` than a number, a sign and a comment.
  private mutating func scanBlockScalar(from start: Place, kind: YamlTokenKind) -> YamlToken? {
    advance() // skip | or >
    var number: Int?, sign: UInt8?
    while !isAtEnd {
      let c = peek()
      if sign == nil && (c == UInt8(ascii: "+") || c == UInt8(ascii: "-")) {
        sign = c
      } else if number == nil && c >= UInt8(ascii: "1") && c <= UInt8(ascii: "9") {
        number = Int(c - UInt8(ascii: "0"))
      } else {
        break
      }
      advance()
    }
    while !isAtEnd && isBlank(peek()) { advance() }
    guard isAtEnd || isNewline(peek()) || peek() == UInt8(ascii: "#") else {
      place = start
      return nil
    }
    skipLine()

    // Without a number, the first line with text sets the indentation.
    let parent = parents.last ?? -1
    var indentation = number.map { max(parent, 0) + $0 }
    var value = ""
    var breaks = 0 // since the last line with text
    var hasText = false, canJoin = false
    var longestEmptyLine = place
    while !isAtEnd {
      let line = place
      while !isAtEnd && peek() == UInt8(ascii: " ") && place.column < indentation ?? .max { advance() }
      if isAtEnd { break }
      if isNewline(peek()) {
        if place.column > longestEmptyLine.column { longestEmptyLine = place }
        skipNewline()
        breaks += 1
        continue
      }
      guard place.column >= indentation ?? parent + 1 && !isAtDocumentMarker else {
        place = line
        break
      }
      if indentation == nil {
        indentation = place.column
        if longestEmptyLine.column > place.column { reportLongEmptyLine(endingAt: longestEmptyLine) }
      }
      // A line that begins with a blank keeps the line breaks before and behind it.
      let joins = kind == .foldedBlockScalar && !isBlank(peek())
      value += canJoin && joins ? folded(breaks) : String(repeating: "\n", count: breaks)
      canJoin = joins
      hasText = true
      let content = place
      while !isAtEnd && !isNewline(peek()) { advance() }
      value += text(from: content)
      breaks = isAtEnd ? 0 : 1
      if !isAtEnd { skipNewline() }
    }

    switch sign {
    case UInt8(ascii: "+"): value += String(repeating: "\n", count: breaks)
    case UInt8(ascii: "-"): break
    default: if hasText && breaks > 0 { value += "\n" }
    }
    return makeToken(kind, from: start, stringValue: value)
  }

  private mutating func reportLongEmptyLine(endingAt end: Place) {
    let start = SourcePosition(offset: end.offset - end.column, line: end.line, column: 0)
    diagnostics.append(.error(
      "This empty line is indented farther than the text below it", at: SourceRange(start: start, end: end.position),
      code: YamlDiagnosticCode.invalidIndentation.rawValue
    ))
  }

  // MARK: - Plain texts

  private mutating func scanPlainScalar(from start: Place) -> YamlToken {
    skipPlainLine()
    var value = text(from: start)
    while true {
      let end = place
      let breaks = skipBreaks()
      let line = place
      // Only a line farther to the right than the collection around it belongs to the text. Inside of brackets, all do.
      if !isAtEnd && peek() != UInt8(ascii: "#") && !isAtDocumentMarker && (!brackets.isEmpty || line.column > parents.last ?? -1) {
        skipPlainLine()
      }
      guard place.index > line.index && !isBeforeMappingValue else {
        place = end
        return makeToken(.plainScalar, from: start, stringValue: value)
      }
      value += folded(breaks) + text(from: line)
    }
  }

  /// Goes to the end of the text in this line. The blanks behind it are no part of it.
  private mutating func skipPlainLine(isDirective: Bool = false) {
    var end = place
    while !isAtEnd && !isNewline(peek()) {
      let c = peek()
      if isBlank(c) { advance(); continue }
      // A comment has a blank before it.
      if c == UInt8(ascii: "#") && end.index != place.index { break }
      if !isDirective && (!brackets.isEmpty && isFlowIndicator(c) || isMappingValue(at: place.index)) { break }
      advance()
      end = place
    }
    place = end
  }

  // MARK: - Line breaks

  /// What line breaks inside of a text stand for: one is a blank, and more of them are one line break less.
  private func folded(_ breaks: Int) -> String { breaks == 1 ? " " : String(repeating: "\n", count: breaks - 1) }

  /// Goes over blanks and line breaks, and counts the line breaks.
  private mutating func skipBreaks() -> Int {
    var breaks = 0
    while !isAtEnd && isWhitespaceOrNewline(peek()) {
      if isNewline(peek()) {
        skipNewline()
        breaks += 1
      } else {
        advance()
      }
    }
    return breaks
  }

  private mutating func skipLine() {
    while !isAtEnd && !isNewline(peek()) { advance() }
    if !isAtEnd { skipNewline() }
  }

  private mutating func skipNewline() {
    let isReturn = peek() == UInt8(ascii: "\r")
    advance()
    if isReturn && !isAtEnd && peek() == UInt8(ascii: "\n") { advance() }
  }

  // MARK: - Position Helpers

  private var isAtEnd: Bool { place.index >= utf8.endIndex }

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
    let c = peek()
    place.offset += 1
    place.index = utf8.index(after: place.index)
    if c == UInt8(ascii: "\n") || c == UInt8(ascii: "\r") && (isAtEnd || peek() != UInt8(ascii: "\n")) {
      place.line += 1
      place.column = 0
    } else {
      place.column += 1
    }
  }

  /// The source from a place up to another one, or up to here.
  private func text(from start: Place, to end: Place? = nil) -> String { String(Substring(utf8[start.index..<(end ?? place).index])) }

  private func makeToken(_ kind: YamlTokenKind, from start: Place, stringValue: String? = nil) -> YamlToken {
    YamlToken(kind: kind, literal: text(from: start), range: SourceRange(start: start.position, end: place.position), stringValue: stringValue)
  }

  /// `---` or `...` at the beginning of a line, with nothing right behind it.
  private var isAtDocumentMarker: Bool {
    guard place.column == 0, peek() == UInt8(ascii: "-") || peek() == UInt8(ascii: ".") else { return false }
    return peekAt(1) == peek() && peekAt(2) == peek() && peekAt(3).map(isWhitespaceOrNewline) != false
  }

  /// A colon that divides a key from its value: a blank follows, or in brackets one of their signs.
  private func isMappingValue(at index: String.Index) -> Bool {
    guard index < utf8.endIndex, utf8[index] == UInt8(ascii: ":") else { return false }
    let next = utf8.index(after: index)
    return next == utf8.endIndex || isWhitespaceOrNewline(utf8[next]) || !brackets.isEmpty && isFlowIndicator(utf8[next])
  }

  /// In brackets, a colon that follows quotes or brackets needs no blank behind it, as in JSON.
  private var isBehindQuotesOrBrackets: Bool {
    switch previous {
    case .singleQuotedScalar, .doubleQuotedScalar, .flowSequenceEnd, .flowMappingEnd: true
    default: false
    }
  }

  /// Whether the text that ends here is a key.
  private var isBeforeMappingValue: Bool {
    var index = place.index
    while index < utf8.endIndex && isBlank(utf8[index]) { index = utf8.index(after: index) }
    return isMappingValue(at: index)
  }

  private func isBlank(_ c: UInt8) -> Bool { c == UInt8(ascii: " ") || c == UInt8(ascii: "\t") }
  private func isNewline(_ c: UInt8) -> Bool { c == UInt8(ascii: "\n") || c == UInt8(ascii: "\r") }
  private func isWhitespaceOrNewline(_ c: UInt8) -> Bool { isBlank(c) || isNewline(c) }
  private func isFlowIndicator(_ c: UInt8) -> Bool { ",[]{}".utf8.contains(c) }
  /// Whether the name of an anchor ends before this character.
  private func isNameEnd(_ c: UInt8) -> Bool { isWhitespaceOrNewline(c) || isFlowIndicator(c) || c == UInt8(ascii: ":") || c == UInt8(ascii: "#") }
}
