import ParserCore

/// Words that are no name in any dialect, unless they stand in quotes. Most of them begin the next part of a statement, so the
/// name or the expression before them is missing.
private let reservedWords: Set<String> = [
  "SELECT", "FROM", "WHERE", "GROUP", "HAVING", "ORDER", "UNION", "INTERSECT", "EXCEPT", "ON", "AS", "AND", "OR", "IN", "IS",
  "LIKE", "BETWEEN", "WHEN", "THEN", "ELSE", "INTO", "JOIN", "USING", "CREATE", "DROP", "ALTER", "INSERT", "UPDATE", "DELETE",
  "ALL", "DISTINCT", "NOT", "NULL",
]

/// Words that go on with a query, so behind an expression or a table they are no alias. With `AS` before it, any word is one.
private let clauseWords: Set<String> = reservedWords.union([
  "LIMIT", "OFFSET", "FETCH", "FOR", "MINUS", "INNER", "LEFT", "RIGHT", "FULL", "CROSS", "NATURAL", "SET", "VALUES",
  "EXISTS", "CASE", "END", "ASC", "DESC", "PRIMARY", "FOREIGN", "REFERENCES", "UNIQUE", "CHECK", "DEFAULT", "CONSTRAINT",
  "TRUE", "FALSE", "CAST", "WITH", "RETURNING", "STRAIGHT_JOIN", "TABLESAMPLE",
])

/// Words that go on with a query only if one of these words is the next one. Otherwise they are names.
private let clausePairs: [String: Set<String>] = [
  "OUTER": ["APPLY", "JOIN"], "START": ["WITH"], "CONNECT": ["BY"], "INDEXED": ["BY"],
  "USE": ["INDEX", "KEY"], "FORCE": ["INDEX", "KEY"], "IGNORE": ["INDEX", "KEY"],
]

/// More words that a name or a value follows.
private let nameLeaders: Set<String> = ["ADD", "BY", "CASE", "COLUMN", "LIMIT", "OFFSET", "RETURNING", "SET", "TABLE", "TO"]

/// The clause words of one dialect
private let dialectWords: [SqlDialect: Set<String>] = [
  .sqlServer: ["BEGIN", "COMMIT", "DENY", "EXEC", "EXECUTE", "GRANT", "MERGE", "REVOKE", "ROLLBACK", "SAVE", "TRUNCATE", "USE"],
]

/// The same with a `(` as the next token.
private let groupWords: [SqlDialect: Set<String>] = [
  .mysql: ["PARTITION"], .oracle: ["PARTITION", "PIVOT", "SAMPLE", "UNPIVOT"], .sqlServer: ["OPTION", "PIVOT", "UNPIVOT"],
]

/// The clause words that can begin an operand. Others can too, but only as the name of a function: `LEFT(a, 1)`.
private let operandWords: Set<String> = ["NOT", "CASE", "NULL", "TRUE", "FALSE"]

extension SqlParserState {
  /// Whether a name can stand here.
  var isName: Bool { isName(at: 0) }

  func isName(at offset: Int) -> Bool {
    switch kind(at: offset) {
    case .quotedIdentifier: true
    case .identifier, .keyword: !reservedWords.contains(word(at: offset)) || isLikeName(at: offset)
    default: false
    }
  }

  /// SQLite has columns and a function with the name `like`. Before a text it is the operator, whose first value is missing.
  private func isLikeName(at offset: Int) -> Bool {
    guard dialect == .sqlite && isWord("LIKE", at: offset) else { return false }
    if case .stringLiteral = kind(at: offset + 1) { return false }
    return true
  }

  /// Whether an alias without `AS` stands `offset` places on. In MySQL and SQL Server it can be a text.
  func isAlias(at offset: Int = 0) -> Bool {
    switch kind(at: offset) {
    case .quotedIdentifier, .stringLiteral: true
    case .identifier, .keyword: !beginsClause(at: offset) && !isLock(at: offset)
    default: false
    }
  }

  /// Whether the word there goes on with the query, or begins the next statement.
  private func beginsClause(at offset: Int) -> Bool {
    let word = word(at: offset)
    if word == "WINDOW" { return isWindowClause(at: offset) }
    if clausePairs[word]?.contains(self.word(at: offset + 1)) == true { return true }
    if groupWords[dialect]?.contains(word) == true && kind(at: offset + 1) == .leftParen { return true }
    if clauseWords.contains(word) || dialectWords[dialect]?.contains(word) == true || isBlockWord(at: offset) { return true }
    guard isFirstInLine(at: offset) || dialect == .sqlServer && rawWords.contains(word) else { return false }
    return isStatementWord(at: offset) && (!rawWords.contains(word) || isBehindOperand(at: offset)) || isLabel(at: offset)
  }

  func isClauseWord(at offset: Int) -> Bool { clauseWords.contains(word(at: offset)) }

  /// Whether something ends with the token before the one there: a name, a value or a group. Otherwise a word such as `end` or
  /// `open` there can only be a name.
  func isBehindOperand(at offset: Int) -> Bool {
    guard position + offset > 0 else { return false }
    let last = word(at: offset - 1)
    return switch kind(at: offset - 1) {
    case .identifier, .keyword: last == "NULL" || !reservedWords.contains(last) && !nameLeaders.contains(last)
    case .quotedIdentifier, .stringLiteral, .integerLiteral, .decimalLiteral, .hexLiteral, .bitLiteral, .questionMark, .numberedParam,
      .namedParam, .rightParen, .rightBracket: true
    default: false
    }
  }

  /// Whether `WINDOW a AS` stands there. Otherwise `WINDOW` is a name.
  func isWindowClause(at offset: Int = 0) -> Bool {
    isWord("WINDOW", at: offset) && isName(at: offset + 1) && isWord("AS", at: offset + 2)
  }

  /// Whether the word here stands before its operand, and is not a name of its own as in `prior + 1`.
  var isPrefix: Bool { isOperand(at: 1) && kind(at: 1) != .plus && kind(at: 1) != .minus }

  /// Whether an operand can begin `offset` places on.
  func isOperand(at offset: Int) -> Bool {
    switch kind(at: offset) {
    case .identifier, .keyword:
      let word = word(at: offset)
      return !beginsClause(at: offset) || operandWords.contains(word) || kind(at: offset + 1) == .leftParen && !reservedWords.contains(word)
    case .quotedIdentifier, .stringLiteral, .integerLiteral, .decimalLiteral, .hexLiteral, .bitLiteral, .questionMark, .numberedParam,
      .namedParam, .leftParen, .leftBracket, .plus, .minus, .tilde: return true
    case .otherOperator(let sign): return dialect == .postgresql ? sign != ":" : sign == "!"
    default: return false
    }
  }

  /// The word, name or text at the current position without its quotes. Nil if there is none.
  var nameText: String? {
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

  /// Reads the name of a constraint: any word, or in the standard one with a schema, `a.b`.
  mutating func readConstraintName() -> String? { kind(at: 1) == .dot ? readName() : readColumnName("a name") }

  /// Reads `(a, b)`.
  ///
  /// - Parameter read: Reads one of the names.
  mutating func readColumnNames(_ read: (inout SqlParserState) -> String? = { $0.readColumnName() }) -> [String] {
    let group = openGroup()
    var names: [String] = []
    repeat {
      if let name = read(&self) { names.append(name) }
    } while skip(.comma)
    closeGroup(group)
    return names
  }

  /// Reads `a, b.c`.
  ///
  /// - Parameter readRest: Reads what can follow each name.
  mutating func readNames(_ description: String, _ readRest: (inout SqlParserState) -> Void = { _ in }) -> [String] {
    var names: [String] = []
    repeat {
      guard let name = readName(description) else { break }
      names.append(name)
      readRest(&self)
    } while skip(.comma)
    return names
  }

  /// Reads `users` or `shop.public.users`. A part that has a dot itself stays in quotes, so there is one way to read
  /// the whole name: `"a.b".c`.
  ///
  /// - Parameter description: What the name is for: "a table name".
  /// - Returns: Nil if no name stands here. This is reported.
  mutating func readName(_ description: String = "a name") -> String? {
    var name: String
    switch currentKind {
    case .namedParam: name = advance().text // A table variable in SQL Server, or a parameter in a script
    case .stringLiteral(let text), .quotedIdentifier(let text): // SQLite allows a text, and `"users"` is one in MySQL.
      name = quotedPart(text)
      advance()
    case _ where isName: name = advance().text
    default:
      reportMissing(description)
      return nil
    }
    while true {
      if skip(.dot) {
        name += "." + quotedPart(readNameBehindDot(of: name))
      } else if dialect == .oracle, case .namedParam = currentKind, lastEnd == start, currentToken.text.hasPrefix("@") {
        name += advance().text // `employees@remote` is in another database.
      } else {
        return name
      }
    }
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
    let hasWord = skipWord("AS")
    if case .stringLiteral = currentKind, [.oracle, .postgresql].contains(dialect) { reportMissing("a name") }
    guard hasWord else { return isAlias() ? readColumnName() : nil }
    // In `1 AS FROM t`, the name is missing. In `1 AS from, 2` it is not.
    guard !reservedWords.contains(word) || isWord("FROM", at: 1) || [.comma, .rightParen].contains(kind(at: 1)) || isStatementEnd(at: 1) else {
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
