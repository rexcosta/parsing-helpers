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
    /// The position of the other parenthesis or bracket of a pair, or of the `END` for a `BEGIN`. -1 if there is none.
    var partner = -1
    /// The position of the `GO`, the `/` or the delimiter that ends the batch of this token. -1 if there is none.
    var batchEnd = -1
  }

  private var items: [Item]
  private let stack = StackLimit()
  let dialect: SqlDialect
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
  init(tokens: [SqlToken], dialect: SqlDialect, diagnostics: DiagnosticCollection) {
    var items = tokens.map { Item(token: $0, word: $0.word) }
    var open: [Int] = [], hasBatches = false, hasBlocks = false
    for (position, token) in tokens.enumerated() {
      switch token.kind {
      case .leftParen, .leftBracket: open.append(position)
      case .rightParen, .rightBracket:
        let isBracket = token.kind == .rightBracket
        while !isBracket, let last = open.last, tokens[last].kind == .leftBracket { open.removeLast() } // It has no end.
        guard let start = open.last, (tokens[start].kind == .leftBracket) == isBracket else { break }
        open.removeLast()
        items[start].partner = position
        items[position].partner = start
      case .semicolon, .batchSeparator:
        open = [] // No group goes over the end of a statement.
        if token.text != ";" { hasBatches = true }
      default: if items[position].word == "BEGIN" { hasBlocks = true }
      }
    }
    self.items = items
    self.dialect = dialect
    self.diagnostics = diagnostics
    if hasBatches { findBatches() }
    guard hasBlocks else { return }
    for block in findBlocks() { (self.items[block.begin].partner, self.items[block.end].partner) = (block.end, block.begin) }
  }

  /// Finds where the batch of each token ends.
  private mutating func findBatches() {
    var end = -1
    for index in items.indices.reversed() {
      let token = items[index].token
      if token.kind == .batchSeparator || token.kind == .semicolon && token.text != ";" && !token.text.hasPrefix("\\") { end = index }
      items[index].batchEnd = end
      let changesEnd = token.leadingTrivia.pieces.contains {
        if case .command(let text) = $0 { text.uppercased().hasPrefix("DELIMITER") } else { false }
      }
      if changesEnd { end = -1 } // What stands before `DELIMITER //` does not go up to the first `//`.
    }
  }

  // MARK: - Tokens

  var currentToken: SqlToken { items[position].token }
  var currentKind: SqlTokenKind { items[position].token.kind }
  var isAtEnd: Bool { position == items.count - 1 }

  /// Whether the statement ends here for sure.
  var isAtStatementEnd: Bool { isStatementEnd(at: 0) }

  func isStatementEnd(at offset: Int) -> Bool {
    switch kind(at: offset) {
    case .semicolon, .batchSeparator, .eof: true
    default: false
    }
  }

  var count: Int { items.count }

  /// The position `offset` places on, or that of the end of the text if it is nearer.
  private func index(at offset: Int) -> Int { min(position + offset, items.count - 1) }

  func kind(at offset: Int) -> SqlTokenKind { items[index(at: offset)].token.kind }

  /// The kind of the last token that was consumed. Nil at the beginning of the text.
  var previousKind: SqlTokenKind? { position == 0 ? nil : items[position - 1].token.kind }

  /// The tokens from `first` up to the current one.
  func tokens(from first: Int) -> [SqlToken] { items[first..<position].map(\.token) }

  @discardableResult
  mutating func advance() -> SqlToken {
    let token = currentToken
    advance(by: 1)
    return token
  }

  mutating func advance(by count: Int) { position = index(at: count) }

  /// Consumes a token, and with the first one of a group or of a block all of it.
  mutating func advanceOverGroup() { advance(by: max(items[position].partner - position, 0) + 1) }

  func isInteger(at offset: Int) -> Bool {
    if case .integerLiteral = kind(at: offset) { true } else { false }
  }

  /// The tokens from the one at `first` on as they are written, with one blank for all that stands between two of them.
  func text(from first: Int) -> String {
    var text = "", end: SourcePosition?
    for token in tokens(from: first) {
      if let end, end != token.range.start { text += " " }
      text += token.text
      end = token.range.end
    }
    return text
  }

  /// Consumes the token if it is of this kind.
  mutating func skip(_ kind: SqlTokenKind) -> Bool {
    guard currentKind == kind else { return false }
    advance()
    return true
  }

  var start: SourcePosition { items[position].token.range.start }

  /// The end of the last token that was consumed.
  var lastEnd: SourcePosition { end(before: position) }

  private func end(before position: Int) -> SourcePosition { position == 0 ? start : items[position - 1].token.range.end }

  /// From the token at `first` to the last one that was consumed. If there is none, a part is missing here. Then the range is
  /// empty and right behind the token before, so it lies inside of what that token belongs to.
  ///
  /// - Parameter hasStart: False if only the first part is missing. Then the range begins where that one should be.
  func range(from first: Int, hasStart: Bool = true) -> SourceRange {
    SourceRange(start: hasStart && position > first ? items[first].token.range.start : end(before: first), end: lastEnd)
  }

  /// From the start of `expression` to the last token that was consumed.
  func range(with expression: SqlExpression) -> SourceRange { SourceRange(start: expression.range.start, end: lastEnd) }

  /// How many tokens the group in parentheses or brackets has that begins `offset` places on. 0 if there is none.
  func groupLength(at offset: Int) -> Int {
    let first = index(at: offset)
    return items[first].word.isEmpty ? max(items[first].partner - first + 1, 0) : 0
  }

  func isBatchEnd(at offset: Int) -> Bool { items[index(at: offset)].batchEnd == index(at: offset) }

  /// Whether a `BEGIN` stands there that has an `END`, or the other way round.
  func isBlockWord(at offset: Int = 0) -> Bool {
    let item = items[index(at: offset)]
    return item.partner >= 0 && !item.word.isEmpty
  }

  /// How far the `GO`, the `/` or the delimiter is that ends the batch here, and its text. Nil if there is none.
  var batchEnd: (offset: Int, text: String)? {
    let end = items[position].batchEnd
    return end < 0 ? nil : (end - position, items[end].token.text)
  }

  // MARK: - Words

  /// The word at the current position in capital letters, or "" if there is none.
  var word: String { items[position].word }

  func word(at offset: Int) -> String { items[index(at: offset)].word }

  func isWord(_ word: String) -> Bool { items[position].word == word }

  func isWord(_ word: String, at offset: Int) -> Bool { self.word(at: offset) == word }

  /// Consumes the word if it stands here.
  mutating func skipWord(_ word: String) -> Bool {
    guard isWord(word) else { return false }
    advance()
    return true
  }

  /// Consumes `IF NOT EXISTS`, if it stands here.
  mutating func skipIfNotExists() -> Bool {
    guard skipWord("IF") else { return false }
    expectWord("NOT")
    expectWord("EXISTS")
    return true
  }

  /// Consumes `IF NOT EXISTS` behind the name of what is made, with an error. With a query, it begins the next statement there.
  mutating func skipLateIfNotExists() -> Bool {
    guard (0..<3).map(word(at:)) == ["IF", "NOT", "EXISTS"] && !isNestedQuery(at: 3) else { return false }
    reportUnexpected()
    return skipIfNotExists()
  }

  /// Consumes `IF EXISTS`, if it stands here.
  mutating func skipIfExists() -> Bool {
    guard isWord("EXISTS", at: 1) && skipWord("IF") else { return false }
    advance()
    return true
  }

  /// Whether the token `offset` places on is the first one in its line.
  func isFirstInLine(at offset: Int = 0) -> Bool {
    let index = index(at: offset)
    return index == 0 || items[index - 1].token.range.end.line < items[index].token.range.start.line
  }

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

  mutating func reportUnexpected() { report(isAtEnd ? "Unexpected end of the text" : "Unexpected '\(shortText)'", .unexpectedToken) }

  /// Leaves out what does not fit behind a name, with an error: the second word in `CREATE TABLE my table (…)`.
  mutating func skipUnexpected() {
    guard !isAtStatementEnd else { return }
    reportUnexpected()
    advance()
  }

  /// Warns of the token at `position`, which fits, but does not do what one may think.
  ///
  /// - Parameter message: Makes the message from the text of the token.
  mutating func warn(_ code: SqlDiagnosticCode, at position: Int, _ message: (String) -> String) {
    let token = items[position].token
    diagnostics.append(.warning(message(token.text), at: token.range, code: code.rawValue))
  }

  /// Reports something about the token at `position` that may be meant as it is.
  mutating func hint(_ code: SqlDiagnosticCode, at position: Int, _ message: String) {
    diagnostics.append(.info(message, at: items[position].token.range, code: code.rawValue))
  }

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

  /// Consumes the `)` for the `(` at `opening`, or the `]` for a `[`. What stands before it and does not fit is left out,
  /// with an error.
  mutating func closeGroup(_ opening: Int?) {
    guard let opening else {
      if currentKind == .rightParen && items[position].partner < 0 { advance() } // It belongs to the missing `(`.
      lastMistake = position // Without the `(`, too much can have been read as a part of the group.
      return
    }
    let isBracket = items[opening].token.kind == .leftBracket
    if skip(isBracket ? .rightBracket : .rightParen) { return }
    reportMissing(isBracket ? "']'" : "')'")
    if items[opening].partner >= position { position = items[opening].partner + 1 }
  }

  /// Leaves out a group in parentheses. What stands in it gives no message.
  mutating func skipGroup() {
    let group = openGroup()
    if let group, isClosed(group) { position = items[group].partner }
    closeGroup(group)
  }

  /// Leaves out the token here, or the group in parentheses that begins here, in a part that the tree has as text or not at all.
  /// Without its `)`, a group goes on to the end of the statement.
  mutating func skipPart() {
    let first = position
    advanceOverGroup()
    guard items[first].token.kind == .leftParen && !isClosed(first) else { return }
    while !isAtStatementEnd && !beginsStatement() { advanceOverGroup() }
    closeGroup(first)
  }

  /// The word behind the group that begins at `opening`: `OVER` in `f(a) OVER (…)`. Empty if there is none.
  func wordBehindGroup(_ opening: Int) -> String { isClosed(opening) ? word(at: items[opening].partner + 1 - position) : "" }

  /// Whether the parenthesis at `opening` has another one that closes it.
  func isClosed(_ opening: Int) -> Bool { items[opening].partner > opening }

  /// Whether a statement begins with the word there. In `comment.a` it is the name of a table, `REPLACE(a, b, c)` is a function,
  /// and `WITH NO DATA`, `START WITH 1` and `DROP STORAGE` belong to the statement before them.
  func isStatementWord(at offset: Int = 0) -> Bool {
    let word = word(at: offset)
    guard statementWords.contains(word), kind(at: offset + 1) != .dot else { return false }
    return switch word {
    case "REPLACE": isWord("INTO", at: offset + 1)
    case "WITH": endOfWith(at: offset) != nil
    case "START": isWord("TRANSACTION", at: offset + 1)
    case "DROP": !isWord("STORAGE", at: offset + 1)
    case "SAVE": isTransact && (isWord("TRAN", at: offset + 1) || isWord("TRANSACTION", at: offset + 1))
    case "RELEASE": isName(at: offset + 1)
    case "BEGIN": isTransact || !isBlockWord(at: offset) // In the others, a block is always a part of a program.
    case "ABORT": false
    default: !rawWords.contains(word) || isTransactStatement(at: offset)
    }
  }

  /// Whether the next statement begins here, though there is no `;` before it. In the middle of a line, some words need one.
  var isNextStatement: Bool { isStatementWord() && (isFirstInLine() || !isWord("DESC")) || isLabel() }

  /// Goes on to the end of the statement that began at `first`: a `;`, or a word that begins the next one.
  mutating func skipStatement(from first: Int) {
    while !isAtStatementEnd && !(position > first && beginsStatement(behind: items[first].word)) { advanceOverGroup() }
  }

  /// Whether the current word begins a statement, and does not belong to the one that began with `firstWord`.
  func beginsStatement(behind firstWord: String = "") -> Bool {
    let last = items[position - 1]
    guard isStatementWord(), last.token.kind != .comma else { return false }
    if leadingWords.contains(last.word) && (last.word != "ALL" || isWord("SELECT")) { return false }
    if last.word == "ON" && ["COMMIT", "DELETE", "INSERT", "SELECT", "TRUNCATE", "UPDATE"].contains(word) { return false }
    if word == "SET" && ["ALTER", "INSERT", "LOAD", "MERGE", "REPLACE", "UPDATE", "WITH"].contains(firstWord) { return false }
    return isFirstInLine() || !ambiguousWords.contains(word)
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
    while !isAtStatementEnd && ![.rightParen, .rightBracket].contains(currentKind) { advanceOverGroup() }
    lastMistake = position
    return range(from: first)
  }

  /// Whether the tree has too many levels here. That of a long chain has, though it takes no stack to parse.
  var isTreeTooDeep: Bool { stack.isReached(reserving: (depth + height) * stackPerLevel) }

  /// Leaves out `expression`, which ends here, if it has too many levels. Skips to the end of the group too, as all that
  /// follows there is another level.
  mutating func skipOverlyDeepTree(_ expression: SqlExpression) -> SqlExpression {
    guard isTreeTooDeep else { return expression }
    let start = expression.range.start
    if let last = diagnostics.all.last, last.code == SqlDiagnosticCode.depthLimitExceeded.rawValue, last.range.start >= start {
      lastMistake = position // It is reported already, for a part of this expression.
    }
    let end = skipOverlyDeepNesting().end
    height = 0
    return .identifier("", SourceRange(start: start, end: end))
  }
}

/// Words behind which a word such as `DELETE` does not begin a statement: `ON DELETE`, `FOR UPDATE`, `UNION ALL SELECT`.
private let leadingWords: Set<String> = [
  "FOR", "OR", "OF", "AS", "TO", "WITH", "AFTER", "BEFORE", "INSTEAD", "ALSO", "BULK", "THEN", "DO", "COMMIT", "UNION", "ALL",
  "INTERSECT", "EXCEPT", "MINUS",
]

/// Words that begin a statement, but often stand inside of others too: `ORDER BY a DESC`.
private let ambiguousWords: Set<String> = ["CALL", "DESC", "EXEC", "EXECUTE", "RELEASE", "SET", "SHOW", "START", "USE", "WITH"]
