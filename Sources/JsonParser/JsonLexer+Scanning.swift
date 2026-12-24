import ParserCore

// MARK: - String, Number, Keyword, and Literal Scanning

extension JsonLexer {

  // MARK: - Strings

  mutating func scanString() -> JsonToken {
    let start = currentPosition()
    advanceSimple() // consume opening "

    var decoded = ""

    while !isAtEnd {
      let byte = currentByte

      if byte == UInt8(ascii: "\"") {
        advanceSimple() // consume closing "
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let literal = range.substring(from: source)
        return JsonToken(
          kind: .string, literal: literal,
          range: range, stringValue: decoded
        )
      }

      if byte == UInt8(ascii: "\\") {
        scanEscapeSequence(into: &decoded, tokenStart: start)
        continue
      }

      // Check for control character (< U+0020)
      if byte < 0x20 {
        appendControlCharDiagnostic(byte: byte, decoded: &decoded)
        continue
      }

      // Regular character - may be multi-byte UTF-8
      let scalar = decodeUTF8Scalar()
      decoded.append(Character(scalar))
    }

    // Unterminated string
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated string literal",
      at: range,
      code: JsonDiagnosticCode.unterminatedString.rawValue
    ))
    return JsonToken(
      kind: .string, literal: literal,
      range: range, stringValue: decoded
    )
  }

  private mutating func appendControlCharDiagnostic(
    byte: UInt8, decoded: inout String
  ) {
    let charStart = currentPosition()
    advance() // use advance() to handle newline tracking
    let charEnd = currentPosition()
    let charRange = SourceRange(start: charStart, end: charEnd)
    diagnostics.append(Diagnostic.error(
      "Control character U+\(String(format: "%04X", byte)) must be escaped in strings",
      at: charRange,
      code: JsonDiagnosticCode.unescapedControlCharacter.rawValue
    ))
    decoded.append(Character(UnicodeScalar(byte)))
  }

  mutating func decodeUTF8Scalar() -> Unicode.Scalar {
    let byte0 = currentByte
    if byte0 < 0x80 {
      // ASCII
      advanceSimple()
      return Unicode.Scalar(byte0)
    } else if byte0 < 0xC0 {
      // Continuation byte (invalid start) - consume as replacement
      advanceSimple()
      return Unicode.Scalar(0xFFFD)!
    } else if byte0 < 0xE0 {
      return decodeTwoByteSequence(byte0)
    } else if byte0 < 0xF0 {
      return decodeThreeByteSequence(byte0)
    } else {
      return decodeFourByteSequence(byte0)
    }
  }

  private mutating func decodeTwoByteSequence(
    _ byte0: UInt8
  ) -> Unicode.Scalar {
    let byte0Bits = UInt32(byte0)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let byte1Bits = UInt32(currentByte)
    advanceSimple()
    let value = ((byte0Bits & 0x1F) << 6) | (byte1Bits & 0x3F)
    return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
  }

  private mutating func decodeThreeByteSequence(
    _ byte0: UInt8
  ) -> Unicode.Scalar {
    let byte0Bits = UInt32(byte0)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let byte1Bits = UInt32(currentByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let byte2Bits = UInt32(currentByte)
    advanceSimple()
    let value = ((byte0Bits & 0x0F) << 12)
      | ((byte1Bits & 0x3F) << 6)
      | (byte2Bits & 0x3F)
    return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
  }

  private mutating func decodeFourByteSequence(
    _ byte0: UInt8
  ) -> Unicode.Scalar {
    let byte0Bits = UInt32(byte0)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let byte1Bits = UInt32(currentByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let byte2Bits = UInt32(currentByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let byte3Bits = UInt32(currentByte)
    advanceSimple()
    let value = ((byte0Bits & 0x07) << 18)
      | ((byte1Bits & 0x3F) << 12)
      | ((byte2Bits & 0x3F) << 6)
      | (byte3Bits & 0x3F)
    return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
  }

  mutating func scanEscapeSequence(
    into decoded: inout String,
    tokenStart: SourcePosition
  ) {
    let escStart = currentPosition()
    advanceSimple() // consume backslash

    guard !isAtEnd else { return }

    let escaped = currentByte
    if let replacement = simpleEscapeReplacement(escaped) {
      decoded.append(replacement)
      advanceSimple()
    } else if escaped == UInt8(ascii: "u") {
      advanceSimple() // consume 'u'
      scanUnicodeEscape(into: &decoded, escapeStart: escStart)
    } else {
      reportInvalidEscape(escaped, escStart: escStart, decoded: &decoded)
    }
  }

  private func simpleEscapeReplacement(_ byte: UInt8) -> Character? {
    switch byte {
    case UInt8(ascii: "\""): return "\""
    case UInt8(ascii: "\\"): return "\\"
    case UInt8(ascii: "/"): return "/"
    case UInt8(ascii: "b"): return "\u{08}"
    case UInt8(ascii: "f"): return "\u{0C}"
    case UInt8(ascii: "n"): return "\n"
    case UInt8(ascii: "r"): return "\r"
    case UInt8(ascii: "t"): return "\t"
    default: return nil
    }
  }

  private mutating func reportInvalidEscape(
    _ escaped: UInt8,
    escStart: SourcePosition,
    decoded: inout String
  ) {
    let escEnd = SourcePosition(
      offset: offset + 1, line: line, column: column + 1
    )
    let escRange = SourceRange(start: escStart, end: escEnd)
    diagnostics.append(Diagnostic.error(
      "Invalid escape sequence '\\\\(Character(UnicodeScalar(escaped)))'",
      at: escRange,
      code: JsonDiagnosticCode.invalidEscapeSequence.rawValue
    ))
    decoded.append(Character(UnicodeScalar(escaped)))
    advanceSimple()
  }

  // MARK: - Unicode Escapes

  mutating func scanUnicodeEscape(
    into decoded: inout String,
    escapeStart: SourcePosition
  ) {
    guard let codePoint = parseHexDigits(4) else {
      let escEnd = currentPosition()
      let escRange = SourceRange(start: escapeStart, end: escEnd)
      diagnostics.append(Diagnostic.error(
        "Invalid Unicode escape sequence",
        at: escRange,
        code: JsonDiagnosticCode.invalidEscapeSequence.rawValue
      ))
      return
    }

    // Check for surrogate pair
    if codePoint >= 0xD800 && codePoint <= 0xDBFF {
      handleHighSurrogate(
        codePoint, escapeStart: escapeStart, decoded: &decoded
      )
      return
    }

    if codePoint >= 0xDC00 && codePoint <= 0xDFFF {
      reportLoneSurrogate(
        codePoint, escapeStart: escapeStart, decoded: &decoded
      )
      return
    }

    // Regular code point (including U+0000)
    if let scalar = Unicode.Scalar(codePoint) {
      decoded.append(Character(scalar))
    }
  }

  private mutating func handleHighSurrogate(
    _ codePoint: UInt32,
    escapeStart: SourcePosition,
    decoded: inout String
  ) {
    // High surrogate - look for low surrogate
    if !isAtEnd && currentByte == UInt8(ascii: "\\") {
      let nextIdx = utf8.index(after: index)
      if nextIdx < utf8.endIndex
        && utf8[nextIdx] == UInt8(ascii: "u") {
        advanceSimple() // consume backslash
        advanceSimple() // consume 'u'
        if let lowSurrogate = parseHexDigits(4) {
          if lowSurrogate >= 0xDC00 && lowSurrogate <= 0xDFFF {
            let combined = 0x10000
              + ((codePoint - 0xD800) << 10)
              + (lowSurrogate - 0xDC00)
            if let scalar = Unicode.Scalar(combined) {
              decoded.append(Character(scalar))
              return
            }
          }
          // Low part is not a valid low surrogate
          reportLoneSurrogate(
            codePoint, escapeStart: escapeStart, decoded: &decoded
          )
          if let scalar = Unicode.Scalar(lowSurrogate) {
            decoded.append(Character(scalar))
          }
          return
        } else {
          // Invalid hex digits for low surrogate
          reportLoneSurrogate(
            codePoint, escapeStart: escapeStart, decoded: &decoded
          )
          return
        }
      }
    }
    // No following \u - lone high surrogate
    reportLoneSurrogate(
      codePoint, escapeStart: escapeStart, decoded: &decoded
    )
  }

  private mutating func reportLoneSurrogate(
    _ codePoint: UInt32,
    escapeStart: SourcePosition,
    decoded: inout String
  ) {
    let escEnd = currentPosition()
    let escRange = SourceRange(start: escapeStart, end: escEnd)
    diagnostics.append(Diagnostic.error(
      "Lone surrogate U+\(String(format: "%04X", codePoint)) in string",
      at: escRange,
      code: JsonDiagnosticCode.loneSurrogate.rawValue
    ))
    decoded.append("\u{FFFD}")
  }

  mutating func parseHexDigits(_ count: Int) -> UInt32? {
    var value: UInt32 = 0
    for _ in 0..<count {
      guard !isAtEnd else { return nil }
      let byte = currentByte
      guard let hexVal = hexValue(of: byte) else { return nil }
      value = value * 16 + hexVal
      advanceSimple()
    }
    return value
  }

  func hexValue(of byte: UInt8) -> UInt32? {
    switch byte {
    case UInt8(ascii: "0")...UInt8(ascii: "9"):
      return UInt32(byte - UInt8(ascii: "0"))
    case UInt8(ascii: "a")...UInt8(ascii: "f"):
      return UInt32(byte - UInt8(ascii: "a") + 10)
    case UInt8(ascii: "A")...UInt8(ascii: "F"):
      return UInt32(byte - UInt8(ascii: "A") + 10)
    default:
      return nil
    }
  }

  // MARK: - Numbers

  mutating func scanNumber() -> JsonToken {
    let start = currentPosition()

    // Handle leading minus
    if !isAtEnd && currentByte == UInt8(ascii: "-") {
      advanceSimple()

      // Check for lone minus
      if isAtEnd || !isDigit(currentByte) {
        if !isAtEnd && currentByte == UInt8(ascii: "I") {
          return scanNegativeInfinity(start: start)
        }
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        let literal = range.substring(from: source)
        diagnostics.append(Diagnostic.error(
          "Expected digit after minus sign",
          at: range,
          code: JsonDiagnosticCode.loneMinus.rawValue
        ))
        return JsonToken(
          kind: .number, literal: literal, range: range
        )
      }
    }

    // Integer part
    if !isAtEnd && currentByte == UInt8(ascii: "0") {
      advanceSimple()
      if !isAtEnd && isDigit(currentByte) {
        return scanLeadingZeroNumber(start: start)
      }
    } else {
      while !isAtEnd && isDigit(currentByte) {
        advanceSimple()
      }
    }

    // Fractional and exponent parts
    scanOptionalFraction()
    scanOptionalExponent()

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    return JsonToken(
      kind: .number, literal: literal, range: range
    )
  }

  private mutating func scanLeadingZeroNumber(
    start: SourcePosition
  ) -> JsonToken {
    // Leading zeros - consume the rest of the digits and report
    while !isAtEnd && isDigit(currentByte) {
      advanceSimple()
    }
    scanOptionalFraction()
    scanOptionalExponent()
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Leading zeros are not permitted in JSON numbers",
      at: range,
      code: JsonDiagnosticCode.leadingZeros.rawValue
    ))
    return JsonToken(
      kind: .number, literal: literal, range: range
    )
  }

  mutating func scanOptionalFraction() {
    guard !isAtEnd && currentByte == UInt8(ascii: ".") else {
      return
    }
    let dotStart = currentPosition()
    advanceSimple() // consume dot

    if isAtEnd || !isDigit(currentByte) {
      let dotEnd = currentPosition()
      let dotRange = SourceRange(start: dotStart, end: dotEnd)
      diagnostics.append(Diagnostic.error(
        "Expected digit after decimal point",
        at: dotRange,
        code: JsonDiagnosticCode.trailingDot.rawValue
      ))
      return
    }

    while !isAtEnd && isDigit(currentByte) {
      advanceSimple()
    }
  }

  mutating func scanOptionalExponent() {
    guard !isAtEnd && (currentByte == UInt8(ascii: "e")
      || currentByte == UInt8(ascii: "E")) else { return }
    let expStart = currentPosition()
    advanceSimple() // consume e/E

    // Optional sign
    if !isAtEnd && (currentByte == UInt8(ascii: "+")
      || currentByte == UInt8(ascii: "-")) {
      advanceSimple()
    }

    if isAtEnd || !isDigit(currentByte) {
      let expEnd = currentPosition()
      let expRange = SourceRange(start: expStart, end: expEnd)
      diagnostics.append(Diagnostic.error(
        "Expected digit in exponent",
        at: expRange,
        code: JsonDiagnosticCode.emptyExponent.rawValue
      ))
      return
    }

    while !isAtEnd && isDigit(currentByte) {
      advanceSimple()
    }
  }

  func isDigit(_ byte: UInt8) -> Bool {
    byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
  }

  // MARK: - Leading Plus

  mutating func scanLeadingPlus() -> JsonToken {
    let start = currentPosition()
    advanceSimple() // consume +

    // Consume digits if any to form the literal
    while !isAtEnd && (isDigit(currentByte)
      || currentByte == UInt8(ascii: ".")
      || currentByte == UInt8(ascii: "e")
      || currentByte == UInt8(ascii: "E")) {
      advanceSimple()
    }

    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Leading plus sign not permitted in JSON numbers",
      at: range,
      code: JsonDiagnosticCode.leadingPlusSign.rawValue
    ))
    return JsonToken(
      kind: .unknown, literal: literal, range: range
    )
  }

  // MARK: - Keywords

  mutating func scanKeyword() -> JsonToken {
    let start = currentPosition()

    let keywords: [(String, JsonTokenKind)] = [
      ("true", .boolTrue),
      ("false", .boolFalse),
      ("null", .null)
    ]

    for (keyword, kind) in keywords where matchesKeyword(keyword) {
      for _ in keyword.utf8 {
        advanceSimple()
      }
      let end = currentPosition()
      let range = SourceRange(start: start, end: end)
      return JsonToken(
        kind: kind, literal: keyword, range: range
      )
    }

    // No keyword matched
    return scanInvalidLiteralFromCurrent(start: start)
  }

  func matchesKeyword(_ keyword: String) -> Bool {
    var idx = index
    for byte in keyword.utf8 {
      guard idx < utf8.endIndex && utf8[idx] == byte else {
        return false
      }
      idx = utf8.index(after: idx)
    }
    if idx < utf8.endIndex {
      let next = utf8[idx]
      if isAlphaNumeric(next) {
        return false
      }
    }
    return true
  }

  mutating func scanInvalidLiteral() -> JsonToken {
    let start = currentPosition()
    return scanInvalidLiteralFromCurrent(start: start)
  }

  mutating func scanInvalidLiteralFromCurrent(
    start: SourcePosition
  ) -> JsonToken {
    while !isAtEnd && isAlphaNumeric(currentByte) {
      advanceSimple()
    }
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Invalid literal '\(literal)'",
      at: range,
      code: JsonDiagnosticCode.invalidLiteral.rawValue
    ))
    return JsonToken(
      kind: .unknown, literal: literal, range: range
    )
  }

  mutating func scanNegativeInfinity(
    start: SourcePosition
  ) -> JsonToken {
    while !isAtEnd && isAlphaNumeric(currentByte) {
      advanceSimple()
    }
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Invalid literal '\(literal)'",
      at: range,
      code: JsonDiagnosticCode.invalidLiteral.rawValue
    ))
    return JsonToken(
      kind: .unknown, literal: literal, range: range
    )
  }

  func isAlphaNumeric(_ byte: UInt8) -> Bool {
    (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
      || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
      || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
      || byte == UInt8(ascii: "_")
  }

  // MARK: - Unknown Characters

  mutating func scanUnknown() -> JsonToken {
    let start = currentPosition()
    _ = decodeUTF8Scalar()
    let end = currentPosition()
    let range = SourceRange(start: start, end: end)
    let literal = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unexpected character '\(literal)'",
      at: range,
      code: JsonDiagnosticCode.unexpectedCharacter.rawValue
    ))
    return JsonToken(
      kind: .unknown, literal: literal, range: range
    )
  }
}
