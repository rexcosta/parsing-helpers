import ParserCore

public struct SqlLexer: Sendable {
  public let source: String
  public let config: any SqlDialectConfiguration
  public private(set) var diagnostics: DiagnosticCollection

  private var utf8: String.UTF8View
  private var index: String.UTF8View.Index
  private var offset: Int
  private var line: Int
  private var column: Int

  public init(_ source: String, dialect: SqlDialect = .ansi) {
    self.source = source
    self.config = dialect.makeConfiguration()
    self.diagnostics = DiagnosticCollection()
    self.utf8 = source.utf8
    self.index = source.utf8.startIndex
    self.offset = 0
    self.line = 0
    self.column = 0
  }

  public init(_ source: String, config: any SqlDialectConfiguration) {
    self.source = source
    self.config = config
    self.diagnostics = DiagnosticCollection()
    self.utf8 = source.utf8
    self.index = source.utf8.startIndex
    self.offset = 0
    self.line = 0
    self.column = 0
  }

  // MARK: - Public API

  public mutating func tokenize() -> [SqlToken] {
    var tokens: [SqlToken] = []

    while !isAtEnd {
      // Collect leading trivia
      let leading = collectTrivia(stopAtNewline: false)

      guard !isAtEnd else {
        // Only trivia left — attach to EOF
        let eofPos = currentPosition()
        let eofRange = SourceRange(start: eofPos, end: eofPos)
        tokens.append(SqlToken(
          kind: .eof,
          text: "",
          range: eofRange,
          leadingTrivia: leading,
          trailingTrivia: .empty
        ))
        return tokens
      }

      // Scan the main token
      var token = scanToken()

      // Collect trailing trivia (only whitespace on same line, stop at newline)
      let trailing = collectTrivia(stopAtNewline: true)

      token = SqlToken(
        kind: token.kind,
        text: token.text,
        range: token.range,
        leadingTrivia: leading,
        trailingTrivia: trailing
      )
      tokens.append(token)
    }

    // Append EOF
    let eofPos = currentPosition()
    let eofRange = SourceRange(start: eofPos, end: eofPos)
    tokens.append(SqlToken(
      kind: .eof,
      text: "",
      range: eofRange,
      leadingTrivia: .empty,
      trailingTrivia: .empty
    ))

    return tokens
  }

  /// Scan a single token with its trivia, for use by Sequence/IteratorProtocol.
  public mutating func scanNextToken() -> SqlToken? {
    guard !isAtEnd else { return nil }

    let leading = collectTrivia(stopAtNewline: false)

    guard !isAtEnd else {
      // Only trivia left - return nil (EOF)
      return nil
    }

    var token = scanToken()
    let trailing = collectTrivia(stopAtNewline: true)

    token = SqlToken(
      kind: token.kind,
      text: token.text,
      range: token.range,
      leadingTrivia: leading,
      trailingTrivia: trailing
    )

    if token.kind == .eof { return nil }
    return token
  }

  /// Create an EOF token at the current position.
  public func makeEOFToken() -> SqlToken {
    let eofPos = currentPosition()
    let eofRange = SourceRange(start: eofPos, end: eofPos)
    return SqlToken(kind: .eof, text: "", range: eofRange, leadingTrivia: .empty, trailingTrivia: .empty)
  }

  // MARK: - Trivia Collection

  /// Collect whitespace, comments, and newlines as trivia.
  /// If `stopAtNewline` is true, stop after collecting the first newline
  /// (used for trailing trivia — don't gobble next line's leading trivia).
  private mutating func collectTrivia(stopAtNewline: Bool) -> SqlTrivia {
    var pieces: [SqlTrivia.Piece] = []

    while !isAtEnd {
      let byte = currentByte

      // Newline
      if byte == asciiLF {
        let start = currentPosition()
        advanceNewline()
        let end = currentPosition()
        let text = SourceRange(start: start, end: end).substring(from: source)
        pieces.append(.newline(text))
        if stopAtNewline { break }
        continue
      }

      if byte == asciiCR {
        let start = currentPosition()
        advanceNewline()
        let end = currentPosition()
        let text = SourceRange(start: start, end: end).substring(from: source)
        pieces.append(.newline(text))
        if stopAtNewline { break }
        continue
      }

      // Whitespace (space, tab)
      if byte == asciiSpace || byte == asciiTab {
        let start = currentPosition()
        while !isAtEnd {
          let b = currentByte
          if b == asciiSpace || b == asciiTab {
            advanceSimple()
          } else {
            break
          }
        }
        let end = currentPosition()
        let text = SourceRange(start: start, end: end).substring(from: source)
        pieces.append(.whitespace(text))
        continue
      }

      // Single-line comment: --
      if byte == asciiDash && peekNext() == asciiDash {
        let start = currentPosition()
        // Consume until end of line (don't consume the newline)
        advanceSimple() // first -
        advanceSimple() // second -
        while !isAtEnd && currentByte != asciiLF && currentByte != asciiCR {
          advanceSimple()
        }
        let end = currentPosition()
        let text = SourceRange(start: start, end: end).substring(from: source)
        pieces.append(.singleLineComment(text))
        continue
      }

      // Block comment: /* ... */
      if byte == asciiSlash && peekNext() == asciiStar {
        let start = currentPosition()
        let commentText = scanBlockCommentText()
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        _ = range
        pieces.append(.blockComment(commentText))
        continue
      }

      // Not trivia — stop
      break
    }

    return SqlTrivia(pieces: pieces)
  }

  /// Scan a block comment including delimiters, handling nesting for PG.
  /// Returns the raw text. Reports diagnostic for unterminated comments.
  private mutating func scanBlockCommentText() -> String {
    let start = currentPosition()
    let nested = config.supportsNestedBlockComments
    var depth = 0

    // Consume /*
    advanceSimple() // /
    advanceSimple() // *
    depth = 1

    while !isAtEnd && depth > 0 {
      let byte = currentByte

      if byte == asciiSlash && peekNext() == asciiStar && nested {
        advanceSimple() // /
        advanceSimple() // *
        depth += 1
        continue
      }

      if byte == asciiStar && peekNext() == asciiSlash {
        advanceSimple() // *
        advanceSimple() // /
        depth -= 1
        continue
      }

      // Handle newlines for position tracking
      if byte == asciiLF || byte == asciiCR {
        advanceNewline()
      } else {
        advanceSimple()
      }
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)

    if depth > 0 {
      diagnostics.append(Diagnostic.error(
        "Unterminated block comment",
        at: range,
        code: SqlDiagnosticCode.unterminatedComment.rawValue
      ))
    }

    return text
  }

  // MARK: - Token Scanning

  private mutating func scanToken() -> SqlToken {
    let byte = currentByte

    switch byte {
      // Single-char punctuation
    case asciiLeftParen:
      return makeSingleCharToken(.leftParen)
    case asciiRightParen:
      return makeSingleCharToken(.rightParen)
    case asciiComma:
      return makeSingleCharToken(.comma)
    case asciiSemicolon:
      return makeSingleCharToken(.semicolon)
    case asciiPlus:
      return makeSingleCharToken(.plus)
    case asciiStar:
      return makeSingleCharToken(.asterisk)
    case asciiPercent:
      return makeSingleCharToken(.percent)
    case asciiQuestion:
      return scanQuestion()

    case asciiAmpersand:
      return makeSingleCharToken(.bitwiseAnd)

    case asciiCaret:
      return makeSingleCharToken(.bitwiseXor)

    case asciiTilde:
      return scanTilde()

      // Dot or decimal starting with .
    case asciiDot:
      if let next = peekNext(), isDigit(next) {
        return scanNumber()
      }
      return makeSingleCharToken(.dot)

      // Minus: -, ->, ->>
    case asciiDash:
      return scanMinusOrArrow()

      // Slash (already handled comments in trivia, so this is division)
    case asciiSlash:
      return makeSingleCharToken(.slash)

      // Equals or => (named parameter)
    case asciiEquals:
      if peekNext() == asciiGreaterThan {
        return makeTwoCharToken(.doubleArrowRight)
      }
      return makeSingleCharToken(.equals)

      // Less: <, <=, <>, <>
    case asciiLessThan:
      return scanLessThan()

      // Greater: >, >=
    case asciiGreaterThan:
      if peekNext() == asciiEquals {
        return makeTwoCharToken(.greaterOrEqual)
      }
      return makeSingleCharToken(.greaterThan)

      // Bang: !=, !~, !~*
    case asciiBang:
      return scanBang()

      // Pipe: |, ||
    case asciiPipe:
      if peekNext() == asciiPipe {
        return makeTwoCharToken(.doublePipe)
      }
      return makeSingleCharToken(.bitwiseOr)

      // Colon: :name or :: (PG cast)
    case asciiColon:
      return scanColon()

      // At-sign: @name
    case asciiAt:
      return scanAtParam()

      // Dollar: $1 or $$ (PG dollar quoting)
    case asciiDollar:
      return scanDollar()

      // String literal
    case asciiSingleQuote:
      return scanStringLiteral()

      // Hex literal X'...' or x'...'
    case asciiUpperX, asciiLowerX:
      if peekNext() == asciiSingleQuote {
        return scanHexStringLiteral()
      }
      return scanIdentifierOrKeyword()

      // PostgreSQL escape string E'...'
    case asciiUpperE, asciiLowerE:
      if config.dialect == .postgresql && peekNext() == asciiSingleQuote {
        return scanEscapeStringLiteral()
      }
      return scanIdentifierOrKeyword()

      // Quoted identifiers
    case asciiDoubleQuote:
      if config.identifierQuoteStyles.contains("\"") {
        return scanQuotedIdentifier(open: asciiDoubleQuote, close: asciiDoubleQuote)
      }
      return scanUnknownChar()

    case asciiBacktick:
      if config.identifierQuoteStyles.contains("`") {
        return scanQuotedIdentifier(open: asciiBacktick, close: asciiBacktick)
      }
      return scanUnknownChar()

    case asciiLeftBracket:
      if config.identifierQuoteStyles.contains("[") {
        return scanQuotedIdentifier(open: asciiLeftBracket, close: asciiRightBracket)
      }
      return scanUnknownChar()

      // Numbers
    case asciiZero:
      // Could be 0x hex literal
      if peekNext() == asciiLowerX || peekNext() == asciiUpperX {
        return scanHexNumberLiteral()
      }
      return scanNumber()

    case asciiOne...asciiNine:
      return scanNumber()

      // Identifiers / keywords
    case _ where isIdentStart(byte):
      return scanIdentifierOrKeyword()

    default:
      return scanUnknownChar()
    }
  }

  // MARK: - Position & Navigation Helpers

  private var isAtEnd: Bool {
    index >= utf8.endIndex
  }

  private var currentByte: UInt8 {
    utf8[index]
  }

  private func currentPosition() -> SourcePosition {
    SourcePosition(offset: offset, line: line, column: column)
  }

  /// Advance one byte that is NOT a newline.
  private mutating func advanceSimple() {
    guard !isAtEnd else { return }
    index = utf8.index(after: index)
    offset += 1
    column += 1
  }

  /// Advance over a newline character (LF, CR, or CRLF).
  private mutating func advanceNewline() {
    guard !isAtEnd else { return }
    let byte = utf8[index]
    if byte == asciiCR {
      index = utf8.index(after: index)
      offset += 1
      // CRLF
      if !isAtEnd && utf8[index] == asciiLF {
        index = utf8.index(after: index)
        offset += 1
      }
      line += 1
      column = 0
    } else if byte == asciiLF {
      index = utf8.index(after: index)
      offset += 1
      line += 1
      column = 0
    }
  }

  private func peek() -> UInt8? {
    guard !isAtEnd else { return nil }
    return utf8[index]
  }

  private func peekNext() -> UInt8? {
    guard !isAtEnd else { return nil }
    let next = utf8.index(after: index)
    guard next < utf8.endIndex else { return nil }
    return utf8[next]
  }

  private func peekAt(_ n: Int) -> UInt8? {
    var idx = index
    for _ in 0..<n {
      guard idx < utf8.endIndex else { return nil }
      idx = utf8.index(after: idx)
    }
    guard idx < utf8.endIndex else { return nil }
    return utf8[idx]
  }

  // MARK: - Token Factories

  private mutating func makeSingleCharToken(_ kind: SqlTokenKind) -> SqlToken {
    let start = currentPosition()
    advanceSimple()
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    return SqlToken(kind: kind, text: text, range: range)
  }

  private mutating func makeTwoCharToken(_ kind: SqlTokenKind) -> SqlToken {
    let start = currentPosition()
    advanceSimple()
    advanceSimple()
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    return SqlToken(kind: kind, text: text, range: range)
  }

  private mutating func makeThreeCharToken(_ kind: SqlTokenKind) -> SqlToken {
    let start = currentPosition()
    advanceSimple()
    advanceSimple()
    advanceSimple()
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    return SqlToken(kind: kind, text: text, range: range)
  }

  // MARK: - Minus / Arrow

  private mutating func scanMinusOrArrow() -> SqlToken {
    let start = currentPosition()
    let next = peekNext()

    if next == asciiGreaterThan {
      // -> or ->>
      advanceSimple() // -
      advanceSimple() // >
      if !isAtEnd && currentByte == asciiGreaterThan {
        advanceSimple() // >
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        return SqlToken(kind: .doubleArrow, text: "->>", range: range)
      }
      let end = currentPosition()
      let range = SourceRange(start: start, end: end)
      return SqlToken(kind: .arrow, text: "->", range: range)
    }

    return makeSingleCharToken(.minus)
  }

  // MARK: - Question Mark

  private mutating func scanQuestion() -> SqlToken {
    let next = peekNext()
    if config.dialect == .postgresql {
      if next == asciiPipe {
        return makeTwoCharToken(.questionPipe)
      }
      if next == asciiAmpersand {
        return makeTwoCharToken(.questionAmpersand)
      }
    }
    return makeSingleCharToken(.questionMark)
  }

  // MARK: - Tilde

  private mutating func scanTilde() -> SqlToken {
    if config.dialect == .postgresql && peekNext() == asciiStar {
      return makeTwoCharToken(.tildeAsterisk)
    }
    return makeSingleCharToken(.tilde)
  }

  // MARK: - Bang

  private mutating func scanBang() -> SqlToken {
    let next = peekNext()
    if next == asciiEquals {
      return makeTwoCharToken(.notEquals)
    }
    if config.dialect == .postgresql && next == asciiTilde {
      // !~ or !~*
      if peekAt(2) == asciiStar {
        return makeThreeCharToken(.exclamationTildeAsterisk)
      }
      return makeTwoCharToken(.exclamationTilde)
    }
    return scanUnknownChar()
  }

  // MARK: - Less Than

  private mutating func scanLessThan() -> SqlToken {
    let next = peekNext()
    if next == asciiEquals {
      // Could be <= or <=> (MySQL null-safe equals)
      if config.dialect == .mysql && peekAt(2) == asciiGreaterThan {
        return makeThreeCharToken(.nullSafeEquals)
      }
      return makeTwoCharToken(.lessOrEqual)
    }
    if next == asciiGreaterThan {
      return makeTwoCharToken(.notEquals)
    }
    if next == asciiAt && config.dialect == .postgresql {
      return makeTwoCharToken(.lessThanAt)
    }
    return makeSingleCharToken(.lessThan)
  }

  // MARK: - Colon

  private mutating func scanColon() -> SqlToken {
    let start = currentPosition()
    let next = peekNext()

    // :: (double colon, PG cast)
    if next == asciiColon && config.dialect == .postgresql {
      return makeTwoCharToken(.doubleColon)
    }

    // :name (named parameter)
    if let next = next, isIdentStart(next) {
      advanceSimple() // consume :
      let nameStart = currentPosition()
      while !isAtEnd && isIdentContinue(currentByte) {
        advanceSimple()
      }
      let end = currentPosition()
      let range = SourceRange(start: start, end: end)
      let text = range.substring(from: source)
      let name = SourceRange(start: nameStart, end: end).substring(from: source)
      return SqlToken(kind: .namedParam(name), text: text, range: range)
    }

    // Just a colon — treat as unknown
    return scanUnknownChar()
  }

  // MARK: - At-sign Parameter

  private mutating func scanAtParam() -> SqlToken {
    let start = currentPosition()

    // @> (PostgreSQL contains operator)
    if config.dialect == .postgresql && peekNext() == asciiGreaterThan {
      return makeTwoCharToken(.atGreaterThan)
    }

    advanceSimple() // @

    if !isAtEnd && isIdentStart(currentByte) {
      while !isAtEnd && isIdentContinue(currentByte) {
        advanceSimple()
      }
      let end = currentPosition()
      let range = SourceRange(start: start, end: end)
      let text = range.substring(from: source)
      let name = String(text.dropFirst()) // drop @
      return SqlToken(kind: .namedParam(name), text: text, range: range)
    }

    // @@ (SQL Server global variables)
    if !isAtEnd && currentByte == asciiAt {
      advanceSimple() // second @
      while !isAtEnd && isIdentContinue(currentByte) {
        advanceSimple()
      }
      let end = currentPosition()
      let range = SourceRange(start: start, end: end)
      let text = range.substring(from: source)
      let name = String(text.dropFirst()) // drop first @
      return SqlToken(kind: .namedParam(name), text: text, range: range)
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    return SqlToken(kind: .unknown("@"), text: "@", range: range)
  }

  // MARK: - Dollar

  private mutating func scanDollar() -> SqlToken {
    let start = currentPosition()

    // Check for $N (numbered param)
    if let next = peekNext(), isDigit(next) {
      advanceSimple() // $
      while !isAtEnd && isDigit(currentByte) {
        advanceSimple()
      }
      let end = currentPosition()
      let range = SourceRange(start: start, end: end)
      let text = range.substring(from: source)
      return SqlToken(kind: .numberedParam(text), text: text, range: range)
    }

    // Check for $$ dollar-quoted string (PostgreSQL)
    if config.dialect == .postgresql && peekNext() == asciiDollar {
      return scanDollarQuotedString(start: start)
    }

    // Check for $tag$...$tag$ dollar-quoted string (PostgreSQL)
    if config.dialect == .postgresql {
      if let next = peekNext(), isIdentStart(next) || next == asciiDollar {
        return scanDollarQuotedString(start: start)
      }
    }

    // Unknown $
    return scanUnknownChar()
  }

  // MARK: - Dollar-Quoted String (PostgreSQL)

  private mutating func scanDollarQuotedString(start: SourcePosition) -> SqlToken {
    // Read the opening tag: $tag$ or $$
    advanceSimple() // first $
    let tagContentStart = currentPosition()
    while !isAtEnd && currentByte != asciiDollar {
      advanceSimple()
    }
    let tagContentEnd = currentPosition()

    guard !isAtEnd else {
      // Unterminated
      let end = currentPosition()
      let range = SourceRange(start: start, end: end)
      let text = range.substring(from: source)
      diagnostics.append(Diagnostic.error(
        "Unterminated dollar-quoted string",
        at: range,
        code: SqlDiagnosticCode.unterminatedString.rawValue
      ))
      return SqlToken(kind: .stringLiteral(text), text: text, range: range)
    }

    advanceSimple() // closing $ of opening tag
    let openTag = SourceRange(start: tagContentStart, end: tagContentEnd).substring(from: source)
    let closeTag = "$" + openTag + "$"
    let closeTagUTF8 = Array(closeTag.utf8)

    // Scan body until we find the closing tag
    while !isAtEnd {
      if currentByte == asciiDollar && matchesSequence(closeTagUTF8) {
        // Found closing tag — consume it
        for _ in closeTagUTF8 {
          if currentByte == asciiLF || currentByte == asciiCR {
            advanceNewline()
          } else {
            advanceSimple()
          }
        }
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let text = range.substring(from: source)
        // Content is between opening and closing tags
        let fullOpen = "$" + openTag + "$"
        let fullClose = closeTag
        let content = String(text.dropFirst(fullOpen.count).dropLast(fullClose.count))
        return SqlToken(kind: .stringLiteral(content), text: text, range: range)
      }

      if currentByte == asciiLF || currentByte == asciiCR {
        advanceNewline()
      } else {
        advanceSimple()
      }
    }

    // Unterminated
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated dollar-quoted string",
      at: range,
      code: SqlDiagnosticCode.unterminatedString.rawValue
    ))
    let fullOpen = "$" + openTag + "$"
    let content = String(text.dropFirst(fullOpen.count))
    return SqlToken(kind: .stringLiteral(content), text: text, range: range)
  }

  private func matchesSequence(_ seq: [UInt8]) -> Bool {
    var idx = index
    for byte in seq {
      guard idx < utf8.endIndex else { return false }
      guard utf8[idx] == byte else { return false }
      idx = utf8.index(after: idx)
    }
    return true
  }

  // MARK: - String Literals

  private mutating func scanStringLiteral() -> SqlToken {
    let start = currentPosition()
    advanceSimple() // opening '

    var content = ""

    while !isAtEnd {
      let byte = currentByte

      if byte == asciiSingleQuote {
        // Check for escaped '' (doubled quote)
        if peekNext() == asciiSingleQuote {
          advanceSimple() // first '
          advanceSimple() // second '
          content.append("'")
          continue
        }
        // End of string
        advanceSimple() // closing '
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let text = range.substring(from: source)
        return SqlToken(kind: .stringLiteral(content), text: text, range: range)
      }

      if byte == asciiBackslash && config.stringEscapeStyle == .backslashAndDoubled {
        // MySQL backslash escapes
        advanceSimple() // backslash
        if !isAtEnd {
          let escaped = currentByte
          switch escaped {
          case asciiSingleQuote: content.append("'")
          case asciiDoubleQuote: content.append("\"")
          case asciiBackslash: content.append("\\")
          case asciiLowerN: content.append("\n")
          case asciiLowerR: content.append("\r")
          case asciiLowerT: content.append("\t")
          case asciiZero: content.append("\0")
          default: content.append("\\"); content.append(Character(UnicodeScalar(escaped)))
          }
          advanceSimple()
        }
        continue
      }

      // Handle newlines inside strings (multi-line strings)
      if byte == asciiLF || byte == asciiCR {
        let nlStart = currentPosition()
        advanceNewline()
        let nlEnd = currentPosition()
        content += SourceRange(start: nlStart, end: nlEnd).substring(from: source)
        continue
      }

      // Regular character — may be multi-byte UTF-8
      content += String(decodeUTF8Scalar())
    }

    // Unterminated string
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated string literal",
      at: range,
      code: SqlDiagnosticCode.unterminatedString.rawValue
    ))
    return SqlToken(kind: .stringLiteral(content), text: text, range: range)
  }

  // MARK: - PostgreSQL E'...' Escape Strings

  private mutating func scanEscapeStringLiteral() -> SqlToken {
    let start = currentPosition()
    advanceSimple() // E or e
    advanceSimple() // opening '

    var content = ""

    while !isAtEnd {
      let byte = currentByte

      if byte == asciiSingleQuote {
        // Doubled quote
        if peekNext() == asciiSingleQuote {
          advanceSimple()
          advanceSimple()
          content.append("'")
          continue
        }
        // End of string
        advanceSimple()
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let text = range.substring(from: source)
        return SqlToken(kind: .stringLiteral(content), text: text, range: range)
      }

      if byte == asciiBackslash {
        advanceSimple() // backslash
        if !isAtEnd {
          let escaped = currentByte
          switch escaped {
          case asciiSingleQuote: content.append("'")
          case asciiBackslash: content.append("\\")
          case asciiLowerN: content.append("\n")
          case asciiLowerR: content.append("\r")
          case asciiLowerT: content.append("\t")
          case asciiLowerB: content.append("\u{08}")
          case asciiLowerF: content.append("\u{0C}")
          default: content.append("\\"); content.append(Character(UnicodeScalar(escaped)))
          }
          advanceSimple()
        }
        continue
      }

      if byte == asciiLF || byte == asciiCR {
        let nlStart = currentPosition()
        advanceNewline()
        let nlEnd = currentPosition()
        content += SourceRange(start: nlStart, end: nlEnd).substring(from: source)
        continue
      }

      content += String(decodeUTF8Scalar())
    }

    // Unterminated
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated string literal",
      at: range,
      code: SqlDiagnosticCode.unterminatedString.rawValue
    ))
    return SqlToken(kind: .stringLiteral(content), text: text, range: range)
  }

  // MARK: - Hex Literals

  /// Scan X'FF' or x'FF' style hex literals.
  private mutating func scanHexStringLiteral() -> SqlToken {
    let start = currentPosition()
    advanceSimple() // X or x
    advanceSimple() // opening '

    var hexContent = ""

    while !isAtEnd {
      let byte = currentByte
      if byte == asciiSingleQuote {
        advanceSimple() // closing '
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let text = range.substring(from: source)
        return SqlToken(kind: .hexLiteral(hexContent), text: text, range: range)
      }
      if isHexDigit(byte) {
        hexContent.append(Character(UnicodeScalar(byte)))
        advanceSimple()
      } else {
        // Invalid hex char — keep consuming until quote
        hexContent.append(Character(UnicodeScalar(byte)))
        advanceSimple()
      }
    }

    // Unterminated
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated hex string literal",
      at: range,
      code: SqlDiagnosticCode.unterminatedString.rawValue
    ))
    return SqlToken(kind: .hexLiteral(hexContent), text: text, range: range)
  }

  /// Scan 0xFF style hex number literals.
  private mutating func scanHexNumberLiteral() -> SqlToken {
    let start = currentPosition()
    advanceSimple() // 0
    advanceSimple() // x or X

    var hexContent = "0x"
    while !isAtEnd && isHexDigit(currentByte) {
      hexContent.append(Character(UnicodeScalar(currentByte)))
      advanceSimple()
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    return SqlToken(kind: .hexLiteral(hexContent), text: text, range: range)
  }

  // MARK: - Numbers

  private mutating func scanNumber() -> SqlToken {
    let start = currentPosition()
    var hasDecimalPoint = false
    var hasExponent = false

    // Leading dot (like .5)
    if !isAtEnd && currentByte == asciiDot {
      hasDecimalPoint = true
      advanceSimple() // .
      while !isAtEnd && isDigit(currentByte) {
        advanceSimple()
      }
    } else {
      // Integer part
      while !isAtEnd && isDigit(currentByte) {
        advanceSimple()
      }

      // Fractional part
      if !isAtEnd && currentByte == asciiDot {
        // Make sure it's not a method call like 5.something
        // But we just consume the dot and digits
        hasDecimalPoint = true
        advanceSimple() // .
        while !isAtEnd && isDigit(currentByte) {
          advanceSimple()
        }
      }
    }

    // Exponent part
    if !isAtEnd && (currentByte == asciiLowerE || currentByte == asciiUpperE) {
      hasExponent = true
      advanceSimple() // e/E
      if !isAtEnd && (currentByte == asciiPlus || currentByte == asciiDash) {
        advanceSimple() // + or -
      }
      while !isAtEnd && isDigit(currentByte) {
        advanceSimple()
      }
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)

    let kind: SqlTokenKind
    if hasDecimalPoint || hasExponent {
      kind = .decimalLiteral(text)
    } else {
      kind = .integerLiteral(text)
    }

    return SqlToken(kind: kind, text: text, range: range)
  }

  // MARK: - Quoted Identifiers

  private mutating func scanQuotedIdentifier(open: UInt8, close: UInt8) -> SqlToken {
    let start = currentPosition()
    advanceSimple() // opening delimiter

    var content = ""

    while !isAtEnd {
      let byte = currentByte

      if byte == close {
        // Check for doubled delimiter (escape)
        if close != asciiRightBracket && peekNext() == close {
          advanceSimple() // first close
          advanceSimple() // second close
          content.append(Character(UnicodeScalar(close)))
          continue
        }
        // End of quoted identifier
        advanceSimple() // closing delimiter
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let text = range.substring(from: source)
        return SqlToken(kind: .quotedIdentifier(content), text: text, range: range)
      }

      if byte == asciiLF || byte == asciiCR {
        let nlStart = currentPosition()
        advanceNewline()
        let nlEnd = currentPosition()
        content += SourceRange(start: nlStart, end: nlEnd).substring(from: source)
        continue
      }

      content += String(decodeUTF8Scalar())
    }

    // Unterminated
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated quoted identifier",
      at: range,
      code: SqlDiagnosticCode.unterminatedQuotedIdentifier.rawValue
    ))
    return SqlToken(kind: .quotedIdentifier(content), text: text, range: range)
  }

  // MARK: - Identifiers & Keywords

  private mutating func scanIdentifierOrKeyword() -> SqlToken {
    let start = currentPosition()

    while !isAtEnd && isIdentContinue(currentByte) {
      advanceSimple()
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    let upper = text.uppercased()

    // Check for GO batch separator (SQL Server)
    if config.dialect == .sqlServer && upper == "GO" {
      return SqlToken(kind: .batchSeparator, text: text, range: range)
    }

    // Check if it's a reserved keyword
    if config.reservedKeywords.contains(upper) {
      return SqlToken(kind: .keyword(upper), text: text, range: range)
    }

    return SqlToken(kind: .identifier(text), text: text, range: range)
  }

  // MARK: - Unknown Characters

  private mutating func scanUnknownChar() -> SqlToken {
    let start = currentPosition()
    let scalar = decodeUTF8Scalar()
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = String(scalar)
    return SqlToken(kind: .unknown(text), text: text, range: range)
  }

  // MARK: - UTF-8 Decoding

  private mutating func decodeUTF8Scalar() -> Unicode.Scalar {
    let byte0 = currentByte
    if byte0 < 0x80 {
      advanceSimple()
      return Unicode.Scalar(byte0)
    } else if byte0 < 0xC0 {
      advanceSimple()
      return Unicode.Scalar(0xFFFD)!
    } else if byte0 < 0xE0 {
      let b0 = UInt32(byte0)
      advanceSimple()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b1 = UInt32(currentByte)
      advanceSimple()
      let value = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
      return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
    } else if byte0 < 0xF0 {
      let b0 = UInt32(byte0)
      advanceSimple()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b1 = UInt32(currentByte)
      advanceSimple()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b2 = UInt32(currentByte)
      advanceSimple()
      let value = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
      return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
    } else {
      let b0 = UInt32(byte0)
      advanceSimple()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b1 = UInt32(currentByte)
      advanceSimple()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b2 = UInt32(currentByte)
      advanceSimple()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b3 = UInt32(currentByte)
      advanceSimple()
      let value = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F)
      return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
    }
  }

  // MARK: - Character Classification

  private func isDigit(_ byte: UInt8) -> Bool {
    byte >= asciiZero && byte <= asciiNine
  }

  private func isHexDigit(_ byte: UInt8) -> Bool {
    isDigit(byte)
    || (byte >= asciiLowerA && byte <= asciiLowerF)
    || (byte >= asciiUpperA && byte <= asciiUpperF)
  }

  private func isIdentStart(_ byte: UInt8) -> Bool {
    (byte >= asciiLowerA && byte <= asciiLowerZ)
    || (byte >= asciiUpperA && byte <= asciiUpperZ)
    || byte == asciiUnderscore
    || byte >= 0x80 // Allow non-ASCII (Unicode identifiers)
  }

  private func isIdentContinue(_ byte: UInt8) -> Bool {
    isIdentStart(byte) || isDigit(byte)
  }
}

// MARK: - ASCII Constants

private let asciiLF: UInt8 = 0x0A        // \n
private let asciiCR: UInt8 = 0x0D        // \r
private let asciiSpace: UInt8 = 0x20
private let asciiTab: UInt8 = 0x09
private let asciiBang: UInt8 = 0x21      // !
private let asciiDoubleQuote: UInt8 = 0x22 // "
private let asciiDollar: UInt8 = 0x24    // $
private let asciiPercent: UInt8 = 0x25   // %
private let asciiSingleQuote: UInt8 = 0x27 // '
private let asciiLeftParen: UInt8 = 0x28 // (
private let asciiRightParen: UInt8 = 0x29 // )
private let asciiStar: UInt8 = 0x2A      // *
private let asciiPlus: UInt8 = 0x2B      // +
private let asciiComma: UInt8 = 0x2C     // ,
private let asciiDash: UInt8 = 0x2D      // -
private let asciiDot: UInt8 = 0x2E       // .
private let asciiSlash: UInt8 = 0x2F     // /
private let asciiZero: UInt8 = 0x30      // 0
private let asciiOne: UInt8 = 0x31       // 1
private let asciiNine: UInt8 = 0x39      // 9
private let asciiColon: UInt8 = 0x3A     // :
private let asciiSemicolon: UInt8 = 0x3B // ;
private let asciiLessThan: UInt8 = 0x3C  // <
private let asciiEquals: UInt8 = 0x3D    // =
private let asciiGreaterThan: UInt8 = 0x3E // >
private let asciiQuestion: UInt8 = 0x3F  // ?
private let asciiAt: UInt8 = 0x40        // @
private let asciiUpperA: UInt8 = 0x41    // A
private let asciiUpperE: UInt8 = 0x45    // E
private let asciiUpperF: UInt8 = 0x46    // F
private let asciiUpperX: UInt8 = 0x58    // X
private let asciiUpperZ: UInt8 = 0x5A    // Z
private let asciiLeftBracket: UInt8 = 0x5B  // [
private let asciiBackslash: UInt8 = 0x5C // \.
private let asciiRightBracket: UInt8 = 0x5D // ]
private let asciiUnderscore: UInt8 = 0x5F // _
private let asciiBacktick: UInt8 = 0x60  // `
private let asciiLowerA: UInt8 = 0x61    // a
private let asciiLowerB: UInt8 = 0x62    // b
private let asciiLowerE: UInt8 = 0x65    // e
private let asciiLowerF: UInt8 = 0x66    // f
private let asciiLowerN: UInt8 = 0x6E    // n
private let asciiLowerR: UInt8 = 0x72    // r
private let asciiLowerT: UInt8 = 0x74    // t
private let asciiLowerX: UInt8 = 0x78    // x
private let asciiLowerZ: UInt8 = 0x7A    // z
private let asciiCaret: UInt8 = 0x5E     // ^
private let asciiAmpersand: UInt8 = 0x26 // &
private let asciiPipe: UInt8 = 0x7C      // |
private let asciiTilde: UInt8 = 0x7E     // ~

// MARK: - Sequence / IteratorProtocol

extension SqlLexer: Sequence, IteratorProtocol {
  public mutating func next() -> SqlToken? {
    return scanNextToken()
  }
}
