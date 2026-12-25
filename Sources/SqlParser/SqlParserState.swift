import ParserCore

/// The stack that each level of the tree takes away from the nesting, in bytes. Some levels take less stack to parse than
/// to free, and a result has to be freed on a `Task` thread too.
private let stackPerLevel = 256

/// Keep this small. Helpers take it by value, so it is on the stack several times per nesting level: three more
/// properties took up to a third of the nesting depth away in a release build.
struct SqlParserState {
  private struct Item {
    let token: SqlToken
    /// The word in capital letters, or "" if the token is none or stands in quotes. Each dialect reserves other words,
    /// so the parser asks for words and not for keywords.
    let word: String
    /// The position of the other parenthesis of a pair, or -1 if there is none.
    var partner = -1
  }

  private let items: [Item]
  private let stack = StackLimit()
  /// How many levels of the tree there are around the current token.
  var depth = 0
  /// How many levels the expression right before the current token has.
  var height = 0
  /// Where the last mistake was reported or an overly deep group ended, or -1 once something fits again. The parts
  /// around it still look for what they need there, and must not report that this is missing too.
  private var lastMistake = -1
  private(set) var position = 0
  var diagnostics: DiagnosticCollection

  /// - Parameter tokens: All tokens, with the end of the text as the last one.
  init(tokens: [SqlToken], diagnostics: DiagnosticCollection) {
    var items = tokens.map { token in
      switch token.kind {
      case .keyword(let word): Item(token: token, word: word)
      case .identifier(let name): Item(token: token, word: name.uppercased())
      default: Item(token: token, word: "")
      }
    }
    var open: [Int] = []
    for (position, token) in tokens.enumerated() {
      switch token.kind {
      case .leftParen: open.append(position)
      case .rightParen:
        guard let start = open.popLast() else { break }
        items[start].partner = position
        items[position].partner = start
      case .semicolon: open = [] // No group goes over the end of a statement.
      default: break
      }
    }
    self.items = items
    self.diagnostics = diagnostics
  }

  // MARK: - Tokens

  var currentToken: SqlToken { items[position].token }
  var currentKind: SqlTokenKind { items[position].token.kind }
  var isAtEnd: Bool { position == items.count - 1 }

  func kind(at offset: Int) -> SqlTokenKind { items[min(position + offset, items.count - 1)].token.kind }

  /// The tokens from `first` up to the current one.
  func tokens(from first: Int) -> [SqlToken] { items[first..<position].map(\.token) }

  @discardableResult
  mutating func advance() -> SqlToken {
    let token = currentToken
    if !isAtEnd { position += 1 }
    return token
  }

  /// Consumes the token if it is of this kind.
  mutating func skip(_ kind: SqlTokenKind) -> Bool {
    guard currentKind == kind else { return false }
    advance()
    return true
  }

  var start: SourcePosition { items[position].token.range.start }

  /// The end of the last token that was consumed.
  var lastEnd: SourcePosition { items[max(position - 1, 0)].token.range.end }

  /// From the token at `first` to the last one that was consumed. Empty if there is none.
  func range(from first: Int) -> SourceRange {
    let start = items[first].token.range.start
    return SourceRange(start: start, end: position > first ? lastEnd : start)
  }

  // MARK: - Words

  /// The word at the current position in capital letters, or "" if there is none.
  var word: String { items[position].word }

  func word(at offset: Int) -> String { items[min(position + offset, items.count - 1)].word }

  func isWord(_ word: String) -> Bool { items[position].word == word }

  func isWord(_ word: String, at offset: Int) -> Bool { self.word(at: offset) == word }

  /// Consumes the word if it stands here.
  mutating func skipWord(_ word: String) -> Bool {
    guard isWord(word) else { return false }
    advance()
    return true
  }

  /// Whether the current token is the first one in its line.
  var isFirstInLine: Bool { position == 0 || items[position - 1].token.range.end.line < start.line }

  // MARK: - Mistakes

  /// To call where a statement begins: what is wrong there has nothing to do with the statement before it.
  mutating func forgetMistake() { lastMistake = -1 }

  /// Reports a mistake at the current token, but not one that the mistake right before it can have caused.
  mutating func report(_ message: String, _ code: SqlDiagnosticCode) {
    if lastMistake < 0 || position > lastMistake + 1 {
      diagnostics.append(.error(message, at: currentToken.range, code: code.rawValue))
    }
    lastMistake = position
  }

  /// - Parameter name: What is missing: "a table name".
  mutating func reportMissing(_ name: String) {
    report("Expected \(name)" + (isAtEnd ? "" : " before '\(shortText)'"), .missingToken)
  }

  mutating func reportUnexpected() { report("Unexpected '\(shortText)'", .unexpectedToken) }

  private var shortText: String {
    let text = currentToken.text
    return text.count > 30 ? "\(text.prefix(30))…" : text
  }

  /// Consumes the word, or reports that it is missing.
  mutating func expectWord(_ word: String) {
    if !skipWord(word) { reportMissing("'\(word)'") }
  }

  /// Consumes the sign, or reports that it is missing.
  mutating func expect(_ kind: SqlTokenKind, _ text: String) {
    if !skip(kind) { reportMissing("'\(text)'") }
  }

  /// Consumes a `(`. Returns its position for `closeGroup`, or nil if it is missing, which is reported.
  mutating func openGroup() -> Int? {
    guard skip(.leftParen) else {
      reportMissing("'('")
      return nil
    }
    return position - 1
  }

  /// Consumes the `)` for the `(` at `opening`. What stands before it and does not fit is left out, with an error.
  mutating func closeGroup(_ opening: Int?) {
    guard let opening else {
      if currentKind == .rightParen && items[position].partner < 0 { advance() } // It belongs to the missing `(`.
      return
    }
    if skip(.rightParen) { return }
    reportMissing("')'")
    if items[opening].partner >= position { position = items[opening].partner + 1 }
  }

  /// Goes on to the end of the statement that began at `first`: a `;`, or a word that begins the next one.
  mutating func skipStatement(from first: Int) {
    while !isAtEnd && currentKind != .semicolon && !(position > first && beginsStatement(behind: items[first].word)) {
      position = max(position, items[position].partner)
      advance()
    }
  }

  /// Whether the current word begins a statement, and does not belong to the one that began with `firstWord`.
  private func beginsStatement(behind firstWord: String) -> Bool {
    let last = items[position - 1]
    guard statementWords.contains(word), last.token.kind != .comma, !leadingWords.contains(last.word) else { return false }
    if word == "SET" && ["ALTER", "INSERT", "MERGE", "UPDATE"].contains(firstWord) { return false }
    return isFirstInLine || !ambiguousWords.contains(word)
  }

  // MARK: - Overly deep nesting

  /// Whether there is no room for the statement, SELECT or expression that starts here.
  mutating func isTooDeep() -> Bool {
    guard stack.isReached(reserving: depth * stackPerLevel) else {
      if position > lastMistake + 1 { lastMistake = -1 }
      return false
    }
    return true
  }

  /// Reports that nesting is too deep here, then skips to the end of the enclosing group or statement.
  mutating func skipOverlyDeepNesting() -> SourceRange {
    let first = position
    if lastMistake < 0 {
      diagnostics.append(.error(
        "Nesting is too deep to parse; the rest of this group is skipped",
        at: currentToken.range, code: SqlDiagnosticCode.depthLimitExceeded.rawValue))
    }
    while !isAtEnd && currentKind != .semicolon && currentKind != .rightParen {
      position = max(position, items[position].partner)
      advance()
    }
    lastMistake = position
    return range(from: first)
  }

  /// Leaves out `expression`, which ends here, if it has too many levels. A long chain of operators has, though it takes no
  /// stack to parse. Skips to the end of the group too, as all that follows there is another level.
  mutating func skipOverlyDeepTree(_ expression: SqlExpression) -> SqlExpression {
    guard stack.isReached(reserving: (depth + height) * stackPerLevel) else { return expression }
    let start = expression.range.start
    if let last = diagnostics.all.last, last.code == SqlDiagnosticCode.depthLimitExceeded.rawValue, last.range.start >= start {
      lastMistake = position // It is reported already, for a part of this expression.
    }
    let end = skipOverlyDeepNesting().end
    height = 0
    return .identifier("", SourceRange(start: start, end: max(end, expression.range.end)))
  }
}

/// Words behind which a word such as `DELETE` does not begin a statement: `ON DELETE`, `FOR UPDATE`, `UNION ALL SELECT`.
private let leadingWords: Set<String> = [
  "ON", "FOR", "OR", "OF", "AS", "TO", "WITH", "AFTER", "BEFORE", "THEN", "DO", "COMMIT", "UNION", "ALL", "INTERSECT",
  "EXCEPT", "MINUS",
]

/// Words that begin a statement, but often stand inside of others too: `ORDER BY a DESC`.
private let ambiguousWords: Set<String> = ["CALL", "DESC", "EXEC", "EXECUTE", "RELEASE", "SET", "SHOW", "START", "USE", "WITH"]
