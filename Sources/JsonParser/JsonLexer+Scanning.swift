import Foundation
import ParserCore

// MARK: - String, Number, Keyword, and Literal Scanning

extension JsonLexer {

  // MARK: - Strings

  mutating func scanString() -> JsonToken {
    let start = currentPosition()
    advanceSimple() // the opening quote
    var text = ""
    while !isAtEnd, currentByte != UInt8(ascii: "\"") {
      if currentByte == UInt8(ascii: "\\") {
        scanEscape(into: &text)
      } else if currentByte < 0x20 {
        let (character, name, range) = scanCharacter()
        report("Control character \(name) must be escaped in strings", .unescapedControlCharacter, at: range)
        text += character
      } else {
        let first = index
        while !isAtEnd, currentByte >= 0x20, currentByte != UInt8(ascii: "\""), currentByte != UInt8(ascii: "\\") { advanceSimple() }
        text += source[first..<index]
      }
    }
    let isClosed = !isAtEnd
    advanceSimple() // the closing quote
    let range = SourceRange(start: start, end: currentPosition())
    if !isClosed { report("Unterminated string literal", .unterminatedString, at: range) }
    return JsonToken(kind: .string, literal: range.substring(from: source), range: range, stringValue: text)
  }

  /// Reads one character, or a line break of two. If nothing can be seen of it, such as of a blank, its name is its number.
  private mutating func scanCharacter() -> (text: Substring, name: String, range: SourceRange) {
    let first = index, start = currentPosition(), byte = currentByte
    if byte < 0x20 {
      advance()
    } else {
      for _ in 0..<(byte < 0x80 ? 1 : byte < 0xE0 ? 2 : byte < 0xF0 ? 3 : 4) { advanceSimple() }
    }
    let text = source[first..<index], scalar = source.unicodeScalars[first], kind = scalar.properties.generalCategory
    let isVisible = !scalar.properties.isWhitespace && kind != .control && kind != .format
    return (text, isVisible ? String(text) : String(format: "U+%04X", scalar.value), SourceRange(start: start, end: currentPosition()))
  }

  private mutating func report(_ message: String, _ code: JsonDiagnosticCode, at range: SourceRange) {
    diagnostics.append(.error(message, at: range, code: code.rawValue))
  }

  // MARK: - Escapes

  private mutating func scanEscape(into text: inout String) {
    let start = currentPosition()
    advanceSimple() // the backslash
    guard !isAtEnd else { return }
    if currentByte == UInt8(ascii: "u") {
      advanceSimple()
      scanUnicodeEscape(into: &text, from: start)
    } else if let replacement = simpleEscapeReplacement(currentByte) {
      advanceSimple()
      text.append(replacement)
    } else {
      let (character, name, range) = scanCharacter()
      report("Invalid escape sequence '\\\(name)'", .invalidEscapeSequence, at: SourceRange(start: start, end: range.end))
      text += character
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

  /// Reads the digits behind `\u`. A character above U+FFFF has two such escapes, one for each half.
  private mutating func scanUnicodeEscape(into text: inout String, from start: SourcePosition) {
    let digits = parseHexDigits(4), end = currentPosition()
    guard var code = digits else {
      return report("Invalid Unicode escape sequence", .invalidEscapeSequence, at: SourceRange(start: start, end: end))
    }
    if (0xD800...0xDBFF).contains(code), let low = scanLowSurrogate() { code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00) }
    if let scalar = Unicode.Scalar(code) {
      text.unicodeScalars.append(scalar)
    } else {
      report("Lone surrogate U+\(String(format: "%04X", code)) in string", .loneSurrogate, at: SourceRange(start: start, end: end))
      text += "\u{FFFD}"
    }
  }

  /// Reads the second half of a character. Anything else is left for later.
  private mutating func scanLowSurrogate() -> UInt32? {
    guard peek() == UInt8(ascii: "\\"), peekNext() == UInt8(ascii: "u") else { return nil }
    var ahead = self
    ahead.advanceSimple()
    ahead.advanceSimple()
    guard let code = ahead.parseHexDigits(4), (0xDC00...0xDFFF).contains(code) else { return nil }
    self = ahead
    return code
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

  /// Reads a number. With a mistake it is still a number, but if letters or points go on behind it, it is a word.
  mutating func scanNumber() -> JsonToken {
    let start = currentPosition()
    var mistake: (message: String, code: JsonDiagnosticCode, start: SourcePosition)?
    if currentByte == UInt8(ascii: "-") { advanceSimple() }
    let startsWithZero = peek() == UInt8(ascii: "0"), digits = skipDigits()
    if digits == 0 { mistake = ("Expected digit after minus sign", .loneMinus, start) }
    if startsWithZero && digits > 1 { mistake = ("Leading zeros are not permitted in JSON numbers", .leadingZeros, start) }
    if digits > 0, peek() == UInt8(ascii: ".") {
      let point = currentPosition()
      advanceSimple()
      if skipDigits() == 0 { mistake = ("Expected digit after decimal point", .trailingDot, point) }
    }
    if digits > 0, peek() == UInt8(ascii: "e") || peek() == UInt8(ascii: "E") {
      let exponent = currentPosition()
      advanceSimple()
      if peek() == UInt8(ascii: "+") || peek() == UInt8(ascii: "-") { advanceSimple() }
      if skipDigits() == 0 { mistake = ("Expected digit in exponent", .emptyExponent, exponent) }
    }
    if isWordByte(peek()) { return scanWord(from: start) }
    let end = currentPosition(), range = SourceRange(start: start, end: end)
    if let mistake { report(mistake.message, mistake.code, at: SourceRange(start: mistake.start, end: end)) }
    return JsonToken(kind: .number, literal: range.substring(from: source), range: range)
  }

  /// Goes on behind the digits, and returns how many there are.
  private mutating func skipDigits() -> Int {
    var count = 0 // the difference of two offsets is wrong in a release build of Swift 6.4.2
    while let byte = peek(), (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
      advanceSimple()
      count += 1
    }
    return count
  }

  mutating func scanLeadingPlus() -> JsonToken {
    let start = currentPosition()
    advanceSimple()
    while isWordByte(peek()) { advanceSimple() }
    let range = SourceRange(start: start, end: currentPosition())
    report("Leading plus sign not permitted in JSON numbers", .leadingPlusSign, at: range)
    return JsonToken(kind: .unknown, literal: range.substring(from: source), range: range)
  }

  // MARK: - Words and Unknown Signs

  /// Reads the rest of a word that begins at `start`. JSON has only three words.
  mutating func scanWord(from start: SourcePosition) -> JsonToken {
    while isWordByte(peek()) { advanceSimple() }
    let range = SourceRange(start: start, end: currentPosition()), word = range.substring(from: source)
    let kind: JsonTokenKind = switch word {
    case "true": .boolTrue
    case "false": .boolFalse
    case "null": .null
    default: .unknown
    }
    if kind == .unknown { report("Invalid literal '\(word)'", .invalidLiteral, at: range) }
    return JsonToken(kind: kind, literal: word, range: range)
  }

  /// Letters, digits, `_`, and the point as in `.5` and `1.2.3`
  func isWordByte(_ byte: UInt8?) -> Bool {
    guard let byte else { return false }
    return switch byte {
    case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): true
    default: byte == UInt8(ascii: "_") || byte == UInt8(ascii: ".")
    }
  }

  mutating func scanUnknown() -> JsonToken {
    let (text, name, range) = scanCharacter()
    report("Unexpected character '\(name)'", .unexpectedCharacter, at: range)
    return JsonToken(kind: .unknown, literal: String(text), range: range)
  }
}
