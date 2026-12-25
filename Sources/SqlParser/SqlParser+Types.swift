import ParserCore

/// The units of an interval. Those with a `_` are of MySQL.
private let units: Set = [
  "YEAR", "QUARTER", "MONTH", "WEEK", "DAY", "HOUR", "MINUTE", "SECOND", "MICROSECOND", "YEAR_MONTH", "DAY_HOUR", "DAY_MINUTE", "DAY_SECOND",
  "DAY_MICROSECOND", "HOUR_MINUTE", "HOUR_SECOND", "HOUR_MICROSECOND", "MINUTE_SECOND", "MINUTE_MICROSECOND", "SECOND_MICROSECOND",
]

private extension SqlTokenKind {
  /// Whether it is a whole number or a text, as they stand in the parentheses of a type.
  var isPlainValue: Bool {
    switch self {
    case .integerLiteral, .stringLiteral: true
    default: false
    }
  }
}

extension SqlParserState {
  /// How many tokens the unit has that begins `offset` places on: 1 in `DAY`, 3 in `YEAR TO MONTH`. 0 if there is none.
  func unitLength(at offset: Int) -> Int {
    guard units.contains(word(at: offset)) else { return 0 }
    let length = 1 + groupLength(at: offset + 1) // `SECOND(3)`
    guard isWord("TO", at: offset + length), units.contains(word(at: offset + length + 1)) else { return length }
    return length + 2 + groupLength(at: offset + length + 2)
  }

  /// How many tokens the type has that begins here, as far as its first word tells: 1 in `a::date b`, where `b` is an alias,
  /// but 2 in `double precision`.
  var typeLength: Int {
    var length = 1
    while kind(at: length) == .dot && isName(at: length + 1) { length += 2 }
    switch (word, word(at: 1)) {
    case ("NATIONAL", "CHAR"), ("NATIONAL", "CHARACTER"): length = isWord("VARYING", at: 2) ? 3 : 2
    case ("DOUBLE", "PRECISION"), ("LONG", "RAW"), ("LONG", "VARCHAR"), ("LONG", "VARBINARY"), ("BIT", "VARYING"), ("BINARY", "VARYING"),
      ("CHAR", "VARYING"), ("CHARACTER", "VARYING"), ("NCHAR", "VARYING"), ("NATIONAL", "VARCHAR"): length = 2
    case ("CHARACTER", "LARGE"), ("CHAR", "LARGE"), ("BINARY", "LARGE"): length = 3 // `LARGE OBJECT`
    case ("INTERVAL", _): length += unitLength(at: 1)
    default: break
    }
    length += groupLength(at: length) // `(10, 2)`
    if ["WITH", "WITHOUT"].contains(word(at: length)) {
      let zone = isWord("LOCAL", at: length + 1) ? length + 2 : length + 1
      if isWord("ZONE", at: zone + 1) { length = zone + 2 } // behind `TIME`
    }
    while kind(at: length) == .leftBracket, groupLength(at: length) > 0 { length += groupLength(at: length) }
    return length
  }

  /// Reads a type up to the end of the group around it, with all words that it may have.
  mutating func readType() -> String {
    var length = 0
    while isName(at: length) || kind(at: length) == .dot || groupLength(at: length) > 0 { length += max(groupLength(at: length), 1) }
    return readType(length: length)
  }

  /// Reads the next `length` tokens as a type: `NUMERIC(10,2)`, `INT[]`. In capital letters, but not what stands in quotes.
  mutating func readType(length: Int) -> String {
    guard isName else {
      reportMissing("a type")
      return ""
    }
    var name = "", hasSpace = false
    for _ in 0..<length {
      let token = advance()
      if token.kind.isPlainValue && currentKind.isPlainValue { reportMissing("','") } // `DECIMAL(10 2)`
      switch token.kind {
      case .keyword, .identifier, .quotedIdentifier, .integerLiteral:
        name += hasSpace ? " " : ""
        // In SQL Server, quotes say nothing about a type: `[int]` is the same as `int`.
        if case .quotedIdentifier(let text) = token.kind { name += dialect == .sqlServer ? text.uppercased() : text } else { name += token.text.uppercased() }
        hasSpace = true
      default:
        name += token.text
        hasSpace = token.kind == .rightParen
      }
    }
    return name
  }
}
