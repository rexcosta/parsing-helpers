import ParserCore

// MARK: - Field Parsing Extension

extension InternalParser {

  /// Parse a single field starting at the current position.
  mutating func parseField(
    columnIndex: Int
  ) -> (CsvField, [Diagnostic]) {
    var fieldDiagnostics: [Diagnostic] = []
    let fieldStart = makePosition()

    guard let byte = peekByte() else {
      let pos = makePosition()
      return (CsvField(
        value: "", range: SourceRange(start: pos, end: pos),
        wasQuoted: false, columnIndex: columnIndex
      ), [])
    }

    let quoteByte = UInt8(ascii: quoteScalar)

    if byte == 0x20 || byte == 0x09 {
      if skipWhitespaceBeforeQuote(quoteByte: quoteByte) {
        return parseQuotedField(
          columnIndex: columnIndex,
          fieldStart: fieldStart,
          diagnostics: &fieldDiagnostics
        )
      }
    }

    if byte == quoteByte {
      return parseQuotedField(
        columnIndex: columnIndex,
        fieldStart: fieldStart,
        diagnostics: &fieldDiagnostics
      )
    }

    return parseUnquotedField(
      columnIndex: columnIndex,
      fieldStart: fieldStart,
      diagnostics: &fieldDiagnostics
    )
  }

  /// Skip whitespace before a quote character. Returns true if
  /// a quote was found after whitespace.
  private mutating func skipWhitespaceBeforeQuote(
    quoteByte: UInt8
  ) -> Bool {
    var lookahead = currentIndex
    while lookahead < utf8.endIndex
            && (utf8[lookahead] == 0x20
                || utf8[lookahead] == 0x09) {
      lookahead = utf8.index(after: lookahead)
    }
    guard lookahead < utf8.endIndex,
          utf8[lookahead] == quoteByte else {
      return false
    }
    while currentIndex < lookahead {
      currentIndex = utf8.index(after: currentIndex)
      currentOffset += 1
      currentColumn += 1
    }
    return true
  }

  mutating func parseQuotedField(
    columnIndex: Int,
    fieldStart: SourcePosition,
    diagnostics: inout [Diagnostic]
  ) -> (CsvField, [Diagnostic]) {
    let quoteByte = UInt8(ascii: quoteScalar)
    let delimByte = UInt8(ascii: delimScalar)
    advanceByte()

    var value = ""
    var terminated = false

    while !isAtEnd {
      let byte = peekByte()!
      if byte == quoteByte {
        advanceByte()
        if let next = peekByte(), next == quoteByte {
          value.append(Character(quoteScalar))
          advanceByte()
        } else {
          terminated = true
          break
        }
      } else {
        advanceScalar(into: &value, trackNewlines: true)
      }
    }

    let fieldEnd = makePosition()

    if !terminated {
      let diag = Diagnostic.error(
        "Unterminated quoted field",
        at: SourceRange(start: fieldStart, end: fieldEnd),
        code: CsvDiagnosticCode.unterminatedQuotedField.rawValue
      )
      diagnostics.append(diag)
      return (CsvField(
        value: value,
        range: SourceRange(start: fieldStart, end: fieldEnd),
        wasQuoted: true, columnIndex: columnIndex
      ), diagnostics)
    }

    checkPostQuoteCharacters(
      delimByte: delimByte, diagnostics: &diagnostics
    )

    let finalEnd = makePosition()
    return (CsvField(
      value: value,
      range: SourceRange(start: fieldStart, end: finalEnd),
      wasQuoted: true, columnIndex: columnIndex
    ), diagnostics)
  }

  private mutating func checkPostQuoteCharacters(
    delimByte: UInt8,
    diagnostics: inout [Diagnostic]
  ) {
    guard !isAtEnd,
          let byte = peekByte(),
          byte != delimByte && !isNewlineByte(byte) else {
      return
    }
    let badStart = makePosition()
    while !isAtEnd {
      guard let nextByte = peekByte() else { break }
      if nextByte == delimByte || isNewlineByte(nextByte) {
        break
      }
      advanceByte()
    }
    diagnostics.append(Diagnostic.warning(
      "Invalid characters after closing quote",
      at: SourceRange(start: badStart, end: makePosition()),
      code: CsvDiagnosticCode.invalidCharacterAfterQuote.rawValue
    ))
  }

  mutating func parseUnquotedField(
    columnIndex: Int,
    fieldStart: SourcePosition,
    diagnostics: inout [Diagnostic]
  ) -> (CsvField, [Diagnostic]) {
    let quoteByte = UInt8(ascii: quoteScalar)
    let delimByte = UInt8(ascii: delimScalar)
    var value = ""

    while !isAtEnd {
      let byte = peekByte()!
      if byte == delimByte || isNewlineByte(byte) { break }

      if byte == quoteByte {
        let quotePos = makePosition()
        let endPos = SourcePosition(
          offset: quotePos.offset + 1,
          line: quotePos.line,
          column: quotePos.column + 1
        )
        diagnostics.append(Diagnostic.warning(
          "Unquoted field contains quote character",
          at: SourceRange(start: quotePos, end: endPos),
          code: CsvDiagnosticCode.unquotedFieldContainsQuote.rawValue
        ))
        value.append(Character(quoteScalar))
        advanceByte()
        continue
      }

      advanceScalar(into: &value, trackNewlines: false)
    }

    let fieldEnd = makePosition()
    var finalValue = value
    if configuration.trimWhitespace {
      finalValue = value.trimmingCharacters(in: .whitespaces)
    }

    return (CsvField(
      value: finalValue,
      range: SourceRange(start: fieldStart, end: fieldEnd),
      wasQuoted: false, columnIndex: columnIndex
    ), diagnostics)
  }

  /// Advance past one (possibly multi-byte) Unicode scalar, appending
  /// it to the value string and updating position tracking.
  ///
  /// Not past a `Character`: a combining mark at the start of a field forms
  /// one character with the delimiter or quote before it.
  mutating func advanceScalar(
    into value: inout String,
    trackNewlines: Bool
  ) {
    let scalar = source.unicodeScalars[currentIndex]
    value.unicodeScalars.append(scalar)
    for _ in 0..<scalar.utf8.count
    where currentIndex < utf8.endIndex {
      if trackNewlines {
        let byte = utf8[currentIndex]
        currentIndex = utf8.index(after: currentIndex)
        currentOffset += 1
        if byte == 0x0A || byte == 0x0D {
          currentLine += 1
          currentColumn = 0
        } else {
          currentColumn += 1
        }
      } else {
        currentIndex = utf8.index(after: currentIndex)
        currentOffset += 1
        currentColumn += 1
      }
    }
  }
}
