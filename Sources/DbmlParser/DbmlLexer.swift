import ParserCore

struct DbmlLexer: Sendable {
  let source: String
  private(set) var diagnostics: DiagnosticCollection

  private var utf8: String.UTF8View
  private var index: String.UTF8View.Index
  private var offset: Int
  private var line: Int
  private var column: Int

  init(_ source: String) {
    self.source = source
    self.diagnostics = DiagnosticCollection()
    self.utf8 = source.utf8
    self.index = source.utf8.startIndex
    self.offset = 0
    self.line = 0
    self.column = 0

    // Strip UTF-8 BOM if present
    if utf8.count >= 3 {
      var i = utf8.startIndex
      let b0 = utf8[i]; i = utf8.index(after: i)
      let b1 = utf8[i]; i = utf8.index(after: i)
      let b2 = utf8[i]
      if b0 == 0xEF && b1 == 0xBB && b2 == 0xBF {
        self.index = utf8.index(after: i)
        self.offset = 3
      }
    }
  }

  // MARK: - Keywords

  /// In small letters. A text can write them in any case.
  private static let keywords: [String: DbmlTokenKind] = [
    "project": .kwProject,
    "table": .kwTable,
    "enum": .kwEnum,
    "ref": .kwRef,
    "tablegroup": .kwTableGroup,
    "tablepartial": .kwTablePartial,
    "note": .kwNote,
    "indexes": .kwIndexes,
    "checks": .kwChecks,
    "records": .kwRecords,
    "as": .kwAs,
    "null": .kwNull,
    "not": .kwNot,
    "unique": .kwUnique,
    "pk": .kwPk,
    "primary": .kwPrimary,
    "key": .kwKey,
    "increment": .kwIncrement,
    "default": .kwDefault,
    "type": .kwType,
    "name": .kwName,
    "cascade": .kwCascade,
    "restrict": .kwRestrict,
    "set": .kwSet,
    "no": .kwNo,
    "action": .kwAction,
    "delete": .kwDelete,
    "update": .kwUpdate,
    "headercolor": .kwHeadercolor,
    "color": .kwColor,
    "true": .kwTrue,
    "false": .kwFalse,
    "btree": .kwBtree,
    "hash": .kwHash,
    "check": .kwCheck
  ]
  private static let longestKeyword = "tablepartial".utf8.count

  // MARK: - Tokenize

  mutating func tokenize() -> [DbmlToken] {
    var tokens: [DbmlToken] = []

    while !isAtEnd {
      let ch = currentByte

      switch ch {
        // Newlines
      case UInt8(ascii: "\n"):
        tokens.append(scanNewlineLF())
      case UInt8(ascii: "\r"):
        tokens.append(scanNewlineCR())

        // Whitespace
      case UInt8(ascii: " "), UInt8(ascii: "\t"):
        skipWhitespace()

        // Comments
      case UInt8(ascii: "/"):
        if peekNext() == UInt8(ascii: "/") {
          tokens.append(scanComment())
        } else if peekNext() == UInt8(ascii: "*") {
          tokens.append(scanBlockComment())
        } else {
          tokens.append(scanUnknown())
        }

        // Punctuation
      case UInt8(ascii: "{"):
        tokens.append(makeSingleToken(.leftBrace, literal: "{"))
      case UInt8(ascii: "}"):
        tokens.append(makeSingleToken(.rightBrace, literal: "}"))
      case UInt8(ascii: "["):
        tokens.append(makeSingleToken(.leftBracket, literal: "["))
      case UInt8(ascii: "]"):
        tokens.append(makeSingleToken(.rightBracket, literal: "]"))
      case UInt8(ascii: "("):
        tokens.append(makeSingleToken(.leftParen, literal: "("))
      case UInt8(ascii: ")"):
        tokens.append(makeSingleToken(.rightParen, literal: ")"))
      case UInt8(ascii: ":"):
        tokens.append(makeSingleToken(.colon, literal: ":"))
      case UInt8(ascii: ","):
        tokens.append(makeSingleToken(.comma, literal: ","))
      case UInt8(ascii: "."):
        tokens.append(isAtFraction ? scanNumber() : makeSingleToken(.dot, literal: "."))
      case UInt8(ascii: ";"):
        tokens.append(makeSingleToken(.semicolon, literal: ";"))
      case UInt8(ascii: "~"):
        tokens.append(makeSingleToken(.tilde, literal: "~"))
      case UInt8(ascii: "+"):
        tokens.append(makeSingleToken(.plus, literal: "+"))

        // Relationship operators
      case UInt8(ascii: "<"):
        tokens.append(scanLessThan())
      case UInt8(ascii: ">"):
        tokens.append(makeSingleToken(.greaterThan, literal: ">"))
      case UInt8(ascii: "-"):
        tokens.append(makeSingleToken(.dash, literal: "-"))
      case UInt8(ascii: "?"):
        tokens.append(makeSingleToken(.questionMark, literal: "?"))

        // Strings
      case UInt8(ascii: "'"):
        tokens.append(scanSingleQuotedString())
      case UInt8(ascii: "\""):
        tokens.append(scanDoubleQuotedIdentifier())
      case UInt8(ascii: "`"):
        tokens.append(scanExpressionLiteral())

        // Hex color
      case UInt8(ascii: "#"):
        tokens.append(scanHexColor())

        // Numbers
      case UInt8(ascii: "0")...UInt8(ascii: "9"):
        tokens.append(scanNumber())

        // Identifiers / keywords
      case UInt8(ascii: "a")...UInt8(ascii: "z"),
        UInt8(ascii: "A")...UInt8(ascii: "Z"),
        UInt8(ascii: "_"):
        tokens.append(scanIdentifierOrKeyword())

      default:
        // Unicode identifiers or unknown
        if ch >= 0x80 {
          tokens.append(scanIdentifierOrKeyword())
        } else {
          tokens.append(scanUnknown())
        }
      }
    }

    let eofPos = currentPosition()
    let eofRange = SourceRange(start: eofPos, end: eofPos)
    tokens.append(DbmlToken(kind: .eof, literal: "", range: eofRange))

    return tokens
  }

  // MARK: - Position Helpers

  private var isAtEnd: Bool {
    index >= utf8.endIndex
  }

  private var currentByte: UInt8 {
    utf8[index]
  }

  private func currentPosition() -> SourcePosition {
    SourcePosition(offset: offset, line: line, column: column)
  }

  private mutating func advanceOne() {
    guard !isAtEnd else { return }
    index = utf8.index(after: index)
    offset += 1
    column += 1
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

  // MARK: - Simple Tokens

  private mutating func makeSingleToken(_ kind: DbmlTokenKind, literal: String) -> DbmlToken {
    let start = currentPosition()
    advanceOne()
    let end = currentPosition()
    return DbmlToken(kind: kind, literal: literal, range: SourceRange(start: start, end: end))
  }

  // MARK: - Newlines

  private mutating func scanNewlineLF() -> DbmlToken {
    let start = currentPosition()
    index = utf8.index(after: index)
    offset += 1
    line += 1
    column = 0
    let end = currentPosition()
    return DbmlToken(kind: .newline, literal: "\n", range: SourceRange(start: start, end: end))
  }

  private mutating func scanNewlineCR() -> DbmlToken {
    let start = currentPosition()
    index = utf8.index(after: index)
    offset += 1
    // Check for \r\n
    if !isAtEnd && utf8[index] == UInt8(ascii: "\n") {
      index = utf8.index(after: index)
      offset += 1
    }
    line += 1
    column = 0
    let end = currentPosition()
    return DbmlToken(kind: .newline, literal: "\r\n", range: SourceRange(start: start, end: end))
  }

  /// Goes behind a line break that belongs to a token.
  private mutating func skipLineBreak() {
    let isReturn = currentByte == UInt8(ascii: "\r")
    advanceOne()
    if isReturn && peek() == UInt8(ascii: "\n") { advanceOne() }
    line += 1
    column = 0
  }

  // MARK: - Whitespace

  private mutating func skipWhitespace() {
    while !isAtEnd {
      let byte = currentByte
      if byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") {
        advanceOne()
      } else {
        break
      }
    }
  }

  // MARK: - Comments

  private mutating func scanComment() -> DbmlToken {
    let start = currentPosition()
    advanceOne() // consume first /
    advanceOne() // consume second /

    // Read to end of line
    while !isAtEnd {
      let byte = currentByte
      if byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") {
        break
      }
      advanceOne()
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    return DbmlToken(kind: .comment, literal: literal, range: range)
  }

  /// `/* … */`, maybe over several lines. Without the end it reaches to the end of the text.
  private mutating func scanBlockComment() -> DbmlToken {
    let start = currentPosition()
    advanceOne() // consume /
    advanceOne() // consume *
    while !isAtEnd && !(currentByte == UInt8(ascii: "*") && peekNext() == UInt8(ascii: "/")) {
      if currentByte == UInt8(ascii: "\n") || currentByte == UInt8(ascii: "\r") {
        skipLineBreak()
      } else {
        advanceOne()
      }
    }
    let isClosed = !isAtEnd
    advanceOne() // consume *
    advanceOne() // consume /

    let range = SourceRange(start: start, end: currentPosition())
    if !isClosed {
      diagnostics.append(Diagnostic.error("Unterminated comment", at: range, code: DbmlDiagnosticCode.unterminatedComment.rawValue))
    }
    return DbmlToken(kind: .comment, literal: range.substring(from: source), range: range)
  }

  // MARK: - Less Than / Many-to-Many

  private mutating func scanLessThan() -> DbmlToken {
    let start = currentPosition()
    advanceOne() // consume <
    if !isAtEnd && currentByte == UInt8(ascii: ">") {
      advanceOne() // consume >
      let end = currentPosition()
      return DbmlToken(kind: .manyToMany, literal: "<>", range: SourceRange(start: start, end: end))
    }
    let end = currentPosition()
    return DbmlToken(kind: .lessThan, literal: "<", range: SourceRange(start: start, end: end))
  }

  // MARK: - Strings

  private mutating func scanSingleQuotedString() -> DbmlToken {
    let start = currentPosition()

    // Check for triple quotes '''
    if peekAt(1) == UInt8(ascii: "'") && peekAt(2) == UInt8(ascii: "'") {
      return scanMultiLineString(start: start)
    }

    advanceOne() // consume opening '
    var content = ""

    while !isAtEnd {
      let byte = currentByte
      if byte == UInt8(ascii: "'") {
        // Check for escaped single quote ''
        if peekNext() == UInt8(ascii: "'") {
          content.append("'")
          advanceOne() // first '
          advanceOne() // second '
          continue
        }
        advanceOne() // consume closing '
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let literal = range.substring(from: source)
        return DbmlToken(kind: .stringLiteral, literal: literal, range: range, stringValue: content)
      }
      if byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") {
        break // Unterminated at newline
      }
      if byte == UInt8(ascii: "\\") {
        scanEscape(into: &content)
        continue
      }
      // Regular character - handle multi-byte UTF-8
      if byte >= 0x80 {
        let scalar = decodeUTF8Scalar()
        content.append(Character(scalar))
      } else {
        content.append(Character(UnicodeScalar(byte)))
        advanceOne()
      }
    }

    // Unterminated string
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated string literal",
      at: range,
      code: DbmlDiagnosticCode.unterminatedString.rawValue
    ))
    return DbmlToken(kind: .stringLiteral, literal: literal, range: range, stringValue: content)
  }

  private mutating func scanMultiLineString(start: SourcePosition) -> DbmlToken {
    advanceOne() // consume first '
    advanceOne() // consume second '
    advanceOne() // consume third '

    var content = ""
    var foundClosing = false

    while !isAtEnd {
      let byte = currentByte
      if byte == UInt8(ascii: "'") && peekAt(1) == UInt8(ascii: "'") && peekAt(2) == UInt8(ascii: "'") {
        advanceOne() // first '
        advanceOne() // second '
        advanceOne() // third '
        foundClosing = true
        break
      }
      if byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") {
        content.append("\n")
        skipLineBreak()
      } else if byte == UInt8(ascii: "\\") {
        scanEscape(into: &content)
      } else if byte >= 0x80 {
        let scalar = decodeUTF8Scalar()
        content.append(Character(scalar))
      } else {
        content.append(Character(UnicodeScalar(byte)))
        advanceOne()
      }
    }

    content = stripIndentation(content)

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)

    if !foundClosing {
      diagnostics.append(Diagnostic.error(
        "Unterminated multi-line string",
        at: range,
        code: DbmlDiagnosticCode.unterminatedMultiLineString.rawValue
      ))
    }

    return DbmlToken(kind: .multiLineString, literal: literal, range: range, stringValue: content)
  }

  /// Takes away the lines without a text at both ends, and the indentation that all lines with a text have.
  private func stripIndentation(_ text: String) -> String {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let indentations = lines.map { line in
      line.firstIndex { $0 != " " && $0 != "\t" }.map { line.distance(from: line.startIndex, to: $0) }
    }
    guard let first = indentations.firstIndex(where: { $0 != nil }), let last = indentations.lastIndex(where: { $0 != nil }) else { return "" }
    let indentation = indentations.compactMap { $0 }.min() ?? 0
    return lines[first...last].map { $0.dropFirst(indentation) }.joined(separator: "\n")
  }

  private mutating func scanDoubleQuotedIdentifier() -> DbmlToken {
    let start = currentPosition()
    advanceOne() // consume opening "

    var content = ""

    while !isAtEnd {
      let byte = currentByte
      if byte == UInt8(ascii: "\"") {
        advanceOne() // consume closing "
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let literal = range.substring(from: source)
        return DbmlToken(kind: .quotedIdentifier, literal: literal, range: range, stringValue: content)
      }
      if byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") {
        break
      }
      if byte == UInt8(ascii: "\\") {
        scanEscape(into: &content)
        continue
      }
      if byte >= 0x80 {
        let scalar = decodeUTF8Scalar()
        content.append(Character(scalar))
      } else {
        content.append(Character(UnicodeScalar(byte)))
        advanceOne()
      }
    }

    // Unterminated
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated quoted identifier",
      at: range,
      code: DbmlDiagnosticCode.unterminatedQuotedIdentifier.rawValue
    ))
    return DbmlToken(kind: .quotedIdentifier, literal: literal, range: range, stringValue: content)
  }

  /// An expression can have several lines. Without a closing `, it ends with its line.
  private mutating func scanExpressionLiteral() -> DbmlToken {
    let start = currentPosition()
    advanceOne() // consume opening `
    let isClosed = utf8[index...].contains(UInt8(ascii: "`"))

    var content = ""

    while !isAtEnd {
      let byte = currentByte
      if byte == UInt8(ascii: "`") {
        advanceOne() // consume closing `
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let literal = range.substring(from: source)
        return DbmlToken(kind: .expressionLiteral, literal: literal, range: range, stringValue: content)
      }
      if byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") {
        guard isClosed else { break }
        content.append("\n")
        skipLineBreak()
        continue
      }
      if byte >= 0x80 {
        let scalar = decodeUTF8Scalar()
        content.append(Character(scalar))
      } else {
        content.append(Character(UnicodeScalar(byte)))
        advanceOne()
      }
    }

    // Unterminated
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated expression literal",
      at: range,
      code: DbmlDiagnosticCode.unterminatedExpression.rawValue
    ))
    return DbmlToken(kind: .expressionLiteral, literal: literal, range: range, stringValue: content)
  }

  // MARK: - Escapes

  private static let escapes: [UInt8: Unicode.Scalar] = [
    UInt8(ascii: "n"): "\n", UInt8(ascii: "t"): "\t", UInt8(ascii: "r"): "\r", UInt8(ascii: "0"): "\0",
    UInt8(ascii: "b"): "\u{8}", UInt8(ascii: "v"): "\u{B}", UInt8(ascii: "f"): "\u{C}"
  ]

  /// Adds what a backslash and the text behind it stand for: `\n`, `\u00E9`. A line break behind it is no part of the text.
  /// Any other character stands for itself.
  private mutating func scanEscape(into content: inout String) {
    advanceOne() // consume the backslash
    switch peek() {
    case UInt8(ascii: "\n"), UInt8(ascii: "\r"):
      skipLineBreak()
    case nil, UInt8(ascii: " "):
      content.append("\\")
    case UInt8(ascii: "u"):
      guard let unit = codeUnit(at: 0) else { return content.append("\\") }
      var units = [unit]
      if UTF16.isLeadSurrogate(unit), peekAt(5) == UInt8(ascii: "\\"), let next = codeUnit(at: 6), UTF16.isTrailSurrogate(next) {
        units.append(next)
      }
      for _ in 0..<(units.count * 6 - 1) { advanceOne() }
      content.append(String(decoding: units, as: UTF16.self))
    case let byte?:
      let scalar = decodeUTF8Scalar()
      content.unicodeScalars.append(DbmlLexer.escapes[byte] ?? scalar)
    }
  }

  /// The value of a `u` and four hexadecimal digits at this distance.
  private func codeUnit(at distance: Int) -> UInt16? {
    let digits = (1...4).compactMap { peekAt(distance + $0) }
    guard peekAt(distance) == UInt8(ascii: "u"), digits.count == 4, digits.allSatisfy(isHexDigit) else { return nil }
    return UInt16(String(decoding: digits, as: UTF8.self), radix: 16)
  }

  // MARK: - Hex Color

  private mutating func scanHexColor() -> DbmlToken {
    let start = currentPosition()
    advanceOne() // consume #

    var hexChars = 0
    let hexStart = index
    _ = hexStart

    while !isAtEnd && isHexDigit(currentByte) {
      advanceOne()
      hexChars += 1
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)

    if hexChars == 3 || hexChars == 6 || hexChars == 8 {
      return DbmlToken(kind: .hexColorLiteral, literal: literal, range: range, stringValue: literal)
    } else {
      diagnostics.append(Diagnostic.error(
        "Invalid hex color '\(literal)'",
        at: range,
        code: DbmlDiagnosticCode.invalidHexColor.rawValue
      ))
      return DbmlToken(kind: .unknown, literal: literal, range: range)
    }
  }

  // MARK: - Numbers

  /// Whether a number like `.5` begins here. Behind a name the dot is a separator: `users.5`.
  private var isAtFraction: Bool {
    guard let digit = peekNext(), isDigit(digit) else { return false }
    guard index > utf8.startIndex else { return true }
    let previous = utf8[utf8.index(before: index)]
    return !isIdentifierContinue(previous) && previous < 0x80 && previous != UInt8(ascii: "\"") && previous != UInt8(ascii: ")")
  }

  /// A number: `42`, `3.14`, `.5`, `5.`, `1e-3`. Or a name that begins with digits: `2fa_secret`.
  private mutating func scanNumber() -> DbmlToken {
    let start = currentPosition()
    skipDigits()
    if let byte = peek(), isIdentifierContinue(byte) || byte >= 0x80, exponentEnd == nil {
      return scanIdentifierOrKeyword(from: start)
    }
    let digitsEnd = offset

    if peek() == UInt8(ascii: ".") && !isAtSeparatorDot {
      advanceOne() // consume .
      skipDigits()
    }
    if let end = exponentEnd {
      while index < end { advanceOne() }
    }

    let range = SourceRange(start: start, end: currentPosition())
    let kind: DbmlTokenKind = offset == digitsEnd ? .integerLiteral : .decimalLiteral
    return DbmlToken(kind: kind, literal: range.substring(from: source), range: range)
  }

  private mutating func skipDigits() {
    while !isAtEnd && isDigit(currentByte) {
      advanceOne()
    }
  }

  /// Whether the dot here is in front of a name, or of columns in parentheses: `1.id`.
  private var isAtSeparatorDot: Bool {
    guard let next = peekNext() else { return false }
    return isIdentifierStart(next) || next >= 0x80 || next == UInt8(ascii: "\"") || next == UInt8(ascii: "(")
  }

  /// The end of an exponent that begins here, like `e10` or `E-3`. A name can look like one: `1e10_id`.
  private var exponentEnd: String.UTF8View.Index? {
    guard peek() == UInt8(ascii: "e") || peek() == UInt8(ascii: "E") else { return nil }
    var end = utf8.index(after: index)
    if peekNext() == UInt8(ascii: "+") || peekNext() == UInt8(ascii: "-") { end = utf8.index(after: end) }
    let digits = utf8[end...].prefix(while: isDigit)
    if let next = utf8[digits.endIndex...].first, isIdentifierContinue(next) || next >= 0x80 { return nil }
    return digits.isEmpty ? nil : digits.endIndex
  }

  // MARK: - Identifiers and Keywords

  /// - Parameter start: Where the word begins, if a part of it is read already.
  private mutating func scanIdentifierOrKeyword(from start: SourcePosition? = nil) -> DbmlToken {
    let start = start ?? currentPosition()

    while !isAtEnd {
      let byte = currentByte
      if isIdentifierContinue(byte) {
        advanceOne()
      } else if byte >= 0x80 {
        // Multi-byte UTF-8 character - part of identifier
        _ = decodeUTF8Scalar()
      } else {
        break
      }
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)

    // Check for keywords
    if literal.utf8.count <= DbmlLexer.longestKeyword, let kwKind = DbmlLexer.keywords[literal.lowercased()] {
      switch kwKind {
      case .kwTrue, .kwFalse:
        return DbmlToken(kind: .boolLiteral, literal: literal, range: range, stringValue: literal.lowercased())
      case .kwNull:
        return DbmlToken(kind: .nullLiteral, literal: literal, range: range)
      case .kwRef where literal == "ref":
        return DbmlToken(kind: .kwRefLower, literal: literal, range: range)
      case .kwNote where literal == "note":
        return DbmlToken(kind: .kwNoteLower, literal: literal, range: range)
      default:
        return DbmlToken(kind: kwKind, literal: literal, range: range)
      }
    }

    return DbmlToken(kind: .identifier, literal: literal, range: range)
  }

  // MARK: - Unknown

  private mutating func scanUnknown() -> DbmlToken {
    let start = currentPosition()
    if currentByte >= 0x80 {
      _ = decodeUTF8Scalar()
    } else {
      advanceOne()
    }
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unexpected character '\(literal)'",
      at: range,
      code: DbmlDiagnosticCode.unexpectedCharacter.rawValue
    ))
    return DbmlToken(kind: .unknown, literal: literal, range: range)
  }

  // MARK: - UTF-8 Helpers

  private mutating func decodeUTF8Scalar() -> Unicode.Scalar {
    let byte0 = currentByte
    if byte0 < 0x80 {
      advanceOne()
      return Unicode.Scalar(byte0)
    } else if byte0 < 0xC0 {
      advanceOne()
      return Unicode.Scalar(0xFFFD)!
    } else if byte0 < 0xE0 {
      let b0 = UInt32(byte0)
      advanceOne()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b1 = UInt32(currentByte)
      advanceOne()
      let value = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
      return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
    } else if byte0 < 0xF0 {
      let b0 = UInt32(byte0)
      advanceOne()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b1 = UInt32(currentByte)
      advanceOne()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b2 = UInt32(currentByte)
      advanceOne()
      let value = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
      return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
    } else {
      let b0 = UInt32(byte0)
      advanceOne()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b1 = UInt32(currentByte)
      advanceOne()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b2 = UInt32(currentByte)
      advanceOne()
      guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
      let b3 = UInt32(currentByte)
      advanceOne()
      let value = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F)
      return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
    }
  }

  // MARK: - Character Classification

  private func isDigit(_ byte: UInt8) -> Bool {
    byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
  }

  private func isHexDigit(_ byte: UInt8) -> Bool {
    (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")) ||
    (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f")) ||
    (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "F"))
  }

  private func isIdentifierStart(_ byte: UInt8) -> Bool {
    (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z")) ||
    (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z")) ||
    byte == UInt8(ascii: "_")
  }

  private func isIdentifierContinue(_ byte: UInt8) -> Bool {
    isIdentifierStart(byte) || isDigit(byte)
  }

  private func peekAt(_ offset: Int) -> UInt8? {
    var idx = index
    for _ in 0..<offset {
      guard idx < utf8.endIndex else { return nil }
      idx = utf8.index(after: idx)
    }
    guard idx < utf8.endIndex else { return nil }
    return utf8[idx]
  }
}
