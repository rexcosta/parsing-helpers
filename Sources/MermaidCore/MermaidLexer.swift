import ParserCore

/// The diagram mode the lexer switches into after recognizing the declaration keyword.
public enum MermaidLexerMode: String, Sendable, Equatable, Codable {
  case neutral
  case flowchart
  case sequence
  case classDiagram
  case stateDiagram
  case erDiagram
  case gitgraph
  case timeline
  case gantt
}

/// A context-sensitive lexer for Mermaid diagram text.
///
/// The lexer operates in two phases:
/// 1. In `neutral` mode, it scans for the diagram declaration keyword.
/// 2. After the declaration keyword (at the next newline), it switches to a
///    diagram-specific mode that resolves ambiguous token sequences.
///
/// The lexer uses a longest-match strategy for arrow tokens and handles
/// comments, directives, frontmatter, string literals, and identifiers.
///
/// Usage:
/// ```swift
/// let lexer = MermaidLexer()
/// let tokens = lexer.tokenize("flowchart LR\n  A --> B")
/// ```
public struct MermaidLexer: Sendable {

  public init() {}

  // MARK: - Public API

  /// Tokenize the input string into an array of tokens.
  ///
  /// Always terminates with a single `.eof` token.
  public func tokenize(_ input: String) -> [MermaidToken] {
    var scanner = Scanner(input: input)
    var tokens: [MermaidToken] = []

    while !scanner.isAtEnd {
      let token = scanner.scanNextToken()
      tokens.append(token)
    }

    // Append EOF
    let eofPos = scanner.currentPosition
    tokens.append(MermaidToken(
      kind: .eof,
      lexeme: "",
      range: SourceRange(start: eofPos, end: eofPos)
    ))
    return tokens
  }
}

// MARK: - Scanner

/// Internal mutable scanner state. Separated from MermaidLexer to keep the lexer itself Sendable.
private struct Scanner {
  let source: String
  let scalars: String.UnicodeScalarView
  var index: String.UnicodeScalarView.Index
  var offset: Int
  var line: Int
  var column: Int
  var mode: MermaidLexerMode
  var pendingModeSwitch: MermaidLexerMode?
  var atLineStart: Bool
  /// The frontmatter or directive that has been opened and whose contents come next.
  var openBlock: OpenBlock?
  /// The spaces and tabs before the opening `---`. The closing one may have the same.
  var frontmatterIndent = ""
  /// True once anything but blank lines has been read. Frontmatter is only recognized before that.
  var hasContent: Bool
  /// True once a search for `}%%` has failed, so that later `%%{` do not search to the end again.
  var noDirectiveCloseAhead: Bool

  enum OpenBlock { case frontmatter, directive }

  init(input: String) {
    self.source = input
    self.scalars = input.unicodeScalars
    self.index = input.unicodeScalars.startIndex
    self.offset = 0
    self.line = 0
    self.column = 0
    self.mode = .neutral
    self.pendingModeSwitch = nil
    self.atLineStart = true
    self.openBlock = nil
    self.hasContent = false
    self.noDirectiveCloseAhead = false

    // Skip UTF-8 BOM if present
    if !scalars.isEmpty && scalars[index] == "\u{FEFF}" {
      advance()
    }
  }

  var isAtEnd: Bool { index >= scalars.endIndex }

  var currentPosition: SourcePosition {
    SourcePosition(offset: offset, line: line, column: column)
  }

  // MARK: - Character access

  func peek() -> Unicode.Scalar? {
    guard index < scalars.endIndex else { return nil }
    return scalars[index]
  }

  func peek(ahead: Int) -> Unicode.Scalar? {
    var idx = index
    for _ in 0..<ahead {
      guard idx < scalars.endIndex else { return nil }
      idx = scalars.index(after: idx)
    }
    guard idx < scalars.endIndex else { return nil }
    return scalars[idx]
  }

  /// Check if the remaining text starts with the given string (from the current position).
  func hasPrefix(_ s: String) -> Bool {
    let remaining = source[index...]
    return remaining.hasPrefix(s)
  }

  @discardableResult
  mutating func advance() -> Unicode.Scalar? {
    guard index < scalars.endIndex else { return nil }
    let scalar = scalars[index]
    index = scalars.index(after: index)
    let byteCount = scalar.utf8.count
    offset += byteCount
    column += 1
    return scalar
  }

  mutating func advanceNewline() {
    let scalar = scalars[index]
    index = scalars.index(after: index)
    offset += scalar.utf8.count
    if scalar == "\r" {
      // Consume \n after \r if present
      if index < scalars.endIndex && scalars[index] == "\n" {
        index = scalars.index(after: index)
        offset += 1
      }
    }
    line += 1
    column = 0
  }

  // MARK: - Token production

  mutating func scanNextToken() -> MermaidToken {
    guard let ch = peek() else {
      // Should not be called when at end, but safety return
      let pos = currentPosition
      return MermaidToken(kind: .eof, lexeme: "", range: SourceRange(start: pos, end: pos))
    }

    // Contents and closing marker of an open frontmatter or directive block
    if openBlock == .directive, let token = scanDirectiveBody() { return token }
    if openBlock == .frontmatter, atLineStart, let token = scanFrontmatterBody() { return token }

    // Newlines
    if ch == "\n" || ch == "\r" {
      let startPos = currentPosition
      let startIdx = index
      advanceNewline()
      let lexeme = String(source[startIdx..<index])
      let token = MermaidToken(kind: .newline, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))

      // Apply pending mode switch at newlines
      if let newMode = pendingModeSwitch {
        mode = newMode
        pendingModeSwitch = nil
      }
      atLineStart = true
      return token
    }

    // Whitespace (spaces and tabs)
    if ch == " " || ch == "\t" {
      return scanWhitespace()
    }

    // Frontmatter: `---` on a line of its own, before any other content
    let opensFrontmatter = !hasContent && isFrontmatterFence(at: index)
    let startsLine = atLineStart
    hasContent = true
    atLineStart = false
    if opensFrontmatter {
      openBlock = .frontmatter
      let before = scalars[..<index].lastIndex { $0 != " " && $0 != "\t" }
      frontmatterIndent = String(source[(before.map(scalars.index(after:)) ?? scalars.startIndex)..<index])
      return scanFrontmatterFence()
    }

    // Comments and directives: `%%`
    if ch == "%" && peek(ahead: 1) == "%" {
      if peek(ahead: 2) == "{" {
        return scanDirective()
      }
      return scanLineComment()
    }

    // Semicolons
    if ch == ";" {
      let startPos = currentPosition
      advance()
      if let newMode = pendingModeSwitch {
        mode = newMode
        pendingModeSwitch = nil
      }
      return MermaidToken(kind: .semicolon, lexeme: ";", range: SourceRange(start: startPos, end: currentPosition))
    }

    // Quoted strings
    if ch == "\"" {
      return scanStringLiteral()
    }

    // Numbers (digits at start)
    if ch.isASCIIDigit {
      return scanNumber()
    }

    // Entity codes, where a `;` would end the label they stand in
    if ch == "#", mode == .sequence || mode == .stateDiagram, let token = scanEntityCode() {
      return token
    }

    // Color literals
    if ch == "#" && mode != .neutral {
      if let next = peek(ahead: 1), next.isASCIIHexDigit {
        return scanColorLiteral()
      }
    }

    // Try diagram-specific arrows/complex tokens before structural chars
    if let arrowToken = tryArrow() {
      return arrowToken
    }

    // Structural and bracket tokens
    if let structToken = tryStructuralToken() {
      return structToken
    }

    // Keywords and identifiers
    if startsLine, mode == .stateDiagram, let token = scanEndNote() {
      return token
    }
    if ch.isIdentifierStart {
      return scanIdentifierOrKeyword()
    }

    // Unknown character
    let startPos = currentPosition
    let scalar = advance()!
    let lexeme = String(scalar)
    return MermaidToken(kind: .unknown(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Whitespace

  mutating func scanWhitespace() -> MermaidToken {
    let startPos = currentPosition
    let startIdx = index
    while let ch = peek(), ch == " " || ch == "\t" {
      advance()
    }
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .whitespace(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Frontmatter

  /// Whether `---` starts at `start` with nothing but spaces and tabs after it on the line.
  func isFrontmatterFence(at start: String.Index) -> Bool {
    guard hasScalars("---", at: start) else { return false }
    let rest = scalars[start...].dropFirst(3).drop { $0 == " " || $0 == "\t" }
    return rest.first.map { $0 == "\n" || $0 == "\r" } ?? true
  }

  mutating func scanFrontmatterFence() -> MermaidToken {
    let startPos = currentPosition
    advance(); advance(); advance()
    return MermaidToken(kind: .frontmatterDelimiter, lexeme: "---", range: SourceRange(start: startPos, end: currentPosition))
  }

  /// Where the closing `---` stands, if the line at `start` holds one. It is indented like the opening one
  /// or not at all; with any other indentation it belongs to the YAML.
  func closingFence(onLineAt start: String.Index) -> String.Index? {
    let isIndented = hasScalars(frontmatterIndent, at: start)
    let fence = isIndented ? scalars.index(start, offsetBy: frontmatterIndent.unicodeScalars.count) : start
    return isFrontmatterFence(at: fence) ? fence : nil
  }

  /// Scans the YAML as one token, or the closing `---` when the YAML is behind us.
  /// Returns `nil` at a line break that belongs to neither.
  mutating func scanFrontmatterBody() -> MermaidToken? {
    if let fence = closingFence(onLineAt: index) {
      if fence > index { return scanWhitespace() } // the fence comes next
      openBlock = nil
      atLineStart = false
      return scanFrontmatterFence()
    }

    var end = index
    while end < scalars.endIndex {
      let next = scalars.index(after: end)
      let isLineBreak = scalars[end] == "\n" || (scalars[end] == "\r" && (next == scalars.endIndex || scalars[next] != "\n"))
      if isLineBreak && closingFence(onLineAt: next) != nil { break }
      end = next
    }
    if end == scalars.endIndex {
      openBlock = nil // never closed: everything left is frontmatter
    } else if end > index, scalars[end] == "\n", scalars[scalars.index(before: end)] == "\r" {
      end = scalars.index(before: end)
    }
    guard end > index else { return nil }
    atLineStart = false
    return scanText(upTo: end) { .frontmatterContent($0) }
  }

  // MARK: - Block text

  /// Compares scalars, not characters: a combining mark after `text` must not hide the match.
  func hasScalars(_ text: String, at start: String.Index) -> Bool {
    scalars[start...].starts(with: text.unicodeScalars)
  }

  /// Consumes everything up to `end` as one token, counting the line breaks inside it.
  mutating func scanText(upTo end: String.Index, as kind: (String) -> MermaidTokenKind) -> MermaidToken {
    let startPos = currentPosition
    let startIdx = index
    while index < end {
      if scalars[index] == "\n" || scalars[index] == "\r" {
        advanceNewline()
      } else {
        advance()
      }
    }
    let text = String(source[startIdx..<index])
    return MermaidToken(kind: kind(text), lexeme: text, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Comments

  mutating func scanLineComment() -> MermaidToken {
    let startPos = currentPosition
    let startIdx = index
    // Consume %%
    advance(); advance()
    // Consume to end of line
    while let ch = peek(), ch != "\n" && ch != "\r" {
      advance()
    }
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .lineComment(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Directives

  mutating func scanDirective() -> MermaidToken {
    let startPos = currentPosition
    // Consume %%{
    advance(); advance(); advance()
    openBlock = .directive
    return MermaidToken(kind: .directiveOpen, lexeme: "%%{", range: SourceRange(start: startPos, end: currentPosition))
  }

  /// Scans the text of a directive as one token, or its closing `}%%` when the text is behind us.
  /// A directive that is never closed ends with its line.
  mutating func scanDirectiveBody() -> MermaidToken? {
    if hasScalars("}%%", at: index) {
      openBlock = nil
      let startPos = currentPosition
      advance(); advance(); advance()
      return MermaidToken(kind: .directiveClose, lexeme: "}%%", range: SourceRange(start: startPos, end: currentPosition))
    }
    if let close = nextDirectiveClose() {
      return scanText(upTo: close) { .directiveContent($0) }
    }
    openBlock = nil
    let end = scalars[index...].firstIndex { $0 == "\n" || $0 == "\r" } ?? scalars.endIndex
    return end > index ? scanText(upTo: end) { .directiveContent($0) } : nil
  }

  mutating func nextDirectiveClose() -> String.Index? {
    guard !noDirectiveCloseAhead else { return nil }
    var candidate = index
    while let brace = scalars[candidate...].firstIndex(of: "}") {
      if hasScalars("}%%", at: brace) { return brace }
      candidate = scalars.index(after: brace)
    }
    noDirectiveCloseAhead = true
    return nil
  }

  // MARK: - String Literals

  mutating func scanStringLiteral() -> MermaidToken {
    let startPos = currentPosition
    let startIdx = index
    advance() // consume opening "

    // Check for markdown string: "`
    let isMarkdown = peek() == "`"
    if isMarkdown {
      advance() // consume `
    }

    // Scan content
    var closed = false
    while let ch = peek() {
      if ch == "\n" || ch == "\r" {
        // Unterminated string at end of line
        break
      }
      if isMarkdown {
        // Close on `"
        if ch == "`" && peek(ahead: 1) == "\"" {
          advance() // `
          advance() // "
          closed = true
          break
        }
      } else {
        if ch == "\\" {
          advance() // consume backslash
          advance() // consume escaped char
          continue
        }
        if ch == "\"" {
          advance() // consume closing "
          closed = true
          break
        }
      }
      advance()
    }

    let lexeme = String(source[startIdx..<index])
    let kind: MermaidTokenKind = isMarkdown
    ? .markdownStringLiteral(lexeme)
    : .stringLiteral(lexeme)
    _ = closed // Diagnostic for unterminated strings handled by parser
    return MermaidToken(kind: kind, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Numbers

  mutating func scanNumber() -> MermaidToken {
    let startPos = currentPosition
    let startIdx = index
    var isFloat = false
    while let ch = peek(), ch.isASCIIDigit {
      advance()
    }
    if peek() == "." {
      if let next = peek(ahead: 1), next.isASCIIDigit {
        isFloat = true
        advance() // consume .
        while let ch = peek(), ch.isASCIIDigit {
          advance()
        }
      }
    }
    let lexeme = String(source[startIdx..<index])
    let kind: MermaidTokenKind = isFloat ? .floatLiteral(lexeme) : .integerLiteral(lexeme)
    return MermaidToken(kind: kind, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Entity Codes

  /// `#lt;` or `#9829;`: a `#`, ASCII letters, digits or `_`, and a `;` that belongs to them.
  mutating func scanEntityCode() -> MermaidToken? {
    let name = scalars[index...].dropFirst().prefix { $0.isASCII && ($0 == "_" || $0.isASCIIDigit || $0.properties.isAlphabetic) }
    guard !name.isEmpty, name.endIndex < scalars.endIndex, scalars[name.endIndex] == ";" else { return nil }
    return scanText(upTo: scalars.index(after: name.endIndex)) { .text($0) }
  }

  // MARK: - Color Literals

  mutating func scanColorLiteral() -> MermaidToken {
    let startPos = currentPosition
    let startIdx = index
    advance() // consume #
    while let ch = peek(), ch.isASCIIHexDigit {
      advance()
    }
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .colorLiteral(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Arrows

  mutating func tryArrow() -> MermaidToken? {
    guard let ch = peek() else { return nil }

    switch mode {
    case .flowchart:
      return tryFlowchartArrow(ch)
    case .sequence:
      return trySequenceArrow(ch)
    case .classDiagram:
      return tryClassDiagramArrow(ch)
    case .stateDiagram:
      return tryStateDiagramArrow(ch)
    case .erDiagram:
      return tryERTokens(ch)
    default:
      return nil
    }
  }

  // MARK: Flowchart arrows

  mutating func tryFlowchartArrow(_ ch: Unicode.Scalar) -> MermaidToken? {
    // Patterns: -->, --->, -.->, -.-, ==>, ===, ~~~, --o, --x, o--o, x--x, <-->
    // Also extended lengths

    if ch == "~" && peek(ahead: 1) == "~" && peek(ahead: 2) == "~" {
      return scanFixedArrow("~~~", kind: .arrow("~~~"))
    }

    if ch == "<" && peek(ahead: 1) == "-" && peek(ahead: 2) == "-" {
      // <--> bidirectional
      return scanBidiFlowchartArrow()
    }

    if ch == "o" && peek(ahead: 1) == "-" && peek(ahead: 2) == "-" {
      // o--o bidirectional circles or o--> etc
      return scanFlowchartArrowWithPrefix("o")
    }

    if ch == "x" && peek(ahead: 1) == "-" && peek(ahead: 2) == "-" {
      // x--x bidirectional crosses
      return scanFlowchartArrowWithPrefix("x")
    }

    if ch == "-" {
      // Solid arrows: -->, --->, --o, --x or dotted: -.->
      if peek(ahead: 1) == "." {
        // Dotted: -.->, -.-, -..->
        return scanDottedFlowchartArrow()
      }
      if peek(ahead: 1) == "-" {
        return scanSolidFlowchartArrow()
      }
      return nil
    }

    if ch == "=" {
      // Thick arrows: ==>, ===
      if peek(ahead: 1) == "=" {
        return scanThickFlowchartArrow()
      }
      return nil
    }

    return nil
  }

  mutating func scanFixedArrow(_ text: String, kind: MermaidTokenKind) -> MermaidToken {
    let startPos = currentPosition
    for _ in text.unicodeScalars {
      advance()
    }
    return MermaidToken(kind: kind, lexeme: text, range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanSolidFlowchartArrow() -> MermaidToken? {
    let startPos = currentPosition
    let startIdx = index
    // Consume dashes
    var dashCount = 0
    while peek() == "-" {
      advance()
      dashCount += 1
    }
    guard dashCount >= 2 else {
      // Restore - not an arrow, just dashes. But we've consumed them.
      // This is a tricky case. We'll treat as an arrow open if >= 2 dashes, otherwise rewind.
      // Actually, we enter this only when we've confirmed at least 2 dashes from the caller.
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }
    // Check ending
    if peek() == ">" {
      advance()
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "o" {
      advance()
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "x" {
      advance()
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "(" && peek(ahead: 1) == ")" {
      // --() lollipop-like in flowchart context, treat as arrow
      advance(); advance()
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }
    // Just dashes: --- is arrowSolidOpen
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanDottedFlowchartArrow() -> MermaidToken? {
    let startPos = currentPosition
    let startIdx = index
    advance() // consume first -
    // Consume dots
    while peek() == "." {
      advance()
    }
    // Consume trailing dashes
    while peek() == "-" {
      advance()
    }
    // Check ending
    if peek() == ">" {
      advance()
    }
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanThickFlowchartArrow() -> MermaidToken? {
    let startPos = currentPosition
    let startIdx = index
    // Consume equals
    while peek() == "=" {
      advance()
    }
    // Check ending
    if peek() == ">" {
      advance()
    }
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanBidiFlowchartArrow() -> MermaidToken? {
    let startPos = currentPosition
    let startIdx = index
    advance() // <
    // Consume dashes
    while peek() == "-" {
      advance()
    }
    if peek() == ">" {
      advance()
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanFlowchartArrowWithPrefix(_ prefix: String) -> MermaidToken? {
    let startPos = currentPosition
    let startIdx = index
    advance() // consume prefix char (o or x)
    // Consume dashes
    while peek() == "-" {
      advance()
    }
    // Check ending
    if peek() == ">" {
      advance()
    } else if prefix == "o" && peek() == "o" {
      advance() // o--o
    } else if prefix == "x" && peek() == "x" {
      advance() // x--x
    }
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: Sequence arrows

  mutating func trySequenceArrow(_ ch: Unicode.Scalar) -> MermaidToken? {
    // Sequence arrows start with - or << or specific patterns
    if ch == "<" && peek(ahead: 1) == "<" {
      // <<->> or <<-->>
      return scanBidiSequenceArrow()
    }
    if ch == "-" {
      return scanSequenceArrowFromDash()
    }
    return nil
  }

  mutating func scanBidiSequenceArrow() -> MermaidToken? {
    // <<->> or <<-->>
    guard peek() == "<" && peek(ahead: 1) == "<" else { return nil }
    let startPos = currentPosition
    let startIdx = index
    advance() // <
    advance() // <
    if peek() == "-" && peek(ahead: 1) == "-" {
      advance(); advance() // --
      if peek() == ">" && peek(ahead: 1) == ">" {
        advance(); advance() // >>
        let lexeme = String(source[startIdx..<index])
        return MermaidToken(kind: .seqArrowBidiDotted, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
    } else if peek() == "-" {
      advance() // -
      if peek() == ">" && peek(ahead: 1) == ">" {
        advance(); advance() // >>
        let lexeme = String(source[startIdx..<index])
        return MermaidToken(kind: .seqArrowBidiSolid, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
    }
    // Not a valid bidi arrow. Emit what we consumed as chevronOpen + whatever
    // Rewind is not easy, so emit as unknown sequence
    let lexeme = String(source[startIdx..<index])
    return MermaidToken(kind: .unknown(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanSequenceArrowFromDash() -> MermaidToken? {
    guard peek() == "-" else { return nil }

    // Check for -- (dotted) patterns first, then single - (solid)
    if peek(ahead: 1) == "-" {
      // Dotted patterns: -->, -->>, --x, --)
      let startPos = currentPosition
      let startIdx = index
      advance(); advance() // --

      if peek() == ">" {
        advance()
        if peek() == ">" {
          advance()
          let lexeme = String(source[startIdx..<index])
          return MermaidToken(kind: .seqArrowDottedFilled, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
        }
        let lexeme = String(source[startIdx..<index])
        return MermaidToken(kind: .seqArrowDotted, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
      if peek() == "x" {
        advance()
        let lexeme = String(source[startIdx..<index])
        return MermaidToken(kind: .seqArrowDottedCross, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
      if peek() == ")" {
        advance()
        let lexeme = String(source[startIdx..<index])
        return MermaidToken(kind: .seqArrowDottedAsync, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
      // Just -- (not a valid sequence arrow on its own, but we've consumed it)
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .arrow(lexeme), lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }

    // Single dash: ->, ->>, -x, -)
    if peek(ahead: 1) == ">" {
      let startPos = currentPosition
      let startIdx = index
      advance(); advance() // ->
      if peek() == ">" {
        advance()
        let lexeme = String(source[startIdx..<index])
        return MermaidToken(kind: .seqArrowSolidFilled, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .seqArrowSolid, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }

    if peek(ahead: 1) == "x" {
      let startPos = currentPosition
      let startIdx = index
      advance(); advance() // -x
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .seqArrowSolidCross, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }

    if peek(ahead: 1) == ")" {
      let startPos = currentPosition
      let startIdx = index
      advance(); advance() // -)
      let lexeme = String(source[startIdx..<index])
      return MermaidToken(kind: .seqArrowSolidAsync, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
    }

    return nil
  }

  // MARK: Class diagram arrows

  mutating func tryClassDiagramArrow(_ ch: Unicode.Scalar) -> MermaidToken? {
    if ch == "<" && peek(ahead: 1) == "|" && peek(ahead: 2) == "-" && peek(ahead: 3) == "-" {
      return scanFixedArrow("<|--", kind: .classArrowInherit)
    }
    if ch == "*" && peek(ahead: 1) == "-" && peek(ahead: 2) == "-" {
      return scanFixedArrow("*--", kind: .classArrowComposition)
    }
    if ch == "o" && peek(ahead: 1) == "-" && peek(ahead: 2) == "-" {
      return scanFixedArrow("o--", kind: .classArrowAggregation)
    }
    if ch == "(" && peek(ahead: 1) == ")" && peek(ahead: 2) == "-" && peek(ahead: 3) == "-" {
      return scanFixedArrow("()--", kind: .classLollipopLeft)
    }
    if ch == "-" {
      if peek(ahead: 1) == "-" {
        // Check for --() lollipop right
        if peek(ahead: 2) == "(" && peek(ahead: 3) == ")" {
          return scanFixedArrow("--()", kind: .classLollipopRight)
        }
        // Check for --|> inheritance right
        if peek(ahead: 2) == "|" && peek(ahead: 3) == ">" {
          return scanFixedArrow("--|>", kind: .classArrowInherit)
        }
        if peek(ahead: 2) == ">" {
          return scanFixedArrow("-->", kind: .classArrowAssociation)
        }
        // Just --
        let startPos = currentPosition
        advance(); advance()
        return MermaidToken(kind: .classArrowLink, lexeme: "--", range: SourceRange(start: startPos, end: currentPosition))
      }
      return nil
    }
    if ch == "." {
      if peek(ahead: 1) == "." {
        if peek(ahead: 2) == "|" && peek(ahead: 3) == ">" {
          return scanFixedArrow("..|>", kind: .classArrowRealization)
        }
        if peek(ahead: 2) == ">" {
          return scanFixedArrow("..>", kind: .classArrowDependency)
        }
        // Just ..
        let startPos = currentPosition
        advance(); advance()
        return MermaidToken(kind: .classArrowDashedLink, lexeme: "..", range: SourceRange(start: startPos, end: currentPosition))
      }
      return nil
    }
    return nil
  }

  // MARK: State diagram arrows

  mutating func tryStateDiagramArrow(_ ch: Unicode.Scalar) -> MermaidToken? {
    if ch == "-" && peek(ahead: 1) == "-" && peek(ahead: 2) == ">" {
      return scanFixedArrow("-->", kind: .stateArrow)
    }
    return nil
  }

  // MARK: ER diagram tokens

  mutating func tryERTokens(_ ch: Unicode.Scalar) -> MermaidToken? {
    // Cardinality tokens
    if ch == "|" {
      if peek(ahead: 1) == "|" {
        return scanFixedArrow("||", kind: .erCardExactlyOne)
      }
      if peek(ahead: 1) == "o" {
        return scanFixedArrow("|o", kind: .erCardZeroOrOneLeft)
      }
      if peek(ahead: 1) == "{" {
        return scanFixedArrow("|{", kind: .erCardOneOrMoreRight)
      }
    }
    if ch == "o" {
      if peek(ahead: 1) == "|" {
        return scanFixedArrow("o|", kind: .erCardZeroOrOneRight)
      }
      if peek(ahead: 1) == "{" {
        return scanFixedArrow("o{", kind: .erCardZeroOrMoreRight)
      }
    }
    if ch == "}" {
      if peek(ahead: 1) == "o" {
        return scanFixedArrow("}o", kind: .erCardZeroOrMoreLeft)
      }
      if peek(ahead: 1) == "|" {
        return scanFixedArrow("}|", kind: .erCardOneOrMoreLeft)
      }
    }
    // Relationship lines
    if ch == "-" && peek(ahead: 1) == "-" {
      // Make sure it's not ---> or something longer
      if peek(ahead: 2) != "-" && peek(ahead: 2) != ">" {
        return scanFixedArrow("--", kind: .erIdentifying)
      }
    }
    if ch == "." && peek(ahead: 1) == "." {
      if peek(ahead: 2) != "." && peek(ahead: 2) != ">" {
        return scanFixedArrow("..", kind: .erNonIdentifying)
      }
    }
    return nil
  }

  // MARK: - Structural tokens

  mutating func tryStructuralToken() -> MermaidToken? {
    guard let ch = peek() else { return nil }

    switch ch {
    case ":":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .colon, lexeme: ":", range: SourceRange(start: startPos, end: currentPosition))

    case ",":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .comma, lexeme: ",", range: SourceRange(start: startPos, end: currentPosition))

    case "&":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .ampersand, lexeme: "&", range: SourceRange(start: startPos, end: currentPosition))

    case "@":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .at, lexeme: "@", range: SourceRange(start: startPos, end: currentPosition))

    case "$":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .dollar, lexeme: "$", range: SourceRange(start: startPos, end: currentPosition))

    case "+":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .plus, lexeme: "+", range: SourceRange(start: startPos, end: currentPosition))

    case "*":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .asterisk, lexeme: "*", range: SourceRange(start: startPos, end: currentPosition))

    case "#":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .hash, lexeme: "#", range: SourceRange(start: startPos, end: currentPosition))

    case "~":
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .tilde, lexeme: "~", range: SourceRange(start: startPos, end: currentPosition))

    case "|":
      // In non-ER modes, pipe is structural
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .pipe, lexeme: "|", range: SourceRange(start: startPos, end: currentPosition))

    case "-":
      // Single minus (not part of an arrow)
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .minus, lexeme: "-", range: SourceRange(start: startPos, end: currentPosition))

    case ".":
      // Dot (not part of a class diagram arrow)
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .unknown("."), lexeme: ".", range: SourceRange(start: startPos, end: currentPosition))

    case "(":
      return scanParenOpen()

    case ")":
      return scanParenClose()

    case "[":
      return scanBracketOpen()

    case "]":
      return scanBracketClose()

    case "{":
      return scanBraceOpen()

    case "}":
      return scanBraceClose()

    case "<":
      return scanChevronOpen()

    case ">":
      if peek(ahead: 1) == ">" {
        let startPos = currentPosition
        advance(); advance()
        return MermaidToken(kind: .chevronClose, lexeme: ">>", range: SourceRange(start: startPos, end: currentPosition))
      }
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .angleBracketOpen, lexeme: ">", range: SourceRange(start: startPos, end: currentPosition))

    case "/":
      if peek(ahead: 1) == "]" {
        let startPos = currentPosition
        advance(); advance()
        return MermaidToken(kind: .slashBracketClose, lexeme: "/]", range: SourceRange(start: startPos, end: currentPosition))
      }
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .unknown("/"), lexeme: "/", range: SourceRange(start: startPos, end: currentPosition))

    case "\\":
      if peek(ahead: 1) == "]" {
        let startPos = currentPosition
        advance(); advance()
        return MermaidToken(kind: .backslashBracketClose, lexeme: "\\]", range: SourceRange(start: startPos, end: currentPosition))
      }
      let startPos = currentPosition
      advance()
      return MermaidToken(kind: .unknown("\\"), lexeme: "\\", range: SourceRange(start: startPos, end: currentPosition))

    default:
      return nil
    }
  }

  mutating func scanParenOpen() -> MermaidToken {
    let startPos = currentPosition
    advance() // (

    if peek() == "(" {
      advance()
      if peek() == "(" {
        advance()
        return MermaidToken(kind: .tripleParenOpen, lexeme: "(((", range: SourceRange(start: startPos, end: currentPosition))
      }
      return MermaidToken(kind: .doubleParenOpen, lexeme: "((", range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "[" {
      advance()
      return MermaidToken(kind: .parenBracketOpen, lexeme: "([", range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "-" && mode == .flowchart {
      advance()
      return MermaidToken(kind: .ellipseOpen, lexeme: "(-", range: SourceRange(start: startPos, end: currentPosition))
    }
    return MermaidToken(kind: .parenOpen, lexeme: "(", range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanParenClose() -> MermaidToken {
    let startPos = currentPosition
    advance() // )

    if peek() == ")" {
      advance()
      if peek() == ")" {
        advance()
        return MermaidToken(kind: .tripleParenClose, lexeme: ")))", range: SourceRange(start: startPos, end: currentPosition))
      }
      return MermaidToken(kind: .doubleParenClose, lexeme: "))", range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "]" {
      advance()
      return MermaidToken(kind: .bracketParenClose, lexeme: ")]", range: SourceRange(start: startPos, end: currentPosition))
    }
    return MermaidToken(kind: .parenClose, lexeme: ")", range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanBracketOpen() -> MermaidToken {
    let startPos = currentPosition
    advance() // [

    if peek() == "[" {
      advance()
      return MermaidToken(kind: .doubleBracketOpen, lexeme: "[[", range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "(" {
      advance()
      return MermaidToken(kind: .bracketParenOpen, lexeme: "[(", range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "/" {
      advance()
      return MermaidToken(kind: .slashBracketOpen, lexeme: "[/", range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == "\\" {
      advance()
      return MermaidToken(kind: .backslashBracketOpen, lexeme: "[\\", range: SourceRange(start: startPos, end: currentPosition))
    }
    return MermaidToken(kind: .bracketOpen, lexeme: "[", range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanBracketClose() -> MermaidToken {
    let startPos = currentPosition
    advance() // ]

    if peek() == "]" {
      advance()
      return MermaidToken(kind: .doubleBracketClose, lexeme: "]]", range: SourceRange(start: startPos, end: currentPosition))
    }
    if peek() == ")" {
      advance()
      return MermaidToken(kind: .parenBracketClose, lexeme: "])", range: SourceRange(start: startPos, end: currentPosition))
    }
    return MermaidToken(kind: .bracketClose, lexeme: "]", range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanBraceOpen() -> MermaidToken {
    let startPos = currentPosition
    advance() // {

    if peek() == "{" && mode == .flowchart {
      advance()
      return MermaidToken(kind: .doubleBraceOpen, lexeme: "{{", range: SourceRange(start: startPos, end: currentPosition))
    }
    return MermaidToken(kind: .braceOpen, lexeme: "{", range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanBraceClose() -> MermaidToken {
    let startPos = currentPosition
    advance() // }

    if peek() == "}" && mode == .flowchart { // elsewhere each brace closes a block of its own
      advance()
      return MermaidToken(kind: .doubleBraceClose, lexeme: "}}", range: SourceRange(start: startPos, end: currentPosition))
    }
    return MermaidToken(kind: .braceClose, lexeme: "}", range: SourceRange(start: startPos, end: currentPosition))
  }

  mutating func scanChevronOpen() -> MermaidToken {
    let startPos = currentPosition
    advance() // <

    if peek() == "<" {
      advance()
      return MermaidToken(kind: .chevronOpen, lexeme: "<<", range: SourceRange(start: startPos, end: currentPosition))
    }
    // Single < in non-arrow context
    return MermaidToken(kind: .unknown("<"), lexeme: "<", range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Identifiers and Keywords

  /// `end note` at the start of a line, which closes a multi-line note. Only a comment, a `;` or a `}` may follow.
  /// With other text it is part of the note.
  mutating func scanEndNote() -> MermaidToken? {
    func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\t" }
    guard hasScalars("end", at: index) else { return nil }
    let gap = scalars[index...].dropFirst(3)
    let note = gap.drop(while: isBlank)
    guard note.startIndex > gap.startIndex, hasScalars("note", at: note.startIndex) else { return nil }
    let rest = note.dropFirst(4)
    let next = rest.drop(while: isBlank)
    guard next.isEmpty || "\n\r;}".unicodeScalars.contains(next.first!) || hasScalars("%%", at: next.startIndex) else { return nil }
    return scanText(upTo: rest.startIndex) { _ in .kwEndNote }
  }

  mutating func scanIdentifierOrKeyword() -> MermaidToken {
    let startPos = currentPosition
    let startIdx = index

    // Consume identifier characters.
    // Hyphens are only consumed if the following character is also a valid
    // identifier character (letter, digit, underscore) AND the hyphen does
    // not begin an arrow sequence in the current diagram mode.
    while let ch = peek(), ch.isIdentifierContinue {
      if ch == "-" {
        // Check if this hyphen starts an arrow in the current mode
        if wouldStartArrow() {
          break
        }
        // Only consume the hyphen if the next char continues the identifier
        guard let next = peek(ahead: 1), next.isIdentifierContinue || next.isIdentifierStart else {
          break
        }
      }
      advance()
    }

    let lexeme = String(source[startIdx..<index])

    // Check for diagram-specific hyphenated keywords
    if lexeme == "classDiagram" && peek() == "-" {
      // Check for classDiagram-v2
      let savedIndex = index
      let savedOffset = offset
      let savedLine = line
      let savedColumn = column
      advance() // -
      if hasPrefix("v2") {
        advance(); advance()
        let fullLexeme = String(source[startIdx..<index])
        let kind = resolveKeyword(fullLexeme)
        return MermaidToken(kind: kind, lexeme: fullLexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
      // Not -v2, restore
      index = savedIndex
      offset = savedOffset
      line = savedLine
      column = savedColumn
    }

    if lexeme == "stateDiagram" && peek() == "-" {
      // Check for stateDiagram-v2
      let savedIndex = index
      let savedOffset = offset
      let savedLine = line
      let savedColumn = column
      advance() // -
      if hasPrefix("v2") {
        advance(); advance()
        let fullLexeme = String(source[startIdx..<index])
        let kind = resolveKeyword(fullLexeme)
        return MermaidToken(kind: kind, lexeme: fullLexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
      // Not -v2, restore
      index = savedIndex
      offset = savedOffset
      line = savedLine
      column = savedColumn
    }

    if lexeme == "cherry" && peek() == "-" {
      // Check for cherry-pick
      let savedIndex = index
      let savedOffset = offset
      let savedLine = line
      let savedColumn = column
      advance() // -
      if hasPrefix("pick") {
        advance(); advance(); advance(); advance()
        let fullLexeme = String(source[startIdx..<index])
        let kind = resolveKeyword(fullLexeme)
        return MermaidToken(kind: kind, lexeme: fullLexeme, range: SourceRange(start: startPos, end: currentPosition))
      }
      // Not cherry-pick, restore
      index = savedIndex
      offset = savedOffset
      line = savedLine
      column = savedColumn
    }

    let kind = resolveKeyword(lexeme)
    return MermaidToken(kind: kind, lexeme: lexeme, range: SourceRange(start: startPos, end: currentPosition))
  }

  // MARK: - Arrow lookahead

  /// Check if the current position (which must be `-`) starts an arrow pattern
  /// in the current diagram mode. Does NOT consume any characters.
  func wouldStartArrow() -> Bool {
    guard peek() == "-" else { return false }
    let a1 = peek(ahead: 1)

    switch mode {
    case .flowchart:
      // Flowchart arrows start with -- or -.
      return a1 == "-" || a1 == "."

    case .sequence:
      // Sequence arrows: ->, ->>, -x, -), --, -->, -->>, --x, --)
      if a1 == ">" || a1 == "x" || a1 == ")" { return true }
      if a1 == "-" { return true } // -- starts dotted arrows
      return false

    case .classDiagram:
      // Class diagram arrows start with --
      return a1 == "-"

    case .stateDiagram:
      // State arrows: -->
      return a1 == "-"

    case .erDiagram:
      // ER: --
      return a1 == "-"

    default:
      return false
    }
  }

  // MARK: - Keyword resolution

  mutating func resolveKeyword(_ lexeme: String) -> MermaidTokenKind {
    // Diagram declarations (neutral mode)
    if mode == .neutral || pendingModeSwitch == nil {
      switch lexeme {
      case "flowchart":
        pendingModeSwitch = .flowchart
        return .kwFlowchart
      case "graph":
        pendingModeSwitch = .flowchart
        return .kwGraph
      case "sequenceDiagram":
        pendingModeSwitch = .sequence
        return .kwSequenceDiagram
      case "classDiagram":
        pendingModeSwitch = .classDiagram
        return .kwClassDiagram
      case "classDiagram-v2":
        pendingModeSwitch = .classDiagram
        return .kwClassDiagramV2
      case "stateDiagram-v2":
        pendingModeSwitch = .stateDiagram
        return .kwStateDiagramV2
      case "stateDiagram":
        pendingModeSwitch = .stateDiagram
        return .kwStateDiagram
      case "erDiagram":
        pendingModeSwitch = .erDiagram
        return .kwErDiagram
      case "gitGraph":
        pendingModeSwitch = .gitgraph
        return .kwGitGraph
      case "timeline":
        pendingModeSwitch = .timeline
        return .kwTimeline
      case "gantt":
        pendingModeSwitch = .gantt
        return .kwGantt
      default:
        break
      }
    }

    // Shared keywords (all modes)
    switch lexeme {
    case "end": return .kwEnd
    case "direction": return .kwDirection
    case "style" where mode == .flowchart: return .kwStyle
    case "classDef" where mode == .flowchart: return .kwClassDef
    case "click": return .kwClick
    case "accTitle": return .kwAccTitle
    case "accDescr": return .kwAccDescr
    default: break
    }

    // Mode-specific keywords
    switch mode {
    case .flowchart:
      switch lexeme {
      case "subgraph": return .kwSubgraph
      case "linkStyle": return .kwLinkStyle
      case "default": return .kwDefault
      case "class": return .kwClass
      default: break
      }

    case .sequence:
      switch lexeme {
      case "participant": return .kwParticipant
      case "actor": return .kwActor
      case "boundary": return .kwBoundary
      case "control": return .kwControl
      case "entity": return .kwEntity
      case "database": return .kwDatabase
      case "collections": return .kwCollections
      case "queue": return .kwQueue
      case "create": return .kwCreate
      case "destroy": return .kwDestroy
      case "activate": return .kwActivate
      case "deactivate": return .kwDeactivate
      case "Note": return .kwNote
      case "loop": return .kwLoop
      case "alt": return .kwAlt
      case "else": return .kwElse
      case "opt": return .kwOpt
      case "par": return .kwPar
      case "and": return .kwAnd
      case "critical": return .kwCritical
      case "option": return .kwOption
      case "break": return .kwBreak
      case "rect": return .kwRect
      case "box": return .kwBox
      case "autonumber": return .kwAutonumber
      case "as": return .kwAs
      case "link": return .kwLink
      case "links": return .kwLinks
      default: break
      }

    case .classDiagram:
      switch lexeme {
      case "class": return .kwClass
      case "namespace": return .kwNamespace
      case "note": return .kwNote
      case "style": return .kwStyle
      case "classDef": return .kwClassDef
      default: break
      }

    case .stateDiagram:
      switch lexeme {
      case "state": return .kwState
      case "note": return .kwNoteLC
      case "Note": return .kwNote
      case "classDef": return .kwClassDef
      case "class": return .kwClass
      default: break
      }

    case .erDiagram:
      break // No ER-specific keywords beyond shared

    case .gitgraph:
      switch lexeme {
      case "commit": return .kwCommit
      case "branch": return .kwBranch
      case "checkout": return .kwCheckout
      case "switch": return .kwSwitch
      case "merge": return .kwMerge
      case "cherry-pick": return .kwCherryPick
      default: break
      }

    case .timeline:
      switch lexeme.lowercased() {
      case "section": return .kwSection
      case "title": return .kwTitle
      default: break
      }

    case .gantt:
      switch lexeme.lowercased() {
      case "section": return .kwSection
      case "title": return .kwTitle
      case "dateformat": return .kwDateFormat
      case "axisformat": return .kwAxisFormat
      case "tickinterval": return .kwTickInterval
      case "excludes": return .kwExcludes
      case "includes": return .kwIncludes
      case "inclusiveenddates": return .kwInclusiveEndDates
      case "topaxis": return .kwTopAxis
      case "todaymarker": return .kwTodayMarker
      case "weekday": return .kwWeekday
      case "weekend": return .kwWeekend
      default: break
      }

    case .neutral:
      break
    }

    return .identifier(lexeme)
  }
}

// MARK: - Unicode.Scalar Helpers

extension Unicode.Scalar {
  var isASCIIDigit: Bool {
    value >= 0x30 && value <= 0x39 // 0-9
  }

  var isASCIIHexDigit: Bool {
    isASCIIDigit ||
    (value >= 0x41 && value <= 0x46) || // A-F
    (value >= 0x61 && value <= 0x66)     // a-f
  }

  /// Whether this scalar can start an identifier.
  /// Valid: Unicode letters (category L), underscore.
  var isIdentifierStart: Bool {
    if self == "_" { return true }
    return properties.isAlphabetic
  }

  /// Whether this scalar can continue an identifier.
  /// Valid: Unicode letters, digits, underscore, hyphen.
  var isIdentifierContinue: Bool {
    if self == "_" || self == "-" { return true }
    return properties.isAlphabetic || properties.numericType != nil
  }
}
