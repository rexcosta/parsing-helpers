import ParserCore

/// Words that are no name in any dialect, unless they stand in quotes. They begin the next part of a statement, so the
/// name or the expression before them is missing.
private let reservedWords: Set<String> = [
  "SELECT", "FROM", "WHERE", "GROUP", "HAVING", "ORDER", "UNION", "INTERSECT", "EXCEPT", "ON", "AS", "AND", "OR", "IN", "IS",
  "LIKE", "BETWEEN", "WHEN", "THEN", "ELSE", "INTO", "JOIN", "USING", "CREATE", "DROP", "ALTER", "INSERT", "UPDATE", "DELETE",
]

/// Words that go on with a query, so behind an expression or a table they are no alias. With `AS` before it, any word is one.
private let clauseWords: Set<String> = reservedWords.union([
  "LIMIT", "OFFSET", "FETCH", "FOR", "WINDOW", "MINUS", "INNER", "LEFT", "RIGHT", "FULL", "CROSS", "NATURAL", "SET", "VALUES",
  "NOT", "EXISTS", "CASE", "END", "ASC", "DESC", "PRIMARY", "FOREIGN", "REFERENCES", "UNIQUE", "CHECK", "DEFAULT", "CONSTRAINT",
  "NULL", "TRUE", "FALSE", "CAST", "WITH", "RETURNING",
])

extension SqlParserState {
  /// Whether a name can stand here.
  var isName: Bool {
    switch currentKind {
    case .quotedIdentifier: true
    case .identifier, .keyword: !reservedWords.contains(word)
    default: false
    }
  }

  /// Whether an alias without `AS` stands here. In MySQL and SQL Server it can be a text.
  private var isAlias: Bool {
    switch currentKind {
    case .quotedIdentifier, .stringLiteral: true
    case .identifier, .keyword: !clauseWords.contains(word) && !(isFirstInLine && statementWords.contains(word))
    default: false
    }
  }

  /// The word, name or text at the current position without its quotes. Nil if there is none.
  private var nameText: String? {
    switch currentKind {
    case .identifier, .keyword: currentToken.text
    case .quotedIdentifier(let name), .stringLiteral(let name): name
    default: nil
    }
  }

  /// Reads a name without a dot where nothing but a name can stand, so any word is one: that of a column in a list.
  mutating func readColumnName(_ description: String = "a column name") -> String? {
    guard let name = nameText else {
      reportMissing(description)
      return nil
    }
    advance()
    return name
  }

  /// Reads `(a, b)`.
  mutating func readColumnNames() -> [String] {
    let group = openGroup()
    var names: [String] = []
    repeat {
      if let name = readColumnName() { names.append(name) }
    } while skip(.comma)
    closeGroup(group)
    return names
  }

  /// Reads `users` or `shop.public.users`. A part that has a dot itself stays in quotes, so there is one way to read
  /// the whole name: `"a.b".c`.
  ///
  /// - Parameter description: What the name is for: "a table name".
  /// - Returns: Nil if no name stands here. This is reported.
  mutating func readName(_ description: String = "a name") -> String? {
    var isText = false
    if case .stringLiteral = currentKind { isText = true } // SQLite allows it, and `"users"` is a text in MySQL.
    guard isName || isText, let first = readColumnName() else {
      reportMissing(description)
      return nil
    }
    var name = quotedPart(first)
    while skip(.dot) { name += "." + quotedPart(readNameBehindDot(of: name)) }
    return name
  }

  /// Reads the part behind the dot that was just consumed: any word, or nothing in `db..users`. A reserved word
  /// behind a blank goes on with the statement, so in `a. FROM t` the part is missing.
  mutating func readNameBehindDot(of name: String) -> String {
    if currentKind == .dot { return "" }
    guard isName || lastEnd == start, let part = nameText else {
      report("Expected a name behind '\(name).'", .missingToken)
      return ""
    }
    advance()
    return part
  }

  /// Reads `AS name` or only `name`. Nil if there is no alias.
  mutating func readAlias() -> String? {
    guard skipWord("AS") else { return isAlias ? readColumnName() : nil }
    // In `1 AS FROM t`, the name is missing. In `1 AS from, 2` it is not.
    guard !reservedWords.contains(word) || isWord("FROM", at: 1) || [.comma, .rightParen, .semicolon, .eof].contains(kind(at: 1)) else {
      reportMissing("a name")
      return nil
    }
    return readColumnName("a name")
  }
}

extension SqlParserState {
  /// The name in the tokens from `first` on as that of a function: in capital letters, but not in quotes.
  func functionName(from first: Int) -> String {
    tokens(from: first).map { token in
      switch token.kind {
      case .quotedIdentifier(let name): quotedPart(name)
      default: token.text.uppercased()
      }
    }.joined()
  }
}

/// A part of a name as it stands between dots.
func quotedPart(_ part: String) -> String {
  part.contains(".") ? "\"\(part.replacing("\"", with: "\"\""))\"" : part
}
