import Foundation
import ParserCore

/// A reference in a quoted value that the lexer leaves standing, because it does not know what the DTD declares.
struct XmlEntityReference: Sendable {
  let name: String
  let range: SourceRange
  /// Where `&name;` starts in the decoded value, in UTF-8 bytes.
  let valueOffset: Int
}

struct XmlLexer: Sendable {
  let source: String
  private(set) var diagnostics: DiagnosticCollection
  /// In source order.
  private(set) var unresolvedReferences: [XmlEntityReference] = []

  private var utf8: String.UTF8View
  private var index: String.UTF8View.Index
  private var offset: Int
  private var line: Int
  private var column: Int

  /// Whether we're currently inside a tag (between < and >).
  private var inTag: Bool = false

  /// The sign in front of the `>` that can close this tag, `/` or `?`. Nil in a tag without attributes: an end tag or a DOCTYPE.
  private var closingSign: UInt8?

  /// The offset behind the `=` of an attribute, until something else than whitespace comes.
  private var valueOffset: Int?

  /// Whether we're inside a DTD internal subset (between [ and ]).
  private var inDTDSubset: Bool = false

  /// Whether we're inside a DTD declaration (between <!ELEMENT/etc and >).
  private var inDTDDeclaration: Bool = false

  /// Whether we just scanned a DOCTYPE open token (for [ detection).
  private var afterDoctypeOpen: Bool = false

  init(_ source: String) {
    var source = source
    source.makeContiguousUTF8() // `NSString` can give UTF-16, and there the way to a byte is long
    self.source = source
    self.diagnostics = DiagnosticCollection()
    self.utf8 = source.utf8
    self.index = source.utf8.startIndex
    self.offset = 0
    self.line = 0
    self.column = 0
  }

  // MARK: - Public

  mutating func tokenize() -> [XmlToken] {
    skipBOM()

    var tokens: [XmlToken] = []

    while !isAtEnd {
      if inDTDDeclaration {
        let token = scanDTDDeclarationContent()
        tokens.append(token)
      } else if inDTDSubset {
        let token = scanDTDSubset()
        tokens.append(token)
      } else if inTag {
        let token = scanInsideTag()
        tokens.append(token)
      } else {
        let token = scanOutsideTag()
        tokens.append(token)
      }
    }

    // Check for unterminated tag at EOF
    if inTag {
      let eofPos = currentPosition()
      let eofRange = SourceRange(start: eofPos, end: eofPos)
      diagnostics.append(Diagnostic.error(
        "Unexpected end of input in tag",
        at: eofRange,
        code: XmlDiagnosticCode.unterminatedOpenTag.rawValue
      ))
    }

    let eofPos = currentPosition()
    let eofRange = SourceRange(start: eofPos, end: eofPos)
    tokens.append(XmlToken(kind: .eof, literal: "", range: eofRange))

    return tokens
  }

  // MARK: - BOM

  private mutating func skipBOM() {
    // UTF-8 BOM: EF BB BF  (U+FEFF)
    guard !isAtEnd else { return }
    let startIdx = index
    guard utf8[startIdx] == 0xEF else { return }
    let idx1 = utf8.index(after: startIdx)
    guard idx1 < utf8.endIndex, utf8[idx1] == 0xBB else { return }
    let idx2 = utf8.index(after: idx1)
    guard idx2 < utf8.endIndex, utf8[idx2] == 0xBF else { return }
    // Skip 3 bytes
    index = utf8.index(after: idx2)
    offset += 3
    // Don't change line/column — BOM is invisible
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

  private mutating func advance() {
    guard !isAtEnd else { return }
    let byte = utf8[index]
    index = utf8.index(after: index)
    offset += 1
    if byte == 0x0A { // LF
      line += 1
      column = 0
    } else if byte == 0x0D { // CR
      if !isAtEnd && utf8[index] == 0x0A { // CRLF
        index = utf8.index(after: index)
        offset += 1
      }
      line += 1
      column = 0
    } else {
      column += 1
    }
  }

  private mutating func advanceSimple() {
    guard !isAtEnd else { return }
    index = utf8.index(after: index)
    offset += 1
    column += 1
  }

  private func peek() -> UInt8? {
    guard !isAtEnd else { return nil }
    return utf8[index]
  }

  private func peekAt(_ distance: Int) -> UInt8? {
    var idx = index
    for _ in 0..<distance {
      guard idx < utf8.endIndex else { return nil }
      idx = utf8.index(after: idx)
    }
    guard idx < utf8.endIndex else { return nil }
    return utf8[idx]
  }

  private func matchesAhead(_ bytes: [UInt8]) -> Bool {
    var idx = index
    for byte in bytes {
      guard idx < utf8.endIndex, utf8[idx] == byte else { return false }
      idx = utf8.index(after: idx)
    }
    return true
  }

  // Advance N bytes (all ASCII, no newlines expected)
  private mutating func advanceBy(_ count: Int) {
    for _ in 0..<count {
      advanceSimple()
    }
  }

  private func makeRange(start: SourcePosition, end: SourcePosition) -> SourceRange {
    SourceRange(start: start, end: end)
  }

  private func literal(from start: SourcePosition) -> String {
    let range = SourceRange(start: start, end: currentPosition())
    return range.substring(from: source)
  }
}

// MARK: - Scanning

extension XmlLexer {
  // MARK: - Outside Tag Scanning

  private mutating func scanOutsideTag() -> XmlToken {
    let byte = currentByte

    if byte == UInt8(ascii: "<") {
      return scanMarkupStart()
    }

    if byte == UInt8(ascii: "&") {
      return scanReference()
    }

    // Text content
    return scanText()
  }

  // MARK: - Markup Start

  private mutating func scanMarkupStart() -> XmlToken {
    let start = currentPosition()
    let next = peekAt(1)

    if next == UInt8(ascii: "!") {
      return scanExclamationMarkup(start: start)
    }

    if next == UInt8(ascii: "?") {
      return scanPIOrXmlDecl(start: start)
    }

    if next == UInt8(ascii: "/") {
      advanceSimple() // <
      advanceSimple() // /
      let range = makeRange(start: start, end: currentPosition())
      let lit = range.substring(from: source)
      inTag = true
      closingSign = nil
      return XmlToken(kind: .leftAngleBracketSlash, literal: lit, range: range)
    }

    if let nextByte = next, isNameStartByte(nextByte) {
      advanceSimple() // <
      let range = makeRange(start: start, end: currentPosition())
      inTag = true
      closingSign = UInt8(ascii: "/")
      return XmlToken(kind: .leftAngleBracket, literal: "<", range: range)
    }

    return scanUnescapedLessThan(start: start, next: next)
  }

  private mutating func scanExclamationMarkup(start: SourcePosition) -> XmlToken {
    let third = peekAt(2)
    if third == UInt8(ascii: "-"), peekAt(3) == UInt8(ascii: "-") {
      return scanComment(start: start)
    }
    if third == UInt8(ascii: "[") {
      if matchesAhead([UInt8(ascii: "<"), UInt8(ascii: "!"), UInt8(ascii: "["),
                       UInt8(ascii: "C"), UInt8(ascii: "D"), UInt8(ascii: "A"),
                       UInt8(ascii: "T"), UInt8(ascii: "A"), UInt8(ascii: "[")]) {
        return scanCDATA(start: start)
      }
    }
    if third == UInt8(ascii: "D") {
      if matchesAhead([UInt8(ascii: "<"), UInt8(ascii: "!"), UInt8(ascii: "D"),
                       UInt8(ascii: "O"), UInt8(ascii: "C"), UInt8(ascii: "T"),
                       UInt8(ascii: "Y"), UInt8(ascii: "P"), UInt8(ascii: "E")]) {
        return scanDoctypeOpen(start: start)
      }
    }
    advanceSimple() // <
    advanceSimple() // !
    while !isAtEnd && currentByte != UInt8(ascii: ">") {
      advance()
    }
    if !isAtEnd {
      advanceSimple() // >
    }
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Invalid markup",
      at: range,
      code: XmlDiagnosticCode.invalidMarkup.rawValue
    ))
    return XmlToken(kind: .unknown, literal: lit, range: range)
  }

  private mutating func scanUnescapedLessThan(start: SourcePosition, next: UInt8?) -> XmlToken {
    if let nextByte = next, isWhitespaceByte(nextByte)
      || (!isNameStartByte(nextByte) && nextByte != UInt8(ascii: "/")
        && nextByte != UInt8(ascii: "!") && nextByte != UInt8(ascii: "?")) {
      advanceSimple() // <
      // Check if the next character is a name char but not a name-start char
      // (e.g. digit, period, hyphen) — this is an invalid element name start
      if isNameByte(nextByte) && !isNameStartByte(nextByte) {
        let range = makeRange(start: start, end: currentPosition())
        diagnostics.append(Diagnostic.error(
          "Invalid name start character after '<'",
          at: range,
          code: XmlDiagnosticCode.invalidName.rawValue
        ))
        return XmlToken(kind: .text, literal: "<", range: range, stringValue: "<")
      }
      let range = makeRange(start: start, end: currentPosition())
      diagnostics.append(Diagnostic.error(
        "Unescaped '<' in text content",
        at: range,
        code: XmlDiagnosticCode.unescapedLessThan.rawValue
      ))
      return XmlToken(kind: .text, literal: "<", range: range, stringValue: "<")
    }

    // EOF right after <
    advanceSimple() // <
    let range = makeRange(start: start, end: currentPosition())
    diagnostics.append(Diagnostic.error(
      "Unexpected end of input after '<'",
      at: range,
      code: XmlDiagnosticCode.unexpectedEndOfInput.rawValue
    ))
    return XmlToken(kind: .unknown, literal: "<", range: range)
  }

  // MARK: - Inside Tag Scanning

  private mutating func scanInsideTag() -> XmlToken {
    // Skip whitespace and return it as a token
    if isWhitespaceByte(currentByte) {
      return scanWhitespace()
    }

    let start = currentPosition()
    let byte = currentByte
    let valueOffset = self.valueOffset
    self.valueOffset = nil

    if byte == UInt8(ascii: ">") {
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      inTag = false
      afterDoctypeOpen = false
      return XmlToken(kind: .rightAngleBracket, literal: ">", range: range)
    }

    if byte == UInt8(ascii: "/") {
      if peekAt(1) == UInt8(ascii: ">") {
        advanceSimple() // /
        advanceSimple() // >
        let range = makeRange(start: start, end: currentPosition())
        inTag = false
        return XmlToken(kind: .slashRightAngleBracket, literal: "/>", range: range)
      }
    }

    if byte == UInt8(ascii: "?") {
      if peekAt(1) == UInt8(ascii: ">") {
        advanceSimple() // ?
        advanceSimple() // >
        let range = makeRange(start: start, end: currentPosition())
        inTag = false
        return XmlToken(kind: .piClose, literal: "?>", range: range)
      }
    }

    if byte == UInt8(ascii: "[") && afterDoctypeOpen {
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      inDTDSubset = true
      inTag = false
      afterDoctypeOpen = false
      return XmlToken(kind: .leftBracket, literal: "[", range: range)
    }

    // In `b= c="2"`, the value of `b` is missing
    let isValue = valueOffset.map { closingSign != nil && ($0 == offset || !isAttributeAhead) } ?? false
    if isValue || byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
      return scanAttributeValue()
    }

    if byte == UInt8(ascii: "=") {
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      self.valueOffset = offset
      return XmlToken(kind: .equals, literal: "=", range: range)
    }

    if isNameStartByte(byte) {
      if afterDoctypeOpen {
        return scanDoctypeContextName()
      }
      return scanName()
    }

    // Unexpected character inside tag
    advanceSimple()
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unexpected character '\(lit)' in tag",
      at: range,
      code: XmlDiagnosticCode.unexpectedCharacter.rawValue
    ))
    return XmlToken(kind: .unknown, literal: lit, range: range)
  }

  // MARK: - Text

  private mutating func scanText() -> XmlToken {
    let start = currentPosition()
    var decoded = ""

    while !isAtEnd {
      let byte = currentByte
      if byte == UInt8(ascii: "<") || byte == UInt8(ascii: "&") {
        break
      }
      // Check for ]]> in text content
      if byte == UInt8(ascii: "]") {
        if peekAt(1) == UInt8(ascii: "]") && peekAt(2) == UInt8(ascii: ">") {
          // This is an error per XML 1.0 section 2.4
          let errStart = currentPosition()
          decoded.append("]")
          advance()
          decoded.append("]")
          advance()
          decoded.append(">")
          advance()
          let errRange = makeRange(start: errStart, end: currentPosition())
          diagnostics.append(Diagnostic.error(
            "The character sequence ']]>' is not allowed in text content",
            at: errRange,
            code: XmlDiagnosticCode.cdataEndInText.rawValue
          ))
          continue
        }
      }
      // Regular character - decode UTF-8
      let scalar = decodeUTF8Scalar()
      decoded.append(Character(scalar))
    }

    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    return XmlToken(kind: .text, literal: lit, range: range, stringValue: decoded)
  }

  // MARK: - Comment

  private mutating func scanComment(start: SourcePosition) -> XmlToken {
    // Consume <!--
    advanceBy(4)
    var body = ""

    while !isAtEnd {
      if currentByte == UInt8(ascii: "-") && peekAt(1) == UInt8(ascii: "-") {
        if peekAt(2) == UInt8(ascii: ">") {
          // End of comment -->
          advanceBy(3)
          let range = makeRange(start: start, end: currentPosition())
          let lit = range.substring(from: source)
          return XmlToken(kind: .comment, literal: lit, range: range, stringValue: body)
        } else {
          // -- inside comment body (invalid per XML 1.0)
          let dashStart = currentPosition()
          body.append("-")
          advanceSimple()
          body.append("-")
          advanceSimple()
          let dashRange = makeRange(start: dashStart, end: currentPosition())
          diagnostics.append(Diagnostic.error(
            "Double hyphen '--' is not allowed in comments",
            at: dashRange,
            code: XmlDiagnosticCode.doubleDashInComment.rawValue
          ))
        }
      } else {
        let scalar = decodeUTF8Scalar()
        body.append(Character(scalar))
      }
    }

    // Unterminated comment
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated comment",
      at: range,
      code: XmlDiagnosticCode.unterminatedComment.rawValue
    ))
    return XmlToken(kind: .comment, literal: lit, range: range, stringValue: body)
  }

  // MARK: - CDATA

  private mutating func scanCDATA(start: SourcePosition) -> XmlToken {
    // Consume <![CDATA[
    advanceBy(9)
    var body = ""

    while !isAtEnd {
      if currentByte == UInt8(ascii: "]") && peekAt(1) == UInt8(ascii: "]") && peekAt(2) == UInt8(ascii: ">") {
        advanceBy(3) // ]]>
        let range = makeRange(start: start, end: currentPosition())
        let lit = range.substring(from: source)
        return XmlToken(kind: .cdataSection, literal: lit, range: range, stringValue: body)
      }
      let scalar = decodeUTF8Scalar()
      body.append(Character(scalar))
    }

    // Unterminated CDATA
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated CDATA section",
      at: range,
      code: XmlDiagnosticCode.unterminatedCDATA.rawValue
    ))
    return XmlToken(kind: .cdataSection, literal: lit, range: range, stringValue: body)
  }

  // MARK: - Processing Instruction / XML Declaration

  private mutating func scanPIOrXmlDecl(start: SourcePosition) -> XmlToken {
    advanceSimple() // <
    advanceSimple() // ?

    let targetStart = currentPosition()
    var target = ""
    while !isAtEnd && isNameByte(currentByte) {
      target.append(Character(UnicodeScalar(currentByte)))
      advanceSimple()
    }

    if target.isEmpty {
      let range = makeRange(start: start, end: currentPosition())
      let lit = range.substring(from: source)
      diagnostics.append(Diagnostic.error(
        "Expected processing instruction target name",
        at: range,
        code: XmlDiagnosticCode.invalidName.rawValue
      ))
      return XmlToken(kind: .unknown, literal: lit, range: range)
    }

    if target.lowercased() == "xml" {
      if target == "xml" {
        let range = makeRange(start: start, end: currentPosition())
        let lit = range.substring(from: source)
        inTag = true
        closingSign = UInt8(ascii: "?")
        return XmlToken(kind: .xmlDeclOpen, literal: lit, range: range)
      } else {
        let range = makeRange(start: targetStart, end: currentPosition())
        diagnostics.append(Diagnostic.error(
          "Reserved processing instruction target 'xml' (case-insensitive)",
          at: range,
          code: XmlDiagnosticCode.reservedPITarget.rawValue
        ))
      }
    }

    return scanPIBody(start: start, target: target)
  }

  private mutating func scanPIBody(start: SourcePosition, target: String) -> XmlToken {
    var data: String?
    if !isAtEnd && isWhitespaceByte(currentByte) {
      advance()
      var dataStr = ""
      while !isAtEnd {
        if currentByte == UInt8(ascii: "?") && peekAt(1) == UInt8(ascii: ">") {
          break
        }
        let scalar = decodeUTF8Scalar()
        dataStr.append(Character(scalar))
      }
      data = dataStr
    }

    let piStringValue = target + (data.map { "\0" + $0 } ?? "")

    if !isAtEnd && currentByte == UInt8(ascii: "?") && peekAt(1) == UInt8(ascii: ">") {
      advanceSimple() // ?
      advanceSimple() // >
      let range = makeRange(start: start, end: currentPosition())
      let lit = range.substring(from: source)
      return XmlToken(
        kind: .processingInstruction, literal: lit,
        range: range, stringValue: piStringValue
      )
    }

    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Unterminated processing instruction",
      at: range,
      code: XmlDiagnosticCode.unterminatedProcessingInstruction.rawValue
    ))
    return XmlToken(
      kind: .processingInstruction, literal: lit,
      range: range, stringValue: piStringValue
    )
  }

  // MARK: - DOCTYPE

  private mutating func scanDoctypeOpen(start: SourcePosition) -> XmlToken {
    // Consume <!DOCTYPE
    advanceBy(9) // <!DOCTYPE
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    inTag = true
    closingSign = nil
    afterDoctypeOpen = true
    return XmlToken(kind: .doctypeOpen, literal: lit, range: range)
  }

  // MARK: - Name

  private mutating func scanName() -> XmlToken {
    let start = currentPosition()
    var name = ""

    // First byte must be a name start character
    if !isAtEnd && isNameStartByte(currentByte) {
      if currentByte < 0x80 {
        name.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      } else {
        let scalar = decodeUTF8Scalar()
        name.append(Character(scalar))
      }
    }

    // Subsequent bytes can be name chars (including : for namespace-prefixed names)
    while !isAtEnd && isNameByte(currentByte) {
      if currentByte < 0x80 {
        name.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      } else {
        let scalar = decodeUTF8Scalar()
        name.append(Character(scalar))
      }
    }

    let range = makeRange(start: start, end: currentPosition())
    return XmlToken(kind: .name, literal: name, range: range, stringValue: name)
  }

  // MARK: - Attribute Value

  /// Reads a value up to its closing quote. One without quotes ends at whitespace or at the end of the tag.
  private mutating func scanAttributeValue() -> XmlToken {
    let start = currentPosition()
    let quote = currentByte
    let isQuoted = quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'")
    if isQuoted { advanceSimple() }

    var decoded = ""

    while !isAtEnd && !(isQuoted ? currentByte == quote : isAtUnquotedValueEnd) {
      let byte = currentByte

      if byte == UInt8(ascii: "&") {
        // Entity/char reference inside attribute value
        let refDecoded = scanInlineReference(valueOffset: decoded.utf8.count)
        decoded.append(refDecoded)
        continue
      }

      if byte == UInt8(ascii: "<") {
        // < is not allowed in attribute values
        let errStart = currentPosition()
        decoded.append("<")
        advanceSimple()
        let errRange = makeRange(start: errStart, end: currentPosition())
        diagnostics.append(Diagnostic.error(
          "Unescaped '<' in attribute value",
          at: errRange,
          code: XmlDiagnosticCode.unescapedLessThan.rawValue
        ))
        continue
      }

      let scalar = decodeUTF8Scalar()
      decoded.append(Character(scalar))
    }

    let isTerminated = !isAtEnd
    if isQuoted { advanceSimple() } // consume closing quote
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    if !isQuoted {
      diagnostics.append(Diagnostic.error(
        "Attribute value not quoted",
        at: range,
        code: XmlDiagnosticCode.expectedAttributeValue.rawValue
      ))
    } else if !isTerminated {
      diagnostics.append(Diagnostic.error(
        "Unterminated attribute value",
        at: range,
        code: XmlDiagnosticCode.unterminatedAttributeValue.rawValue
      ))
    }
    return XmlToken(kind: .attributeValue, literal: lit, range: range, stringValue: decoded)
  }

  /// Whether a value without quotes ends here: at whitespace, `>`, `/>`, or `?>` in the XML declaration.
  private var isAtUnquotedValueEnd: Bool {
    isWhitespaceByte(currentByte) || currentByte == UInt8(ascii: ">") || currentByte == closingSign && peekAt(1) == UInt8(ascii: ">")
  }

  /// Whether an attribute begins here: a name and a `=`.
  private var isAttributeAhead: Bool {
    guard isNameStartByte(currentByte) else { return false }
    let rest = utf8[index...].drop(while: isNameByte).drop(while: isWhitespaceByte)
    return rest.first == UInt8(ascii: "=")
  }

  /// Scan an entity or character reference inline (inside attribute values).
  /// Returns the resolved string.
  private mutating func scanInlineReference(valueOffset: Int) -> String {
    let start = currentPosition()
    advanceSimple() // consume &

    if !isAtEnd && currentByte == UInt8(ascii: "#") {
      advanceSimple() // consume #
      return scanCharReferenceValue(start: start)
    }

    let name = scanReferenceName()

    if name.isEmpty {
      if !isAtEnd && currentByte == UInt8(ascii: ";") {
        advanceSimple() // consume ;
        let range = makeRange(start: start, end: currentPosition())
        diagnostics.append(Diagnostic.error(
          "Empty entity reference",
          at: range,
          code: XmlDiagnosticCode.emptyEntityReference.rawValue
        ))
        return "&;"
      }
      let range = makeRange(start: start, end: currentPosition())
      diagnostics.append(Diagnostic.error(
        "Invalid entity reference",
        at: range,
        code: XmlDiagnosticCode.unescapedAmpersand.rawValue
      ))
      return "&"
    }

    if !isAtEnd && currentByte == UInt8(ascii: ";") {
      advanceSimple() // consume ;
      if let resolved = Self.builtInEntity(name) {
        return resolved
      }
      // The parser knows the DTD: it puts the text in, or reports the entity as undeclared.
      let range = makeRange(start: start, end: currentPosition())
      unresolvedReferences.append(XmlEntityReference(name: name, range: range, valueOffset: valueOffset))
      return "&\(name);"
    }

    // Missing semicolon
    let range = makeRange(start: start, end: currentPosition())
    diagnostics.append(Diagnostic.error(
      "Expected ';' to end entity reference",
      at: range,
      code: XmlDiagnosticCode.expectedSemicolon.rawValue
    ))
    return "&\(name)"
  }

  private mutating func scanCharReferenceValue(start: SourcePosition) -> String {
    let (isHex, numStr) = scanCharRefDigits()

    if numStr.isEmpty {
      if !isAtEnd && currentByte == UInt8(ascii: ";") {
        advanceSimple()
      }
      let range = makeRange(start: start, end: currentPosition())
      diagnostics.append(Diagnostic.error(
        "Invalid character reference",
        at: range,
        code: XmlDiagnosticCode.invalidCharacterReference.rawValue
      ))
      return isHex ? "&#x;" : "&#;"
    }

    if !isAtEnd && currentByte == UInt8(ascii: ";") {
      advanceSimple()
    } else {
      let range = makeRange(start: start, end: currentPosition())
      diagnostics.append(Diagnostic.error(
        "Expected ';' to end character reference",
        at: range,
        code: XmlDiagnosticCode.expectedSemicolon.rawValue
      ))
      return isHex ? "&#x\(numStr)" : "&#\(numStr)"
    }

    return resolveCharCodePoint(
      numStr: numStr, isHex: isHex, start: start,
      fallback: isHex ? "&#x\(numStr);" : "&#\(numStr);"
    )
  }

  private mutating func scanCharRefDigits() -> (isHex: Bool, numStr: String) {
    var isHex = false
    if !isAtEnd && currentByte == UInt8(ascii: "x") {
      isHex = true
      advanceSimple()
    }
    var numStr = ""
    if isHex {
      while !isAtEnd && isHexDigit(currentByte) {
        numStr.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      }
    } else {
      while !isAtEnd && isDigit(currentByte) {
        numStr.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      }
    }
    return (isHex, numStr)
  }

  private mutating func resolveCharCodePoint(
    numStr: String, isHex: Bool, start: SourcePosition, fallback: String
  ) -> String {
    let codePoint = isHex ? UInt32(numStr, radix: 16) : UInt32(numStr, radix: 10)

    guard let resolvedCodePoint = codePoint else {
      let range = makeRange(start: start, end: currentPosition())
      diagnostics.append(Diagnostic.error(
        "Invalid character reference",
        at: range,
        code: XmlDiagnosticCode.invalidCharacterReference.rawValue
      ))
      return fallback
    }

    if !Self.isValidXmlChar(resolvedCodePoint) {
      let range = makeRange(start: start, end: currentPosition())
      diagnostics.append(Diagnostic.error(
        "Invalid XML character U+\(String(format: "%04X", resolvedCodePoint))",
        at: range,
        code: XmlDiagnosticCode.invalidXmlCharacter.rawValue
      ))
      return fallback
    }

    if let scalar = Unicode.Scalar(resolvedCodePoint) {
      return String(Character(scalar))
    }

    let range = makeRange(start: start, end: currentPosition())
    diagnostics.append(Diagnostic.error(
      "Invalid character reference",
      at: range,
      code: XmlDiagnosticCode.invalidCharacterReference.rawValue
    ))
    return fallback
  }

  // MARK: - Reference (outside tag)

  private mutating func scanReference() -> XmlToken {
    let start = currentPosition()
    advanceSimple() // consume &

    if !isAtEnd && currentByte == UInt8(ascii: "#") {
      advanceSimple() // consume #
      return scanCharReference(start: start)
    }

    let name = scanReferenceName()
    if name.isEmpty {
      return scanEmptyEntityReference(start: start)
    }

    return scanNamedEntityReference(start: start, name: name)
  }

  private mutating func scanReferenceName() -> String {
    let start = currentPosition()
    while !isAtEnd && isNameByte(currentByte) { // `;` is not a name byte
      advanceSimple()
    }
    return literal(from: start)
  }

  private mutating func scanEmptyEntityReference(start: SourcePosition) -> XmlToken {
    if !isAtEnd && currentByte == UInt8(ascii: ";") {
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      let lit = range.substring(from: source)
      diagnostics.append(Diagnostic.error(
        "Empty entity reference",
        at: range,
        code: XmlDiagnosticCode.emptyEntityReference.rawValue
      ))
      return XmlToken(kind: .entityReference, literal: lit, range: range, stringValue: "&;")
    }
    let range = makeRange(start: start, end: currentPosition())
    diagnostics.append(Diagnostic.error(
      "Unescaped '&' or invalid entity reference",
      at: range,
      code: XmlDiagnosticCode.unescapedAmpersand.rawValue
    ))
    return XmlToken(kind: .text, literal: "&", range: range, stringValue: "&")
  }

  private mutating func scanNamedEntityReference(start: SourcePosition, name: String) -> XmlToken {
    if !isAtEnd && currentByte == UInt8(ascii: ";") {
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      let lit = range.substring(from: source)
      if let resolved = Self.builtInEntity(name) {
        return XmlToken(kind: .entityReference, literal: lit, range: range, stringValue: resolved)
      }
      // Non-builtin entity: don't report error here; the parser will
      // check against the DTD entity map and report if undeclared.
      return XmlToken(kind: .entityReference, literal: lit, range: range, stringValue: "&\(name);")
    }

    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    diagnostics.append(Diagnostic.error(
      "Expected ';' to end entity reference",
      at: range,
      code: XmlDiagnosticCode.expectedSemicolon.rawValue
    ))
    return XmlToken(kind: .entityReference, literal: lit, range: range, stringValue: "&\(name)")
  }

  // MARK: - Character Reference

  private mutating func scanCharReference(start: SourcePosition) -> XmlToken {
    let (isHex, numStr) = scanCharRefDigits()

    if numStr.isEmpty {
      if !isAtEnd && currentByte == UInt8(ascii: ";") {
        advanceSimple()
      }
      let range = makeRange(start: start, end: currentPosition())
      let lit = range.substring(from: source)
      diagnostics.append(Diagnostic.error(
        "Invalid character reference",
        at: range,
        code: XmlDiagnosticCode.invalidCharacterReference.rawValue
      ))
      return XmlToken(kind: .charReference, literal: lit, range: range, stringValue: lit)
    }

    if !isAtEnd && currentByte == UInt8(ascii: ";") {
      advanceSimple()
    } else {
      let range = makeRange(start: start, end: currentPosition())
      let lit = range.substring(from: source)
      diagnostics.append(Diagnostic.error(
        "Expected ';' to end character reference",
        at: range,
        code: XmlDiagnosticCode.expectedSemicolon.rawValue
      ))
      return XmlToken(kind: .charReference, literal: lit, range: range, stringValue: lit)
    }

    return resolveCharReferenceToken(start: start, numStr: numStr, isHex: isHex)
  }

  private mutating func resolveCharReferenceToken(
    start: SourcePosition, numStr: String, isHex: Bool
  ) -> XmlToken {
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    let resolved = resolveCharCodePoint(
      numStr: numStr, isHex: isHex, start: start, fallback: lit
    )
    return XmlToken(kind: .charReference, literal: lit, range: range, stringValue: resolved)
  }

  // MARK: - Whitespace

  private mutating func scanWhitespace() -> XmlToken {
    let start = currentPosition()
    while !isAtEnd && isWhitespaceByte(currentByte) {
      advance()
    }
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    return XmlToken(kind: .whitespace, literal: lit, range: range)
  }

  // MARK: - piClose (?>)

  // piClose is handled in scanInsideTag as part of xmlDecl parsing
  // The parser handles transitioning out of inTag mode for ?> via the piClose token

  // MARK: - UTF-8 Scalar Decoding

  private mutating func decodeUTF8Scalar() -> Unicode.Scalar {
    let byte0 = currentByte
    if byte0 < 0x80 {
      // ASCII
      if byte0 == 0x0A || byte0 == 0x0D {
        advance()
      } else {
        advanceSimple()
      }
      return Unicode.Scalar(byte0)
    } else if byte0 < 0xC0 {
      advanceSimple()
      return Unicode.Scalar(0xFFFD)!
    } else if byte0 < 0xE0 {
      return decodeTwoByte(byte0)
    } else if byte0 < 0xF0 {
      return decodeThreeByte(byte0)
    } else {
      return decodeFourByte(byte0)
    }
  }

  private mutating func decodeTwoByte(_ leadByte: UInt8) -> Unicode.Scalar {
    let lead = UInt32(leadByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let cont1 = UInt32(currentByte)
    advanceSimple()
    let value = ((lead & 0x1F) << 6) | (cont1 & 0x3F)
    return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
  }

  private mutating func decodeThreeByte(_ leadByte: UInt8) -> Unicode.Scalar {
    let lead = UInt32(leadByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let cont1 = UInt32(currentByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let cont2 = UInt32(currentByte)
    advanceSimple()
    let value = ((lead & 0x0F) << 12) | ((cont1 & 0x3F) << 6) | (cont2 & 0x3F)
    return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
  }

  private mutating func decodeFourByte(_ leadByte: UInt8) -> Unicode.Scalar {
    let lead = UInt32(leadByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let cont1 = UInt32(currentByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let cont2 = UInt32(currentByte)
    advanceSimple()
    guard !isAtEnd else { return Unicode.Scalar(0xFFFD)! }
    let cont3 = UInt32(currentByte)
    advanceSimple()
    let value = ((lead & 0x07) << 18) | ((cont1 & 0x3F) << 12)
      | ((cont2 & 0x3F) << 6) | (cont3 & 0x3F)
    return Unicode.Scalar(value) ?? Unicode.Scalar(0xFFFD)!
  }

  // MARK: - Character Classification

  private func isWhitespaceByte(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
  }

  private func isDigit(_ byte: UInt8) -> Bool {
    byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
  }

  private func isHexDigit(_ byte: UInt8) -> Bool {
    isDigit(byte) ||
    (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f")) ||
    (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "F"))
  }

  /// XML name start character (simplified for ASCII + multibyte leading bytes)
  private func isNameStartByte(_ byte: UInt8) -> Bool {
    if byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z") { return true }
    if byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z") { return true }
    if byte == UInt8(ascii: "_") { return true }
    // Multibyte UTF-8 leading bytes — valid Unicode name starts
    if byte >= 0xC0 { return true }
    return false
  }

  /// XML name character
  private func isNameByte(_ byte: UInt8) -> Bool {
    if isNameStartByte(byte) { return true }
    if isDigit(byte) { return true }
    if byte == UInt8(ascii: "-") { return true }
    if byte == UInt8(ascii: ".") { return true }
    if byte == UInt8(ascii: ":") { return true } // namespace separator
    // Middle bytes of multi-byte UTF-8 (continuation bytes)
    if byte >= 0x80 && byte < 0xC0 { return true }
    return false
  }

  // MARK: - DTD Subset Scanning

  private mutating func scanDTDSubset() -> XmlToken {
    // Skip whitespace
    if isWhitespaceByte(currentByte) {
      return scanWhitespace()
    }

    let start = currentPosition()
    let byte = currentByte

    // ] closes the subset
    if byte == UInt8(ascii: "]") {
      advanceSimple()
      inDTDSubset = false
      inTag = true  // back to DOCTYPE tag for closing >
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .rightBracket, literal: "]", range: range)
    }

    // <!ELEMENT, <!ATTLIST, <!ENTITY, <!NOTATION, <!-- (comment)
    if byte == UInt8(ascii: "<") && peekAt(1) == UInt8(ascii: "!") {
      return scanDTDMarkup(start: start)
    }

    // %name; parameter entity reference
    if byte == UInt8(ascii: "%") {
      return scanParameterEntityReference(start: start)
    }

    // Anything else is unexpected in DTD context
    _ = decodeUTF8Scalar()
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    return XmlToken(kind: .unknown, literal: lit, range: range)
  }

  private mutating func scanDTDMarkup(start: SourcePosition) -> XmlToken {
    // Check for comments first
    if peekAt(2) == UInt8(ascii: "-") && peekAt(3) == UInt8(ascii: "-") {
      return scanComment(start: start)
    }

    // Check for declaration keywords using matchesAhead
    if matchesAhead([UInt8(ascii: "<"), UInt8(ascii: "!"),
                     UInt8(ascii: "E"), UInt8(ascii: "L"), UInt8(ascii: "E"),
                     UInt8(ascii: "M"), UInt8(ascii: "E"), UInt8(ascii: "N"),
                     UInt8(ascii: "T")]) {
      advanceBy(9) // <!ELEMENT
      inDTDDeclaration = true
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .elementDecl, literal: range.substring(from: source), range: range)
    }
    if matchesAhead([UInt8(ascii: "<"), UInt8(ascii: "!"),
                     UInt8(ascii: "A"), UInt8(ascii: "T"), UInt8(ascii: "T"),
                     UInt8(ascii: "L"), UInt8(ascii: "I"), UInt8(ascii: "S"),
                     UInt8(ascii: "T")]) {
      advanceBy(9) // <!ATTLIST
      inDTDDeclaration = true
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .attlistDecl, literal: range.substring(from: source), range: range)
    }
    if matchesAhead([UInt8(ascii: "<"), UInt8(ascii: "!"),
                     UInt8(ascii: "E"), UInt8(ascii: "N"), UInt8(ascii: "T"),
                     UInt8(ascii: "I"), UInt8(ascii: "T"), UInt8(ascii: "Y")]) {
      advanceBy(8) // <!ENTITY
      inDTDDeclaration = true
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .entityDecl, literal: range.substring(from: source), range: range)
    }
    if matchesAhead([UInt8(ascii: "<"), UInt8(ascii: "!"),
                     UInt8(ascii: "N"), UInt8(ascii: "O"), UInt8(ascii: "T"),
                     UInt8(ascii: "A"), UInt8(ascii: "T"), UInt8(ascii: "I"),
                     UInt8(ascii: "O"), UInt8(ascii: "N")]) {
      advanceBy(10) // <!NOTATION
      inDTDDeclaration = true
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .notationDecl, literal: range.substring(from: source), range: range)
    }

    // Unknown <! markup in DTD
    advanceSimple() // <
    advanceSimple() // !
    while !isAtEnd && currentByte != UInt8(ascii: ">") {
      advance()
    }
    if !isAtEnd { advanceSimple() } // >
    let range = makeRange(start: start, end: currentPosition())
    return XmlToken(kind: .unknown, literal: range.substring(from: source), range: range)
  }

  private mutating func scanDTDDeclarationContent() -> XmlToken {
    if isWhitespaceByte(currentByte) {
      return scanWhitespace()
    }

    let start = currentPosition()
    let byte = currentByte

    switch byte {
    case UInt8(ascii: ">"):
      advanceSimple()
      inDTDDeclaration = false
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .rightAngleBracket, literal: ">", range: range)
    case UInt8(ascii: "("):
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .leftParen, literal: "(", range: range)
    case UInt8(ascii: ")"):
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .rightParen, literal: ")", range: range)
    case UInt8(ascii: "|"):
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .pipeOperator, literal: "|", range: range)
    case UInt8(ascii: ","):
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .commaOperator, literal: ",", range: range)
    case UInt8(ascii: "?"):
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .questionMark, literal: "?", range: range)
    case UInt8(ascii: "*"):
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .asteriskOperator, literal: "*", range: range)
    case UInt8(ascii: "+"):
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .plusOperator, literal: "+", range: range)
    case UInt8(ascii: "%"):
      return scanParameterEntityReference(start: start)
    case UInt8(ascii: "\""), UInt8(ascii: "'"):
      return scanAttributeValue()
    case UInt8(ascii: "#"):
      return scanHashKeyword(start: start)
    default:
      if isNameStartByte(byte) {
        return scanDTDName(start: start)
      }
      advanceSimple()
      let range = makeRange(start: start, end: currentPosition())
      return XmlToken(kind: .unknown, literal: range.substring(from: source), range: range)
    }
  }

  private mutating func scanParameterEntityReference(start: SourcePosition) -> XmlToken {
    advanceSimple() // %
    var name = ""
    while !isAtEnd && currentByte != UInt8(ascii: ";") && !isWhitespaceByte(currentByte)
      && currentByte != UInt8(ascii: ">") {
      if currentByte < 0x80 {
        name.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      } else {
        let scalar = decodeUTF8Scalar()
        name.append(Character(scalar))
      }
    }
    if !isAtEnd && currentByte == UInt8(ascii: ";") {
      advanceSimple()
    }
    let range = makeRange(start: start, end: currentPosition())
    return XmlToken(kind: .parameterEntityReference, literal: range.substring(from: source), range: range, stringValue: name)
  }

  private mutating func scanHashKeyword(start: SourcePosition) -> XmlToken {
    advanceSimple() // #
    var word = ""
    while !isAtEnd && isNameByte(currentByte) {
      word.append(Character(UnicodeScalar(currentByte)))
      advanceSimple()
    }
    let range = makeRange(start: start, end: currentPosition())
    let lit = range.substring(from: source)
    switch word {
    case "PCDATA": return XmlToken(kind: .pcdataKeyword, literal: lit, range: range)
    case "REQUIRED": return XmlToken(kind: .requiredKeyword, literal: lit, range: range)
    case "IMPLIED": return XmlToken(kind: .impliedKeyword, literal: lit, range: range)
    case "FIXED": return XmlToken(kind: .fixedKeyword, literal: lit, range: range)
    default: return XmlToken(kind: .name, literal: lit, range: range, stringValue: "#\(word)")
    }
  }

  private mutating func scanDTDName(start: SourcePosition) -> XmlToken {
    var name = ""
    while !isAtEnd && isNameByte(currentByte) {
      if currentByte < 0x80 {
        name.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      } else {
        let scalar = decodeUTF8Scalar()
        name.append(Character(scalar))
      }
    }
    let range = makeRange(start: start, end: currentPosition())
    // Check for DTD keywords
    switch name {
    case "SYSTEM": return XmlToken(kind: .systemKeyword, literal: name, range: range)
    case "PUBLIC": return XmlToken(kind: .publicKeyword, literal: name, range: range)
    case "NDATA": return XmlToken(kind: .ndataKeyword, literal: name, range: range)
    case "EMPTY": return XmlToken(kind: .emptyKeyword, literal: name, range: range)
    case "ANY": return XmlToken(kind: .anyKeyword, literal: name, range: range)
    default: return XmlToken(kind: .name, literal: name, range: range, stringValue: name)
    }
  }

  /// Scan a name inside DOCTYPE tag context. Recognizes SYSTEM/PUBLIC keywords.
  private mutating func scanDoctypeContextName() -> XmlToken {
    let start = currentPosition()
    var name = ""

    if !isAtEnd && isNameStartByte(currentByte) {
      if currentByte < 0x80 {
        name.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      } else {
        let scalar = decodeUTF8Scalar()
        name.append(Character(scalar))
      }
    }

    while !isAtEnd && isNameByte(currentByte) {
      if currentByte < 0x80 {
        name.append(Character(UnicodeScalar(currentByte)))
        advanceSimple()
      } else {
        let scalar = decodeUTF8Scalar()
        name.append(Character(scalar))
      }
    }

    let range = makeRange(start: start, end: currentPosition())
    switch name {
    case "SYSTEM": return XmlToken(kind: .systemKeyword, literal: name, range: range)
    case "PUBLIC": return XmlToken(kind: .publicKeyword, literal: name, range: range)
    default: return XmlToken(kind: .name, literal: name, range: range, stringValue: name)
    }
  }

  // MARK: - Entity Resolution

  static func builtInEntity(_ name: String) -> String? {
    switch name {
    case "amp": return "&"
    case "lt": return "<"
    case "gt": return ">"
    case "apos": return "'"
    case "quot": return "\""
    default: return nil
    }
  }

  /// The character that `#60` or `#x3C` stands for, or `nil` if it stands for none that XML allows.
  static func character(forReference name: String) -> String? {
    guard name.hasPrefix("#") else { return nil }
    let isHex = name.hasPrefix("#x")
    let digits = name.dropFirst(isHex ? 2 : 1)
    guard let first = digits.utf8.first, first != UInt8(ascii: "+"),
      let codePoint = UInt32(digits, radix: isHex ? 16 : 10), isValidXmlChar(codePoint)
    else { return nil }
    return Unicode.Scalar(codePoint).map { String(Character($0)) }
  }

  // MARK: - Valid XML Character

  private static func isValidXmlChar(_ codePoint: UInt32) -> Bool {
    // XML 1.0 Char production:
    // #x9 | #xA | #xD | [#x20-#xD7FF] | [#xE000-#xFFFD] | [#x10000-#x10FFFF]
    if codePoint == 0x9 || codePoint == 0xA || codePoint == 0xD { return true }
    if codePoint >= 0x20 && codePoint <= 0xD7FF { return true }
    if codePoint >= 0xE000 && codePoint <= 0xFFFD { return true }
    if codePoint >= 0x10000 && codePoint <= 0x10FFFF { return true }
    return false
  }
}

// MARK: - Lexer extension for ?> handling in tag mode

extension XmlLexer {
  /// Special handling: when we're in tag mode after xmlDeclOpen or doctypeOpen,
  /// we need to handle ?> as piClose. This is done by the parser calling back
  /// to check for ?> tokens. The lexer's scanInsideTag handles this:
  /// Actually, for XML declarations we need to handle ?> explicitly.
  /// Let's add it to scanInsideTag.
}
