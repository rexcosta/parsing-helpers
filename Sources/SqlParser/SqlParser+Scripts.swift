import ParserCore

// MARK: - Statements without a node

/// The words that begin a statement only in SQL Server. The tree has it as its tokens.
private let transactWords: Set<String> = [
  "BACKUP", "BREAK", "BULK", "CONTINUE", "DBCC", "DISABLE", "ELSE", "ENABLE", "GOTO", "IF", "PRINT", "RAISERROR", "RECONFIGURE",
  "RESTORE", "RETURN", "REVERT", "THROW", "WAITFOR", "WHILE",
]

/// Those that others have too, but in SQL Server they need no `;` before them.
private let sharedWords: Set<String> = ["CHECKPOINT", "CLOSE", "DEALLOCATE", "DECLARE", "END", "FETCH", "KILL", "OPEN", "SHUTDOWN"]

/// All words that begin a statement which the tree has as its tokens.
let rawWords: Set<String> = transactWords.union(sharedWords).union([
  "ANALYZE", "ATTACH", "AUDIT", "BINLOG", "CHANGE", "CHECK", "CLUSTER", "COMMENT", "COPY", "DETACH", "DISCARD", "DO",
  "FLASHBACK", "FLUSH", "HANDLER", "IMPORT", "INSTALL", "LISTEN", "LOAD", "LOCK", "MOVE", "NOAUDIT", "NOTIFY", "OPTIMIZE",
  "PREPARE", "PURGE", "REASSIGN", "REFRESH", "REINDEX", "RENAME", "REPAIR", "RESET", "SECURITY", "STOP", "UNINSTALL",
  "UNLISTEN", "UNLOCK", "XA",
])

/// Those that can be the whole statement.
private let lonelyWords: Set<String> = [
  "ANALYZE", "BEGIN", "BREAK", "CHECKPOINT", "CLUSTER", "CONTINUE", "ELSE", "END", "RECONFIGURE", "REINDEX", "RETURN", "REVERT",
  "SHUTDOWN", "THROW",
]

/// Reads a statement of which the tree has only the tokens. The `IF a`, `ELSE`, `BEGIN` and `END` of SQL Server are statements
/// too, and those between them stand in the list as all others.
func parseRawStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position, word = state.word
  guard state.isTransact || !transactWords.contains(word) else { return nil }
  guard lonelyWords.contains(word) || !state.isStatementEnd(at: 1) else { return nil }
  state.advance()
  switch word {
  case "BREAK", "CONTINUE", "ELSE": break
  case "GOTO": state.advance()
  case "BEGIN", "END": _ = state.skipWord("TRY") || state.skipWord("CATCH")
  case "IF", "WHILE":
    _ = parseExpression(&state)
    if state.position == first + 1 { return nil } // The condition is missing.
  default: state.skipRaw(from: first)
  }
  return .raw(state.tokens(from: first))
}

/// Reads the `name:` that a `GOTO` goes to.
func parseLabel(_ state: inout SqlParserState) -> SqlStatement? {
  guard state.isLabel() else { return nil }
  state.advance(by: 2)
  return .raw(state.tokens(from: state.position - 2))
}

/// `DECLARE a NUMBER; BEGIN … END;` is one statement in Oracle.
func parseDeclareStatement(_ state: inout SqlParserState) -> SqlStatement? {
  state.isOracleBatch ? parseBlock(&state) : parseRawStatement(&state)
}

private func parseBlock(_ state: inout SqlParserState) -> SqlStatement {
  let first = state.position
  state.skipProgram()
  return .raw(state.tokens(from: first))
}

// MARK: - Things without a node

/// Kinds of two words whose first word alone is a part of a table: `COLUMN MASTER KEY`, `PRIMARY XML INDEX`.
private let objectPairs = [
  "COLUMN": ["ENCRYPTION", "MASTER"], "PARTITION": ["FUNCTION", "SCHEME"], "PRIMARY": ["XML"],
]

/// What else `CREATE`, `ALTER` and `DROP` can have behind them, but for what has its own node.
private let objectWords: Set<String> = [
  "ACCESS", "AGGREGATE", "APPLICATION", "ASSEMBLY", "ASYMMETRIC", "AUTHORIZATION", "AVAILABILITY", "BROKER", "CAST", "CATALOG",
  "CERTIFICATE", "CLUSTER", "COLLATION", "CONTEXT", "CONTRACT", "CONVERSION", "CREDENTIAL", "DATA", "DATABASE",
  "DEFAULT", "DIMENSION", "DIRECTORY", "DOMAIN", "ENDPOINT", "EVENT", "EXTENSION", "FILE", "FUNCTION", "GROUP", "INDEX",
  "INSTANCE", "JAVA", "LANGUAGE", "LARGE", "LIBRARY", "LOGFILE", "LOGIN", "MASTER", "MESSAGE", "OPERATOR", "OUTLINE", "OWNED",
  "PACKAGE", "POLICY", "PROC", "PROCEDURE", "PROFILE", "PUBLIC", "PUBLICATION", "QUEUE", "RESOURCE", "ROLE",
  "ROLLBACK", "ROUTE", "ROUTINE", "RULE", "SCHEMA", "SEARCH", "SECURITY", "SEQUENCE", "SERVER", "SERVICE", "SESSION",
  "STATISTICS", "STOPLIST", "SUBSCRIPTION", "SYMMETRIC", "SYNONYM", "SYSTEM", "TABLESPACE", "TEXT", "TRANSFORM", "TRIGGER",
  "TYPE", "USER", "VIEW", "WORKLOAD", "XML",
]

/// Reads the rest of a `CREATE`, `ALTER` or `DROP` that has no node. Nil if the word here is nothing that a database can have.
///
/// - Parameter first: The position of its first word.
func parseObject(_ state: inout SqlParserState, _ first: Int, _ verb: String) -> SqlStatement? {
  guard objectPairs[state.word]?.contains(state.word(at: 1)) ?? objectWords.contains(state.word) else { return nil }
  switch (verb, state.word) {
  case ("CREATE", "EVENT"), ("CREATE", "PACKAGE"), ("CREATE", "RULE"): state.skipProgram()
  case ("CREATE", "TYPE") where state.isWord("BODY", at: 1): state.skipProgram()
  case ("ALTER", let kind) where ["EVENT", "FUNCTION", "PROC", "PROCEDURE", "TRIGGER", "VIEW"].contains(kind):
    state.skipProgram(isOne: false)
  case ("ALTER", "DEFAULT"): while !state.isAtStatementEnd { state.advance() } // `… GRANT SELECT ON TABLES TO a`
  default: state.skipRaw(from: first)
  }
  return .raw(state.tokens(from: first))
}

// MARK: - Transactions

/// The words that can follow `BEGIN`, `START`, `COMMIT` and `ROLLBACK`.
private let transactionWords: Set<String> = [
  "AND", "CHAIN", "COMMITTED", "CONSISTENT", "DEFERRABLE", "DEFERRED", "DISTRIBUTED", "EXCLUSIVE", "IMMEDIATE", "ISOLATION",
  "LEVEL", "MARK", "NO", "NOT", "ONLY", "PREPARED", "READ", "RELEASE", "REPEATABLE", "SERIALIZABLE", "SNAPSHOT", "TRAN",
  "TRANSACTION", "UNCOMMITTED", "WITH", "WORK", "WRITE",
]

/// `BEGIN` begins a transaction, or a block of statements that goes on to its `END`: always in Oracle and in SQL Server, and
/// if it has one in a script of any database.
func parseBeginStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  if state.isWord("START") {
    guard state.isWord("TRANSACTION", at: 1) else { return parseRawStatement(&state) } // `START SLAVE`
  } else if state.isBlock {
    return state.isOracleBatch ? parseBlock(&state) : parseRawStatement(&state)
  }
  state.advance()
  _ = state.skipTransactionWords()
  return .beginTransaction(BeginTransactionNode(range: state.range(from: first)))
}

func parseCommitStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  _ = state.skipTransactionWords()
  return .commit(CommitNode(range: state.range(from: first)))
}

/// `END` ends a block of statements, or a transaction.
func parseEndStatement(_ state: inout SqlParserState) -> SqlStatement? {
  if state.isStatementWord() { return parseRawStatement(&state) }
  return [.ansi, .postgresql, .sqlite].contains(state.dialect) ? parseCommitStatement(&state) : nil
}

func parseRollbackStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  var name = state.skipTransactionWords()
  if state.skipWord("TO") {
    _ = state.skipWord("SAVEPOINT")
    name = state.readName()
  }
  return .rollback(RollbackNode(toSavepoint: name, range: state.range(from: first)))
}

func parseSavepointStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  if state.isWord("SAVE") { // SQL Server: `SAVE TRAN a`
    guard state.isStatementWord() else { return nil }
    state.advance()
  }
  state.advance()
  guard let name = state.readName() else { return nil }
  return .savepoint(SavepointNode(name: name, range: state.range(from: first)))
}

func parseReleaseSavepointStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  _ = state.skipWord("SAVEPOINT")
  guard let name = state.readName() else { return nil }
  return .releaseSavepoint(ReleaseSavepointNode(name: name, range: state.range(from: first)))
}

extension SqlParserState {
  /// Consumes what can follow `BEGIN` or `COMMIT`: `TRANSACTION ISOLATION LEVEL READ COMMITTED, READ ONLY`.
  ///
  /// - Returns: The word behind `TRANSACTION`. In SQL Server it is the name of a transaction.
  fileprivate mutating func skipTransactionWords() -> String? {
    var name: String?
    while transactionWords.contains(word) && !isStatementWord() || currentKind == .comma {
      let last = advance().word
      if case .stringLiteral = currentKind, last == "MARK" || last == "PREPARED" { advance() }
      if last == "WITH" && currentKind == .leftParen { skipGroup() }
      guard isTransact && (last == "TRAN" || last == "TRANSACTION") && !isWord("TO") else { continue }
      if case .namedParam = currentKind { name = readName() } else if isName && !isFirstInLine() && !isNextStatement { name = readName() }
    }
    return name
  }
}

// MARK: - T-SQL

extension SqlParserState {
  /// Whether statements can stand here as SQL Server has them: without a `;`, and in `IF` and `BEGIN … END`.
  var isTransact: Bool { dialect == .sqlServer || dialect == .ansi }

  /// Whether the statement that began at `first` needs no `;` behind it, also if the next one stands in the same line.
  func needsNoEnd(from first: Int) -> Bool { dialect == .sqlServer || isTransactStatement(at: first - position) }

  /// Whether the word there, one of `rawWords`, begins a statement that needs no `;` before it. If what stands behind it does not
  /// go with that, it is a name: `SELECT open, close`.
  func isTransactStatement(at offset: Int) -> Bool {
    let word = word(at: offset), next = offset + 1
    guard isTransact && (transactWords.contains(word) || sharedWords.contains(word)) else { return false }
    switch word {
    case "ELSE": return true
    case "END": return isBlockWord(at: offset)
    case "FETCH": // or `FETCH NEXT 5 ROWS`
      let hasSign = [.minus, .plus].contains(kind(at: offset + 2)) // `FETCH RELATIVE -2 FROM a`
      return isWord("INTO", at: offset + 2) || kind(at: next) != .comma && (1...(hasSign ? 4 : 3)).contains { isWord("FROM", at: offset + $0) }
    case "BULK": return isWord("INSERT", at: next)
    case "DISABLE", "ENABLE": return isWord("TRIGGER", at: next)
    default:
      let isLonely = isStatementEnd(at: next) || statementWords.contains(self.word(at: next)) || isLabel(at: next)
      if isLonely && lonelyWords.contains(word) { return true }
      let hasSign = [.plus, .minus, .tilde].contains(kind(at: next)) // `RETURN -1`, but `close - open` is a value
      return isOperand(at: next) && (!hasSign || ["IF", "PRINT", "RETURN", "WHILE"].contains(word))
    }
  }

  /// Whether the name of a system procedure stands at the beginning of a batch, where it needs no `EXEC`: `sys.sp_help 'a'`.
  var isSystemProcedure: Bool {
    guard isTransact && [nil, .batchSeparator].contains(previousKind) else { return false }
    var last = 0
    while !isStatementEnd(at: last) && [kind(at: last), kind(at: last + 1)].contains(.dot) { last += 1 }
    return ["SP_", "XP_"].contains(word(at: last).prefix(3))
  }

  /// Whether `name:` stands there.
  func isLabel(at offset: Int = 0) -> Bool { kind(at: offset + 1) == .otherOperator(":") && isTransact && isName(at: offset) }
}

// MARK: - Blocks and programs

/// Words that go on with a query, but begin a statement in a program.
private let programWords: Set<String> = ["CASE", "FOR", "NULL", "VALUES"]

extension SqlParserState {
  /// Whether the word there, which can follow `BEGIN`, says that this begins a transaction.
  private func isTransactionWord(at offset: Int) -> Bool {
    transactionWords.contains(word(at: offset)) && !isWord("WITH", at: offset)
  }

  /// Finds the `END` of each `BEGIN`, so that a program can have a `;` between them. To call before anything is consumed.
  func findBlocks() -> [(begin: Int, end: Int)] {
    var open: [Int] = [], blocks: [(begin: Int, end: Int)] = [] // Each `CASE` has an `END` too.
    for index in 0..<count {
      switch word(at: index) {
      case "CASE" where index == 0 || !isWord("END", at: index - 1) && kind(at: index - 1) != .dot: open.append(index)
      case "BEGIN" where beginsBlock(at: index): open.append(index)
      case "COMMIT", "ROLLBACK": if let last = open.last, beginsTransaction(at: last) { open.removeLast() }
      case "END" where endsBlock(at: index):
        guard let first = open.popLast(), isWord("BEGIN", at: first) && !beginsTransaction(at: first) else { break }
        blocks.append((first, index))
      case "": if isBatchEnd(at: index) { open = [] }
      default: break
      }
    }
    return blocks
  }

  /// Whether the `BEGIN` there can begin a block, and is no name and no transaction.
  private func beginsBlock(at offset: Int) -> Bool {
    let next = offset + 1, leaders: Set = dialect.isAny(of: .oracle, .sqlServer) ? ["AS", "ELSE", "IS", "THEN"] : ["ELSE", "THEN"]
    guard isBlockPlace(at: offset) || leaders.contains(word(at: offset - 1)) else { return false }
    switch kind(at: next) {
    case .semicolon, .quotedIdentifier, .namedParam, .leftParen, .otherOperator("<<"): return true
    case .identifier, .keyword:
      let word = word(at: next)
      return !isTransactionWord(at: next) && (!isClauseWord(at: next) || statementWords.contains(word) || programWords.contains(word))
    default: return false
    }
  }

  /// Whether the `END` there ends a block or a `CASE`, and not the `IF` or the `LOOP` of a program.
  private func endsBlock(at offset: Int) -> Bool {
    guard isBlockPlace(at: offset), kind(at: offset + 1) != .dot else { return false }
    guard ["FOR", "IF", "LOOP", "REPEAT", "WHILE"].contains(word(at: offset + 1)) else { return true }
    return !isStatementEnd(at: offset + 2) && !isStatementEnd(at: offset + 3) // `END LOOP;`, `END LOOP a;`
  }

  /// Whether a statement or a value ends before the token there, or a label. Otherwise `begin` and `end` are names.
  private func isBlockPlace(at offset: Int) -> Bool {
    guard offset > 0 else { return true }
    if case .otherOperator(let sign) = kind(at: offset - 1) { return sign == ":" || sign == ">>" }
    if isWord("UPDATE", at: offset - 1) { return offset > 1 && isWord("FOR", at: offset - 2) }
    return isStatementEnd(at: offset - 1) || ["ALL", "ON"].contains(word(at: offset - 1)) || isBehindOperand(at: offset)
  }

  /// Whether the `BEGIN;` there begins a transaction. In SQL Server it can stand behind a condition too.
  private func beginsTransaction(at offset: Int) -> Bool {
    guard kind(at: offset + 1) == .semicolon && dialect != .sqlServer else { return false }
    return offset == 0 || isStatementEnd(at: offset - 1)
  }

  /// Whether a block of statements begins at the `BEGIN` here, and no transaction.
  fileprivate var isBlock: Bool {
    dialect == .oracle || isTransact && (isBlockWord() || dialect == .sqlServer && !isTransactionWord(at: 1))
  }

  /// Whether what stands here goes on to the next `/`, as the programs of Oracle do.
  fileprivate var isOracleBatch: Bool { dialect == .oracle || dialect == .ansi && batchEnd?.text == "/" }

  /// Goes on to the end of a program. It ends with its batch. Without one, it ends with a `;` that is not between `BEGIN` and
  /// `END`, if a statement can begin behind it.
  ///
  /// - Parameter isOne: Whether this is a program for sure. `ALTER PROCEDURE a COMPILE;` is none, so the next `/` is not its end.
  mutating func skipProgram(isOne: Bool = true) {
    if let batchEnd, isOne || batchEnd.text != "/" { return advance(by: batchEnd.offset) }
    if dialect == .sqlServer { return advance(by: count) }
    while !isAtStatementEnd || currentKind == .semicolon && isInProgram { advanceOverGroup() }
  }

  /// Whether the program goes on behind the `;` here.
  private var isInProgram: Bool {
    switch (dialect, word(at: 1)) {
    case (.postgresql, _), (.sqlite, _), (.sqlServer, _): false
    case (.mysql, let next): next == "END"
    case (.oracle, "END"), (.oracle, "PRAGMA"): true
    case (.ansi, "END"): kind(at: 2) != .semicolon // or a `COMMIT`
    case (_, "BEGIN"): isBlockWord(at: 1)
    case (_, let next): !isStatementEnd(at: 1) && !statementWords.contains(next) && !isNestedQuery(at: 1)
    }
  }

  /// Goes on to the end of a statement whose tokens are all that is kept of it. In the middle of a line, only T-SQL can begin
  /// the next one.
  mutating func skipRaw(from first: Int) {
    let needsNoEnd = self.needsNoEnd(from: first)
    while !isAtStatementEnd {
      if (needsNoEnd || isFirstInLine() || isBlockWord()) && beginsStatement(behind: first, needsNoEnd: needsNoEnd) { return }
      if isWord("WITH"), let end = endOfWith(at: 0), !isStatementEnd(at: end) { advance(by: end) }
      if currentKind == .rightParen { skipUnexpected() } else { skipPart() }
    }
  }
}
