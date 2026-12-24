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

  private static let keywords: [String: DbmlTokenKind] = [
    "Project": .kwProject,
    "Table": .kwTable,
    "Enum": .kwEnum,
    "Ref": .kwRef,
    "TableGroup": .kwTableGroup,
    "TablePartial": .kwTablePartial,
    "Note": .kwNote,
    "indexes": .kwIndexes,
    "checks": .kwChecks,
    "Records": .kwRecords,
    "as": .kwAs,
    "null": .kwNull,
    "not": .kwNot,
    "unique": .kwUnique,
    "pk": .kwPk,
    "primary": .kwPrimary,
    "key": .kwKey,
    "increment": .kwIncrement,
    "default": .kwDefault,
    "ref": .kwRefLower,
    "note": .kwNoteLower,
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
        tokens.append(makeSingleToken(.dot, literal: "."))
      case UInt8(ascii: ";"):
        tokens.append(makeSingleToken(.semicolon, literal: ";"))
      case UInt8(ascii: "~"):
        tokens.append(makeSingleToken(.tilde, literal: "~"))

        // Relationship operators
      case UInt8(ascii: "<"):
        tokens.append(scanLessThan())
      case UInt8(ascii: ">"):
        tokens.append(makeSingleToken(.greaterThan, literal: ">"))
      case UInt8(ascii: "-"):
        tokens.append(makeSingleToken(.dash, literal: "-"))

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
      if byte == UInt8(ascii: "\n") {
        content.append("\n")
        index = utf8.index(after: index)
        offset += 1
        line += 1
        column = 0
      } else if byte == UInt8(ascii: "\r") {
        index = utf8.index(after: index)
        offset += 1
        if !isAtEnd && utf8[index] == UInt8(ascii: "\n") {
          index = utf8.index(after: index)
          offset += 1
        }
        content.append("\n")
        line += 1
        column = 0
      } else if byte >= 0x80 {
        let scalar = decodeUTF8Scalar()
        content.append(Character(scalar))
      } else {
        content.append(Character(UnicodeScalar(byte)))
        advanceOne()
      }
    }

    // Strip common leading indentation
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

  private func stripIndentation(_ text: String) -> String {
    // Remove leading/trailing newlines
    var trimmed = text
    while trimmed.hasPrefix("\n") { trimmed = String(trimmed.dropFirst()) }
    while trimmed.hasSuffix("\n") { trimmed = String(trimmed.dropLast()) }

    let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
    let nonEmptyLines = lines.filter { !$0.allSatisfy { $0 == " " || $0 == "\t" } && !$0.isEmpty }

    guard !nonEmptyLines.isEmpty else { return trimmed }

    let minIndent = nonEmptyLines.map { line -> Int in
      var count = 0
      for ch in line {
        if ch == " " || ch == "\t" { count += 1 } else { break }
      }
      return count
    }.min() ?? 0

    if minIndent == 0 { return trimmed }

    let stripped = lines.map { line -> String in
      if line.count >= minIndent {
        return String(line.dropFirst(minIndent))
      }
      return line
    }
    return stripped.joined(separator: "\n")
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

  private mutating func scanExpressionLiteral() -> DbmlToken {
    let start = currentPosition()
    advanceOne() // consume opening `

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
        break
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

  private mutating func scanNumber() -> DbmlToken {
    let start = currentPosition()
    var isDecimal = false

    while !isAtEnd && isDigit(currentByte) {
      advanceOne()
    }

    // Check for decimal point
    if !isAtEnd && currentByte == UInt8(ascii: ".") {
      // Make sure it's followed by a digit (not just a dot for qualified names)
      if let next = peekNext(), isDigit(next) {
        isDecimal = true
        advanceOne() // consume .
        while !isAtEnd && isDigit(currentByte) {
          advanceOne()
        }
      }
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    let kind: DbmlTokenKind = isDecimal ? .decimalLiteral : .integerLiteral
    return DbmlToken(kind: kind, literal: literal, range: range)
  }

  // MARK: - Identifiers and Keywords

  private mutating func scanIdentifierOrKeyword() -> DbmlToken {
    let start = currentPosition()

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
    if let kwKind = DbmlLexer.keywords[literal] {
      // Handle bool literals
      if kwKind == .kwTrue || kwKind == .kwFalse {
        return DbmlToken(kind: .boolLiteral, literal: literal, range: range, stringValue: literal)
      }
      // Handle null literal
      if kwKind == .kwNull {
        return DbmlToken(kind: .nullLiteral, literal: literal, range: range)
      }
      return DbmlToken(kind: kwKind, literal: literal, range: range)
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
