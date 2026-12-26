import ParserCore

public struct SqlLexer: Sendable {
  public let source: String
  public let config: any SqlDialectConfiguration
  public private(set) var diagnostics: DiagnosticCollection

  private let dialect: SqlDialect
  /// Whether this can be more than one expression, with the lines that only a script has.
  private let isScript: Bool
  private var utf8: String.UTF8View
  private var index: String.UTF8View.Index
  private var offset: Int
  private var line: Int
  private var column: Int

  /// What ends a statement behind a line with `DELIMITER`. Empty for the `;`.
  private var delimiter: [UInt8] = []
  private var head = StatementHead.none
  /// Whether a program of Oracle stands here. It goes on to the next `/`, so what is behind a `;` begins no line of SQL*Plus.
  private var isProgram = false
  /// Whether the rows for the `COPY` before this begin with the next line.
  private var hasRows = false
  /// Whether no line with `\.` follows, or none of the tags `$a$` has another one. Then nothing looks for them again.
  private var lacksRowEnd = false, lacksTagEnd = false
  /// The `/*!` whose text is read as code, until its `*/`.
  private var openCode: SourceRange?

  public init(_ source: String, dialect: SqlDialect = .ansi) {
    self.init(source, config: dialect.makeConfiguration())
  }

  public init(_ source: String, config: any SqlDialectConfiguration) {
    self.init(source, config: config, isScript: true)
  }

  init(_ source: String, config: any SqlDialectConfiguration, isScript: Bool) {
    var source = source
    source.makeContiguousUTF8() // `NSString` can give UTF-16, and there the way to a byte is long
    self.source = source
    self.config = config
    self.isScript = isScript
    self.dialect = config.dialect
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
    repeat { tokens.append(scanWithTrivia()) } while !tokens[tokens.count - 1].isEOF
    return tokens
  }

  /// Scan a single token with its trivia, for use by Sequence/IteratorProtocol.
  public mutating func scanNextToken() -> SqlToken? {
    let token = scanWithTrivia()
    return token.isEOF ? nil : token
  }

  /// The next token with what stands around it. At the end of the text, that with the kind `.eof`.
  private mutating func scanWithTrivia() -> SqlToken {
    let leading = collectTrivia(stopAtNewline: false)
    guard !isAtEnd else {
      if let openCode {
        diagnostics.append(.error("Unterminated block comment", at: openCode, code: SqlDiagnosticCode.unterminatedComment.rawValue))
        self.openCode = nil
      }
      let end = currentPosition()
      return SqlToken(kind: .eof, text: "", range: SourceRange(start: end, end: end), leadingTrivia: leading)
    }
    let token = scanToken()
    follow(token)
    let trailing = collectTrivia(stopAtNewline: true)
    // `SET ECHO OFF` of SQL*Plus needs no `;`.
    if head == .set && dialect.isAny(of: .oracle), case .newline? = trailing.pieces.last { head = .none }
    return SqlToken(kind: token.kind, text: token.text, range: token.range, leadingTrivia: leading, trailingTrivia: trailing)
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
    if !stopAtNewline, let rows = scanRows() { pieces.append(.data(rows)) }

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

      if isBlank(byte) {
        let start = currentPosition()
        while !isAtEnd && isBlank(currentByte) { advanceSimple() }
        let end = currentPosition()
        let text = SourceRange(start: start, end: end).substring(from: source)
        pieces.append(.whitespace(text))
        continue
      }

      if isLineComment(byte) {
        let start = currentPosition()
        // Consume until end of line (don't consume the newline)
        while !isAtEnd && currentByte != asciiLF && currentByte != asciiCR {
          advanceSimple()
        }
        let end = currentPosition()
        let text = SourceRange(start: start, end: end).substring(from: source)
        pieces.append(.singleLineComment(text))
        continue
      }

      // Code of MySQL: /*!50003 ... */
      if let length = byte == asciiSlash ? codeStartLength : byte == asciiStar && openCode != nil && peekNext() == asciiSlash ? 2 : nil {
        let sign = makeToken(.eof, length: length)
        openCode = byte == asciiSlash ? sign.range : nil
        pieces.append(.blockComment(sign.text))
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

      if let command = scanCommand() {
        pieces.append(.command(command))
        continue
      }

      // Not trivia — stop
      break
    }

    return SqlTrivia(pieces: pieces)
  }

  /// `--`, and in MySQL also `#`. There `5--1` is a number minus a negative one, so `--` needs a blank behind it.
  private func isLineComment(_ byte: UInt8) -> Bool {
    if byte == asciiHash { return dialect == .mysql }
    guard byte == asciiDash && peekNext() == asciiDash else { return false }
    guard dialect == .mysql, let next = peekAt(2) else { return true }
    return next <= asciiSpace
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
    if isDelimiter() { return makeToken(.semicolon, length: delimiter.count) }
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
    case asciiSlash where isRunSign:
      return makeSingleCharToken(.batchSeparator)
    case asciiBackslash where (peekNext() ?? 0) | 0x20 == asciiLowerG && dialect.isAny(of: .postgresql, .mysql): // `\gset`, `\G`
      return makeToken(.semicolon, length: lineLength)
    case asciiPlus, asciiDash, asciiStar, asciiSlash, asciiPercent, asciiEquals, asciiLessThan, asciiGreaterThan, asciiBang,
      asciiAmpersand, asciiPipe, asciiCaret, asciiTilde:
      return scanOperator()

    case asciiQuestion:
      return scanQuestion()

    case asciiHash:
      if dialect == .sqlServer { return scanIdentifierOrKeyword() }
      return dialect == .postgresql ? scanOperator() : scanUnknownChar()

      // Dot or decimal starting with .
    case asciiDot:
      if let next = peekNext(), isDigit(next) {
        return scanNumber()
      }
      return makeSingleCharToken(.dot)

      // Colon: :name or :: (PG cast)
    case asciiColon:
      return scanColon()

      // At-sign: @name
    case asciiAt:
      return isIdentStart(peekNext() ?? 0) || dialect != .postgresql ? scanAtParam() : scanOperator()

      // Dollar: $1 or $$ (PG dollar quoting)
    case asciiDollar:
      return scanDollar()

      // Texts
    case asciiSingleQuote:
      return scanStringLiteral(from: currentPosition())

    case asciiUpperN, asciiLowerN, asciiUpperQ, asciiLowerQ, asciiUpperE, asciiLowerE, asciiUpperX, asciiLowerX, asciiUpperB, asciiLowerB,
      asciiUpperU, asciiLowerU:
      return scanPrefixedLiteral() ?? scanIdentifierOrKeyword()

      // Quoted identifiers
    case asciiDoubleQuote:
      if config.identifierQuoteStyles.contains("\"") {
        return scanQuotedIdentifier(open: asciiDoubleQuote, close: asciiDoubleQuote)
      }
      return scanStringLiteral(from: currentPosition())

    case asciiBacktick:
      if config.identifierQuoteStyles.contains("`") {
        return scanQuotedIdentifier(open: asciiBacktick, close: asciiBacktick)
      }
      return scanUnknownChar()

    case asciiLeftBracket:
      if config.identifierQuoteStyles.contains("[") {
        return scanQuotedIdentifier(open: asciiLeftBracket, close: asciiRightBracket)
      }
      return makeSingleCharToken(.leftBracket)

    case asciiRightBracket:
      return makeSingleCharToken(.rightBracket)

      // Numbers
    case asciiZero...asciiNine:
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

  /// Advance one byte of any kind.
  private mutating func advance() {
    if currentByte == asciiLF || currentByte == asciiCR { advanceNewline() } else { advanceSimple() }
  }

  private func peekNext() -> UInt8? {
    guard !isAtEnd else { return nil }
    let next = utf8.index(after: index)
    guard next < utf8.endIndex else { return nil }
    return utf8[next]
  }

  private func peekAt(_ n: Int) -> UInt8? {
    guard let next = utf8.index(index, offsetBy: n, limitedBy: utf8.endIndex), next < utf8.endIndex else { return nil }
    return utf8[next]
  }

  // MARK: - Token Factories

  /// The token from `start` to the current character.
  private func makeToken(_ kind: SqlTokenKind, from start: SourcePosition) -> SqlToken {
    let range = SourceRange(start: start, end: currentPosition())
    return SqlToken(kind: kind, text: range.substring(from: source), range: range)
  }

  /// A token of the next `length` bytes.
  private mutating func makeToken(_ kind: SqlTokenKind, length: Int) -> SqlToken {
    let start = currentPosition()
    for _ in 0..<length { advanceSimple() }
    return makeToken(kind, from: start)
  }

  private mutating func makeSingleCharToken(_ kind: SqlTokenKind) -> SqlToken { makeToken(kind, length: 1) }

  // MARK: - Operators

  private mutating func scanOperator() -> SqlToken {
    let length = dialect == .postgresql ? postgresOperatorLength() : operatorLength()
    let end = utf8.index(index, offsetBy: length), text = String(source[index..<end])
    return makeToken(operatorKind(text), length: length)
  }

  /// How many signs from the current one on are one operator, in all dialects but PostgreSQL.
  private func operatorLength() -> Int {
    let next = peekNext()
    switch (currentByte, next) {
    case (asciiDash, asciiGreaterThan): return peekAt(2) == asciiGreaterThan ? 3 : 2
    case (asciiLessThan, asciiEquals): return dialect == .mysql && peekAt(2) == asciiGreaterThan ? 3 : 2
    case (asciiLessThan, asciiGreaterThan), (asciiLessThan, asciiLessThan), (asciiGreaterThan, asciiGreaterThan),
      (asciiGreaterThan, asciiEquals), (asciiBang, asciiEquals), (asciiEquals, asciiEquals), (asciiEquals, asciiGreaterThan),
      (asciiPipe, asciiPipe), (asciiAmpersand, asciiAmpersand): return 2
    case (asciiBang, asciiLessThan) where dialect == .sqlServer, (asciiBang, asciiGreaterThan) where dialect == .sqlServer: return 2
    case (let sign, asciiEquals) where dialect == .sqlServer ? "+-*/%&|^".utf8.contains(sign) : dialect == .oracle && "^~".utf8.contains(sign): return 2
    default: return 1
    }
  }

  /// PostgreSQL lets anybody define operators, so all signs that stand together are one. The exceptions are in its manual,
  /// but for `?` and `@name`: programs write their parameters so.
  private func postgresOperatorLength() -> Int {
    let signs = [asciiPlus, asciiDash]
    if index > utf8.startIndex, signs.contains(currentByte), signs.contains(utf8[utf8.index(before: index)]) { return 1 } // as the one before it
    var length = 0
    while let sign = peekAt(length), isOperatorSign(sign) {
      let next = peekAt(length + 1), last = length > 0 ? peekAt(length - 1) : nil
      if (sign, next) == (asciiDash, asciiDash) || (sign, next) == (asciiSlash, asciiStar) { break } // a comment
      if sign == asciiQuestion && last != asciiAt { break }
      if sign == asciiAt, let last, last != asciiAt, last != asciiLessThan, let next, isIdentStart(next) { break }
      length += 1
    }
    let hasOwnSign = (0..<length).contains { !"+-*/<>=".utf8.contains(peekAt($0)!) }
    while length > 1 && !hasOwnSign, let last = peekAt(length - 1), last == asciiPlus || last == asciiDash { length -= 1 } // a sign
    return length
  }

  private func isOperatorSign(_ byte: UInt8) -> Bool { "+-*/<>=~!@#%^&|?".utf8.contains(byte) }

  private func operatorKind(_ text: String) -> SqlTokenKind {
    switch text {
    case "+": .plus
    case "-": .minus
    case "*": .asterisk
    case "/": .slash
    case "%": .percent
    case "=", "==": .equals
    case "<>", "!=": .notEquals
    case "^=" where dialect == .oracle, "~=" where dialect == .oracle: .notEquals
    case "<": .lessThan
    case ">": .greaterThan
    case "<=": .lessOrEqual
    case ">=": .greaterOrEqual
    case "||": .doublePipe
    case "->": .arrow
    case "->>": .doubleArrow
    case "=>": .doubleArrowRight
    case "&": .bitwiseAnd
    case "|": .bitwiseOr
    case "^": .bitwiseXor
    case "~": .tilde
    case "<=>" where dialect == .mysql: .nullSafeEquals
    case "~*": .tildeAsterisk
    case "!~": .exclamationTilde
    case "!~*": .exclamationTildeAsterisk
    case "@>": .atGreaterThan
    case "<@": .lessThanAt
    case "!" where dialect != .postgresql && dialect != .mysql: .unknown(text)
    default: .otherOperator(text)
    }
  }

  // MARK: - Question Mark

  private mutating func scanQuestion() -> SqlToken {
    let next = peekNext()
    if let next, isDigit(next) { return scanNumberedParam() }
    if dialect == .postgresql && next != peekAt(2) { // `?||'%'` is a parameter with a text behind it
      if next == asciiPipe { return makeToken(.questionPipe, length: 2) }
      if next == asciiAmpersand { return makeToken(.questionAmpersand, length: 2) }
    }
    return makeSingleCharToken(.questionMark)
  }

  /// `$1`, `?1` or `:1`
  private mutating func scanNumberedParam() -> SqlToken {
    let start = currentPosition()
    advanceSimple()
    while !isAtEnd && isDigit(currentByte) { advanceSimple() }
    let token = makeToken(.eof, from: start)
    return SqlToken(kind: .numberedParam(token.text), text: token.text, range: token.range)
  }

  // MARK: - Colon

  private mutating func scanColon() -> SqlToken {
    if peekNext() == asciiColon { return makeToken(.doubleColon, length: 2) }
    if peekNext() == asciiEquals { return makeToken(.otherOperator(":="), length: 2) }
    if !isBehindOperand, let next = peekNext() {
      if isIdentStart(next) && !isFunction(at: 1) { return scanNamedParam() }
      if isDigit(next) && dialect != .postgresql { return scanNumberedParam() }
    }
    return makeSingleCharToken(.otherOperator(":")) // `a[1:2]`
  }

  /// Whether there is not even a blank between an operand and the current character.
  private var isBehindOperand: Bool {
    guard index > utf8.startIndex else { return false }
    let last = utf8[utf8.index(before: index)]
    return isIdentContinue(last) || [asciiRightParen, asciiRightBracket, asciiDoubleQuote, asciiSingleQuote].contains(last)
  }

  private func isFunction(at offset: Int) -> Bool {
    var end = offset
    while let next = peekAt(end), isIdentContinue(next) { end += 1 }
    return peekAt(end) == asciiLeftParen
  }

  // MARK: - Named Parameters

  /// `:name`, `@name`, `$name`, or `@@name`, whose name is `@name`
  private mutating func scanNamedParam() -> SqlToken {
    let start = currentPosition()
    advanceSimple()
    let nameStart = currentPosition()
    advanceSimple() // a letter or the second `@`
    advanceName()
    return makeToken(.namedParam(makeToken(.eof, from: nameStart).text), from: start)
  }

  private mutating func scanAtParam() -> SqlToken {
    if let next = peekNext(), isIdentStart(next) || next == asciiAt { return scanNamedParam() }
    return scanUnknownChar()
  }

  // MARK: - Dollar

  private mutating func scanDollar() -> SqlToken {
    guard let next = peekNext() else { return scanUnknownChar() }
    if isDigit(next) { return dialect == .sqlServer ? scanMoney() : scanNumberedParam() }
    if dialect.isAny(of: .postgresql), let text = scanDollarQuotedString() { return text }
    return isIdentStart(next) && dialect != .postgresql ? scanNamedParam() : scanUnknownChar()
  }

  /// `$1.50`
  private mutating func scanMoney() -> SqlToken {
    var length = 1 + digitCount(from: 1, isDigit)
    if peekAt(length) == asciiDot { length += 1 + digitCount(from: length + 1, isDigit) }
    let token = makeToken(.eof, length: length)
    return SqlToken(kind: .decimalLiteral(token.text), text: token.text, range: token.range)
  }

  /// `$$…$$` or `$tag$…$tag$`, or nil if no tag begins here. In a script of any database, the tag must stand there twice.
  private mutating func scanDollarQuotedString() -> SqlToken? {
    var tag = [asciiDollar]
    while let byte = peekAt(tag.count), byte != asciiDollar {
      guard tag.count == 1 ? isIdentStart(byte) : isIdentContinue(byte) else { return nil }
      tag.append(byte)
    }
    let isStrict = dialect == .ansi && tag.count > 1 // There, `$a$` can be a parameter of SQLite.
    guard peekAt(tag.count) == asciiDollar && !(isStrict && lacksTagEnd) else { return nil }
    tag.append(asciiDollar)
    var ahead = self
    for _ in tag { ahead.advanceSimple() }
    let text = ahead.scanText(from: currentPosition(), until: tag, name: "dollar-quoted string")
    if isStrict && ahead.diagnostics.count > diagnostics.count {
      lacksTagEnd = true
      return nil
    }
    self = ahead
    return text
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

  /// A text without escapes from the current character up to `end`. The token begins at `start`.
  private mutating func scanText(from start: SourcePosition, until end: [UInt8], name: String) -> SqlToken {
    let textStart = currentPosition()
    while !isAtEnd && !matchesSequence(end) { advance() }
    let text = makeToken(.eof, from: textStart).text
    if isAtEnd { reportUnterminated(name, from: start) } else { for _ in end { advanceSimple() } }
    return makeToken(.stringLiteral(text), from: start)
  }

  private mutating func reportUnterminated(_ name: String, from start: SourcePosition) {
    diagnostics.append(Diagnostic.error(
      "Unterminated \(name)", at: SourceRange(start: start, end: currentPosition()), code: SqlDiagnosticCode.unterminatedString.rawValue))
  }

  /// A literal that begins with a letter: `N'…'` for any alphabet, `X'…'` for bytes, `B'…'` for bits, `E'…'` with escapes
  /// in PostgreSQL, `Q'[…]'` in Oracle, `U&'…'` with codes of characters. Nil if the letter begins a name.
  private mutating func scanPrefixedLiteral() -> SqlToken? {
    let start = currentPosition(), letter = currentByte | 0x20
    if dialect == .oracle, let length = letter == asciiLowerQ ? 1 : letter == asciiLowerN && (peekNext() ?? 0) | 0x20 == asciiLowerQ ? 2 : nil,
      peekAt(length) == asciiSingleQuote {
      for _ in 0...length { advanceSimple() }
      return scanAlternativeQuotes(from: start)
    }
    if letter == asciiLowerU, dialect == .ansi || dialect == .postgresql, peekNext() == asciiAmpersand,
      let quote = peekAt(2), quote == asciiSingleQuote || quote == asciiDoubleQuote {
      return scanUnicodeLiteral(from: start)
    }
    guard peekNext() == asciiSingleQuote else { return nil }
    switch letter {
    case asciiLowerN:
      advanceSimple()
      return scanStringLiteral(from: start)
    case asciiLowerE where dialect == .postgresql:
      advanceSimple()
      return scanStringLiteral(from: start, isPostgresEscape: true)
    case asciiLowerX, asciiLowerB:
      return scanByteLiteral(isHex: letter == asciiLowerX)
    default:
      return nil
    }
  }

  /// `U&'\0061'`, or a name `U&"\0061"`.
  private mutating func scanUnicodeLiteral(from start: SourcePosition) -> SqlToken {
    advanceSimple()
    advanceSimple()
    let isName = currentByte == asciiDoubleQuote
    let token = isName ? scanQuotedIdentifier(open: asciiDoubleQuote, close: asciiDoubleQuote) : scanStringLiteral(from: start)
    let source = switch token.kind {
    case .quotedIdentifier(let text), .stringLiteral(let text): text
    default: ""
    }
    let text = unicodeText(source)
    if text == nil { reportInvalidEscape(from: start) }
    return makeToken(isName ? .quotedIdentifier(text ?? source) : .stringLiteral(text ?? source), from: start)
  }

  /// `[it's]'` with any other brackets or signs. The current character is the first behind the quote.
  private mutating func scanAlternativeQuotes(from start: SourcePosition) -> SqlToken {
    var end = [asciiSingleQuote]
    if !isAtEnd {
      let open = decodeUTF8Scalar()
      let close: Unicode.Scalar = switch open { case "[": "]" case "{": "}" case "(": ")" case "<": ">" default: open }
      end = Array(String(close).utf8) + end
    }
    return scanText(from: start, until: end, name: "string literal")
  }

  /// A text in quotes. The current character is the quote, and `start` the first character of the token.
  private mutating func scanStringLiteral(from start: SourcePosition, isPostgresEscape: Bool = false) -> SqlToken {
    let quote = currentByte, isMySQLEscape = config.stringEscapeStyle == .backslashAndDoubled
    var content: [UInt8] = [], hasInvalidEscape = false
    advanceSimple()
    let textStart = currentPosition()

    while !isAtEnd {
      let byte = currentByte
      if byte == quote {
        guard peekNext() == quote else { break }
        advanceSimple() // the first of two
      } else if byte == asciiBackslash && (isPostgresEscape || isMySQLEscape) {
        guard peekNext() != nil else { advanceSimple(); break }
        if let bytes = isPostgresEscape ? postgresEscape() : mysqlEscape() { content += bytes } else { hasInvalidEscape = true }
        continue
      }
      content.append(currentByte)
      advance()
    }

    let source = makeToken(.eof, from: textStart).text
    if isAtEnd { reportUnterminated("string literal", from: start) } else { advanceSimple() }
    guard !hasInvalidEscape, let text = String(validating: content, as: UTF8.self) else {
      reportInvalidEscape(from: start)
      return makeToken(.stringLiteral(source), from: start)
    }
    return makeToken(.stringLiteral(text), from: start)
  }

  private mutating func reportInvalidEscape(from start: SourcePosition) {
    diagnostics.append(Diagnostic.error(
      "An escape sequence in this text is no character", at: SourceRange(start: start, end: currentPosition()),
      code: SqlDiagnosticCode.invalidEscapeSequence.rawValue))
  }

  /// `text` with a character in the place of each `\0061` and `\+000061`. Nil if a code is no character.
  private func unicodeText(_ text: String) -> String? {
    var result = String.UnicodeScalarView(), rest = text.unicodeScalars[...]
    while let next = rest.popFirst() {
      guard next == "\\" else { result.append(next); continue }
      if rest.first == "\\" { result.append(rest.removeFirst()); continue }
      let length = rest.first == "+" ? 6 : 4
      if length == 6 { rest.removeFirst() }
      let digits = rest.prefix(length)
      guard digits.count == length, digits.allSatisfy(\.properties.isASCIIHexDigit),
        let code = UInt32(String(digits), radix: 16), let character = Unicode.Scalar(code) else { return nil }
      result.append(character)
      rest.removeFirst(length)
    }
    return String(result)
  }

  /// The bytes of the escape that begins at the current backslash. An unknown one is the character itself.
  private mutating func mysqlEscape() -> [UInt8] {
    advanceSimple() // backslash
    let byte = currentByte
    let known: UInt8? = switch byte {
    case asciiZero: 0
    case asciiLowerB: 0x08
    case asciiLowerN: asciiLF
    case asciiLowerR: asciiCR
    case asciiLowerT: asciiTab
    case asciiUpperZ: 0x1A
    default: nil
    }
    advance()
    // `\%` and `\_` keep their backslash for LIKE. Of a character with several bytes, the others follow as they are.
    return byte == asciiPercent || byte == asciiUnderscore ? [asciiBackslash, byte] : [known ?? byte]
  }

  /// The same for PostgreSQL. Nil if the code is no character.
  private mutating func postgresEscape() -> [UInt8]? {
    advanceSimple() // backslash
    let byte = currentByte
    advance()
    switch byte {
    case asciiLowerB: return [0x08]
    case asciiLowerF: return [0x0C]
    case asciiLowerN: return [asciiLF]
    case asciiLowerR: return [asciiCR]
    case asciiLowerT: return [asciiTab]
    case asciiZero...asciiSeven:
      return [UInt8(truncatingIfNeeded: scanCode(upTo: 2, radix: 8, from: UInt32(byte - asciiZero)).code)]
    case asciiLowerX:
      let (code, digits) = scanCode(upTo: 2, radix: 16)
      return digits == 0 ? [byte] : [UInt8(code)]
    case asciiLowerU, asciiUpperU:
      let length = byte == asciiLowerU ? 4 : 8
      var (code, digits) = scanCode(upTo: length, radix: 16)
      guard digits == length else { return nil }
      if 0xD800..<0xDC00 ~= code, !isAtEnd, currentByte == asciiBackslash, peekNext() == asciiLowerU { // UTF-16: two codes
        advanceSimple()
        advanceSimple()
        let second = scanCode(upTo: 4, radix: 16).code
        guard 0xDC00..<0xE000 ~= second else { return nil }
        code = 0x10000 + (code - 0xD800) << 10 + (second - 0xDC00)
      }
      return Unicode.Scalar(code).map { Array(String($0).utf8) }
    default:
      return [byte]
    }
  }

  /// Reads up to `count` digits. Returns their value behind the digits of `first`, and how many there were.
  private mutating func scanCode(upTo count: Int, radix: UInt32, from first: UInt32 = 0) -> (code: UInt32, digits: Int) {
    var code = first, digits = 0
    while digits < count, !isAtEnd, let digit = Character(Unicode.Scalar(currentByte)).hexDigitValue, digit < radix {
      code = code * radix + UInt32(digit)
      digits += 1
      advanceSimple()
    }
    return (code, digits)
  }

  // MARK: - Hex Literals

  /// `X'1F'` or `B'101'`, or nil if something else is in the quotes. Then the letter is a name.
  private mutating func scanByteLiteral(isHex: Bool) -> SqlToken? {
    var length = 2
    while let byte = peekAt(length), isHex ? isHexDigit(byte) : byte == asciiZero || byte == asciiOne { length += 1 }
    guard peekAt(length) == asciiSingleQuote else { return nil }
    let token = makeToken(.eof, length: length + 1), digits = String(token.text.dropFirst(2).dropLast())
    return SqlToken(kind: isHex ? .hexLiteral(digits) : .bitLiteral(digits), text: token.text, range: token.range)
  }

  // MARK: - Numbers

  private mutating func scanNumber() -> SqlToken {
    if let token = scanRadixNumber() { return token }
    let whole = digitCount(from: 0, isDigit)
    var length = whole
    if peekAt(length) == asciiDot { length += 1 + digitCount(from: length + 1, isDigit) }
    if dialect == .mysql, length == whole, isIdentContinue(peekAt(length) ?? 0), !isDelimiter(at: length), !hasExponent(at: length) {
      return scanIdentifierOrKeyword() // a name like `2020_sales`
    }
    if hasExponent(at: length) {
      let sign = isDigit(peekAt(length + 1)!) ? 0 : 1
      length += 1 + sign + digitCount(from: length + 1 + sign, isDigit)
    }
    let token = makeToken(.eof, length: length)
    return SqlToken(kind: length == whole ? .integerLiteral(token.text) : .decimalLiteral(token.text), text: token.text, range: token.range)
  }

  /// `e5`, `E-5` or `e+5`
  private func hasExponent(at offset: Int) -> Bool {
    guard let letter = peekAt(offset), letter | 0x20 == asciiLowerE, let next = peekAt(offset + 1) else { return false }
    return isDigit(next) || (next == asciiPlus || next == asciiDash) && isDigit(peekAt(offset + 2) ?? 0)
  }

  /// `0xFF`, `0b101`, `0o17`
  private mutating func scanRadixNumber() -> SqlToken? {
    guard currentByte == asciiZero, let letter = peekNext().map({ $0 | 0x20 }) else { return nil }
    let highest: UInt8
    switch letter {
    case asciiLowerX: highest = asciiNine
    case asciiLowerB: highest = asciiOne
    case asciiLowerO: highest = asciiSeven
    default: return nil
    }
    let count = digitCount(from: 2) { letter == asciiLowerX ? isHexDigit($0) : asciiZero...highest ~= $0 }
    guard count > 0 || letter == asciiLowerX && dialect == .sqlServer, !isIdentContinue(peekAt(2 + count) ?? 0) else { return nil }
    let token = makeToken(.eof, length: 2 + count), text = token.text
    let kind: SqlTokenKind = letter == asciiLowerX ? .hexLiteral(text) : letter == asciiLowerB ? .bitLiteral(text) : .integerLiteral(text)
    return SqlToken(kind: kind, text: text, range: token.range)
  }

  /// How many digits stand at `offset`. They can be in groups: `1_000_000`.
  private func digitCount(from offset: Int, _ isValid: (UInt8) -> Bool) -> Int {
    var count = 0
    while let byte = peekAt(offset + count) {
      guard isValid(byte) || byte == asciiUnderscore && count > 0 && dialect != .mysql && isValid(peekAt(offset + count + 1) ?? 0) else { break }
      count += 1
    }
    return count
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
        if (close != asciiRightBracket || dialect == .sqlServer) && peekNext() == close {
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
    if let length = separatorLength { return makeToken(.batchSeparator, length: length) }
    let start = currentPosition()
    advanceName()
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let text = range.substring(from: source)
    let upper = text.uppercased()

    // Check if it's a reserved keyword
    if config.reservedKeywords.contains(upper) {
      return SqlToken(kind: .keyword(upper), text: text, range: range)
    }

    return SqlToken(kind: .identifier(text), text: text, range: range)
  }

  /// Goes on to the end of the name here. A delimiter such as `$$` does not belong to it.
  private mutating func advanceName() {
    while !isAtEnd && isIdentContinue(currentByte) && !(currentByte == asciiDollar && isDelimiter()) { advanceSimple() }
  }

  // MARK: - Scripts

  /// What the first words of a statement say about the lines in it and behind it.
  private enum StatementHead {
    /// A statement begins here.
    case none
    case set, create, createType, copy, copyFrom, copyFromStdin
    case other
  }

  /// Keeps what `token` says about the lines that follow.
  private mutating func follow(_ token: SqlToken) {
    switch token.kind {
    case .semicolon, .batchSeparator:
      hasRows = head == .copyFromStdin && !lacksRowEnd
      isProgram = isProgram && token.kind == .semicolon
      head = .none
      return
    case .equals where head == .set: head = .other // This one is no line of SQL*Plus.
    default: if head == .other { return }
    }
    let word = token.word
    switch head {
    case .none:
      head = word == "SET" ? .set : word == "CREATE" ? .create : word == "COPY" ? .copy : .other
      isProgram = isProgram || dialect.isAny(of: .oracle) && (word == "DECLARE" || word == "BEGIN")
    case .create:
      if ["OR", "REPLACE", "EDITIONABLE", "NONEDITIONABLE"].contains(word) { break }
      isProgram = isProgram || dialect.isAny(of: .oracle) && ["FUNCTION", "PROCEDURE", "TRIGGER", "PACKAGE"].contains(word)
      head = word == "TYPE" ? .createType : .other
    case .createType:
      isProgram = isProgram || dialect.isAny(of: .oracle) && word == "BODY"
      head = .other
    case .copy: if word == "FROM" { head = .copyFrom }
    case .copyFrom: head = word == "STDIN" ? .copyFromStdin : .copy
    case .set, .copyFromStdin, .other: break
    }
  }

  /// Consumes the rows behind `COPY … FROM stdin`, with the line `\.` that ends them. Nil if there are none here.
  private mutating func scanRows() -> String? {
    guard hasRows else { return nil }
    hasRows = false
    let start = currentPosition()
    guard start.column == 0 else { return nil } // Something else stands behind the `;`.
    var ahead = self
    while !ahead.isAtEnd {
      let length = ahead.lineLength, isLast = length == 2 && ahead.currentByte == asciiBackslash && ahead.peekNext() == asciiDot
      for _ in 0..<length { ahead.advanceSimple() }
      if isLast {
        self = ahead
        return makeToken(.eof, from: start).text
      }
      ahead.advanceNewline()
    }
    lacksRowEnd = true
    return nil
  }

  /// Consumes a line for the program that runs the script: `DELIMITER //`, `\connect a`. Nil if another one stands here.
  private mutating func scanCommand() -> String? {
    guard isScript && head == .none && (isFirstInLine || currentByte == asciiBackslash) else { return nil }
    let isCommand: Bool
    switch currentByte {
    case asciiBackslash: isCommand = dialect.isAny(of: .postgresql) && peekNext() ?? 0 > asciiSpace
    case asciiDot: isCommand = dialect.isAny(of: .sqlite) && isIdentStart(peekNext() ?? 0)
    case asciiColon: isCommand = dialect.isAny(of: .sqlServer) && sqlcmdCommands.contains(word(at: 1)) && !argument.isEmpty
    // In the other dialects, `@` begins a variable.
    case asciiAt:
      isCommand = dialect == .oracle || dialect == .ansi && text(at: 0) { $0 > asciiSpace }.uppercased().contains(".SQL")
    default:
      let word = word(at: 0)
      let isClient = dialect.isAny(of: .mysql) && mysqlCommands.contains(word) && !argument.isEmpty
      if isClient && word == "DELIMITER" { delimiter = Array(argument.utf8) }
      isCommand = isClient || dialect.isAny(of: .oracle) && !isProgram && oracleCommands.contains(word)
    }
    return isCommand ? makeToken(.eof, length: lineLength).text : nil
  }

  /// The second word of the line, as it stands there.
  private var argument: String {
    var length = 0
    while peekAt(length) ?? 0 > asciiSpace { length += 1 }
    while isBlank(peekAt(length) ?? 0) { length += 1 }
    return text(at: length) { $0 > asciiSpace }
  }

  /// How long the `/*!50003` is behind which MySQL runs what stands in the comment. Nil if this is another comment.
  private var codeStartLength: Int? {
    guard peekNext() == asciiStar && peekAt(2) == asciiBang && dialect.isAny(of: .mysql) else { return nil }
    let digits = digitCount(from: 3, isDigit)
    if peekAt(3) == asciiNine && peekAt(4) == asciiNine { return nil } // for a version that will never be
    return digits > 0 || dialect == .mysql ? 3 + digits : nil
  }

  /// How long the `GO` is that ends a batch in SQL Server, with the number behind it: `GO 5`. Nil if this is a name.
  private var separatorLength: Int? {
    guard isScript && currentByte | 0x20 == asciiLowerG && dialect.isAny(of: .sqlServer) else { return nil }
    guard isFirstInLine && word(at: 0) == "GO" else { return nil }
    var length = 2
    while isBlank(peekAt(length) ?? 0) { length += 1 }
    let digits = digitCount(from: length, isDigit)
    length = digits > 0 ? length + digits : 2
    return isLastInLine(at: length) ? length : nil
  }

  /// Whether the `/` here ends a statement or a program in Oracle, and is no division.
  private var isRunSign: Bool {
    guard isScript && dialect.isAny(of: .oracle) && isFirstInLine && isLastInLine(at: 1) else { return false }
    if dialect == .oracle || head == .none { return true }
    var ahead = self
    ahead.advanceSimple()
    (ahead.head, ahead.isProgram) = (.none, false)
    _ = ahead.collectTrivia(stopAtNewline: false)
    return ahead.isAtEnd || statementWords.contains(ahead.word(at: 0))
  }

  /// Whether what ends a statement behind `DELIMITER` stands `offset` bytes on.
  private func isDelimiter(at offset: Int = 0) -> Bool {
    !delimiter.isEmpty && delimiter.indices.allSatisfy { peekAt(offset + $0) == delimiter[$0] }
  }

  /// Whether only blanks stand before this in its line.
  private var isFirstInLine: Bool {
    let last = utf8[..<index].last { !isBlank($0) }
    return last == nil || last == asciiLF || last == asciiCR
  }

  /// Whether nothing but comments or a `;` follows in the line, from `offset` bytes on.
  private func isLastInLine(at offset: Int) -> Bool {
    var end = offset, isInComment = false
    while let byte = peekAt(end), byte != asciiLF && byte != asciiCR {
      let next = peekAt(end + 1)
      if isInComment ? byte == asciiStar && next == asciiSlash : byte == asciiSlash && next == asciiStar {
        isInComment.toggle()
        end += 1
      } else if !isInComment && !isBlank(byte) {
        return byte == asciiSemicolon || byte == asciiDash && next == asciiDash
      }
      end += 1
    }
    return true
  }

  /// How many bytes there are up to the end of the line.
  private var lineLength: Int {
    var length = 0
    while let byte = peekAt(length), byte != asciiLF && byte != asciiCR { length += 1 }
    return length
  }

  /// The word that stands `offset` bytes on in capital letters, or "" if there is none.
  private func word(at offset: Int) -> String { text(at: offset, while: isIdentContinue).uppercased() }

  /// The text from `offset` bytes on, up to the first byte that does not fit.
  private func text(at offset: Int, while fits: (UInt8) -> Bool) -> String {
    var end = offset
    while let byte = peekAt(end), fits(byte) { end += 1 }
    return String(source[utf8.index(index, offsetBy: offset)..<utf8.index(index, offsetBy: end)])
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

  private func isBlank(_ byte: UInt8) -> Bool {
    byte == asciiSpace || byte == asciiTab || byte == 0x0B || byte == 0x0C // the last two: line and page
  }

  private func isIdentStart(_ byte: UInt8) -> Bool {
    (byte >= asciiLowerA && byte <= asciiLowerZ)
    || (byte >= asciiUpperA && byte <= asciiUpperZ)
    || byte == asciiUnderscore
    || byte >= 0x80 // Allow non-ASCII (Unicode identifiers)
  }

  private func isIdentContinue(_ byte: UInt8) -> Bool {
    isIdentStart(byte) || isDigit(byte) || byte == asciiDollar || byte == asciiHash && (dialect == .sqlServer || dialect == .oracle)
  }
}

/// The commands of the programs that run a script: `mysql`, `sqlcmd` and SQL*Plus. They end with their line.
private let mysqlCommands: Set = ["DELIMITER", "SOURCE"]
private let sqlcmdCommands: Set = ["CONNECT", "ERROR", "ON", "OUT", "R", "SETVAR"]
private let oracleCommands: Set = [
  "ACCEPT", "CLEAR", "COLUMN", "CONNECT", "DEFINE", "EXIT", "HOST", "PAUSE", "PROMPT", "QUIT", "REM", "REMARK", "SPOOL", "UNDEFINE",
  "VARIABLE", "WHENEVER",
]

// MARK: - ASCII Constants

private let asciiLF: UInt8 = 0x0A        // \n
private let asciiCR: UInt8 = 0x0D        // \r
private let asciiSpace: UInt8 = 0x20
private let asciiTab: UInt8 = 0x09
private let asciiBang: UInt8 = 0x21      // !
private let asciiDoubleQuote: UInt8 = 0x22 // "
private let asciiHash: UInt8 = 0x23      // #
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
private let asciiSeven: UInt8 = 0x37     // 7
private let asciiNine: UInt8 = 0x39      // 9
private let asciiColon: UInt8 = 0x3A     // :
private let asciiSemicolon: UInt8 = 0x3B // ;
private let asciiLessThan: UInt8 = 0x3C  // <
private let asciiEquals: UInt8 = 0x3D    // =
private let asciiGreaterThan: UInt8 = 0x3E // >
private let asciiQuestion: UInt8 = 0x3F  // ?
private let asciiAt: UInt8 = 0x40        // @
private let asciiUpperA: UInt8 = 0x41    // A
private let asciiUpperB: UInt8 = 0x42    // B
private let asciiUpperE: UInt8 = 0x45    // E
private let asciiUpperF: UInt8 = 0x46    // F
private let asciiUpperN: UInt8 = 0x4E    // N
private let asciiUpperQ: UInt8 = 0x51    // Q
private let asciiUpperU: UInt8 = 0x55    // U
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
private let asciiLowerG: UInt8 = 0x67    // g
private let asciiLowerN: UInt8 = 0x6E    // n
private let asciiLowerO: UInt8 = 0x6F    // o
private let asciiLowerQ: UInt8 = 0x71    // q
private let asciiLowerR: UInt8 = 0x72    // r
private let asciiLowerT: UInt8 = 0x74    // t
private let asciiLowerU: UInt8 = 0x75    // u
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
