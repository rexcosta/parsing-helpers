import ParserCore

// MARK: - GRANT, REVOKE, DENY

/// What GRANT, REVOKE and DENY have in common
private struct Rights {
  var isOptionOnly = false
  var privileges: [String] = []
  var objectType: String?
  var objects: [String] = []
  var users: [String] = []
  /// The words behind the users
  var options: [String] = []

  /// Whether `WITH GRANT OPTION` stands behind the users.
  var isGrantable: Bool { zip(options, options.dropFirst()).contains { ["ADMIN", "GRANT"].contains($0) && $1 == "OPTION" } }
}

func parseGrantStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  guard let rights = parseRights(&state) else { return nil }
  return .grant(GrantNode(
    privileges: rights.privileges, objectType: rights.objectType, onObject: rights.objects.first,
    otherObjects: Array(rights.objects.dropFirst()), toGrantee: rights.users[0], otherGrantees: Array(rights.users.dropFirst()),
    isGrantable: rights.isGrantable, range: state.range(from: first)))
}

func parseRevokeStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  guard let rights = parseRights(&state) else { return nil }
  return .revoke(RevokeNode(
    privileges: rights.privileges, objectType: rights.objectType, onObject: rights.objects.first,
    otherObjects: Array(rights.objects.dropFirst()), fromGrantee: rights.users[0], otherGrantees: Array(rights.users.dropFirst()),
    isOptionOnly: rights.isOptionOnly, isCascade: rights.options.contains("CASCADE"), range: state.range(from: first)))
}

func parseDenyStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  guard let rights = parseRights(&state) else { return nil }
  return .deny(DenyNode(
    privileges: rights.privileges, objectType: rights.objectType, onObject: rights.objects.first,
    otherObjects: Array(rights.objects.dropFirst()), toGrantee: rights.users[0], otherGrantees: Array(rights.users.dropFirst()),
    isCascade: rights.options.contains("CASCADE"), range: state.range(from: first)))
}

/// The words that end the privileges and the names behind them.
private let rightsWords: Set = ["ON", "TO", "FROM"]

/// The words that can follow the users.
private let rightsOptions: Set = [
  "AS", "CASCADE", "CONTAINER", "FORCE", "GRANTED", "IDENTIFIED", "IGNORE", "REQUIRE", "RESTRICT", "WITH",
]

/// Reads all of `GRANT SELECT, INSERT ON a.b TO c WITH GRANT OPTION`. Nil if nobody is named in it.
private func parseRights(_ state: inout SqlParserState) -> Rights? {
  var rights = Rights()
  let isRevoke = state.advance().word == "REVOKE"
  if isRevoke && state.isWord("OPTION", at: 1) && state.isWord("FOR", at: 2) {
    state.advance(by: 3)
    rights.isOptionOnly = true
  }
  repeat {
    if let privilege = readPrivilege(&state) { rights.privileges.append(privilege) }
    if state.isRowRight { state.reportMissing("','") }
  } while state.skip(.comma) || state.isRowRight
  if state.isWord("ON") || state.isWordOfRight {
    state.expectWord("ON")
    rights.objectType = readObjectType(&state)
    repeat { rights.objects.append(readObjectName(&state) ?? "") } while state.skip(.comma)
  }
  if !(isRevoke && state.isTransact && state.skipWord("TO")) { state.expectWord(isRevoke ? "FROM" : "TO") }
  repeat {
    _ = state.skipWord("GROUP") // PostgreSQL
    if let user = state.readUser() { rights.users.append(user) }
  } while state.skip(.comma)
  let options = state.position
  if rightsOptions.contains(state.word) && !state.isNextStatement {
    repeat { state.skipPart() } while !state.isAtStatementEnd && (!state.isNextStatement || state.isWord("OPTION", at: 1))
  }
  rights.options = state.tokens(from: options).map(\.word)
  return rights.users.isEmpty ? nil : rights
}

/// Reads `SELECT`, `UPDATE (a, b)`, `CREATE ANY TABLE`, or the name of a role.
private func readPrivilege(_ state: inout SqlParserState) -> String? {
  if state.word.isEmpty || rightsWords.contains(state.word) { return state.readUser("a privilege") }
  let first = state.position, isRowRight = state.isRowRight
  repeat { state.advance() } while !isRowRight && state.isWordOfRight && !state.isRowRight
  let name = state.text(from: first, isCapital: true)
  return state.currentKind == .leftParen ? "\(name) (\(state.readColumnNames().joined(separator: ", ")))" : name
}

private extension SqlParserState {
  /// Whether a word stands here that can belong to a right, and not to what follows.
  var isWordOfRight: Bool { !word.isEmpty && !rightsWords.contains(word) && !(isFirstInLine() && isNextStatement) }

  /// Whether one of the rights to the rows of a table stands here, which have one word: `SELECT`, but not `SELECT ANY TABLE`.
  var isRowRight: Bool {
    ["DELETE", "INSERT", "SELECT", "UPDATE"].contains(word) && isWordOfRight && !["ALL", "ANY", "HISTORY", "VERSIONING"].contains(self.word(at: 1))
  }
}

/// Reads the words before the name of what the rights are for: `SCHEMA`, `ALL TABLES IN SCHEMA`, `OBJECT::` in SQL Server.
private func readObjectType(_ state: inout SqlParserState) -> String? {
  let first = state.position
  while !state.word.isEmpty && !rightsWords.contains(state.word) {
    if state.kind(at: 1) == .doubleColon {
      state.advance()
      defer { state.advance() }
      return state.text(from: first, isCapital: true)
    }
    guard state.isObjectName(at: 1) else { break }
    state.advance()
  }
  return state.position == first ? nil : state.text(from: first, isCapital: true)
}

/// Reads `a.b`, `*.*`, `a.*` or `f(integer, text)`.
private func readObjectName(_ state: inout SqlParserState) -> String? {
  let isAll = state.currentKind == .asterisk
  if let schema = isAll ? "*" : state.nameText, state.kind(at: 1) == .dot && state.kind(at: 2) == .asterisk {
    state.advance(by: 3)
    return schema + ".*"
  }
  if rightsWords.contains(state.word) {
    state.reportMissing("a name")
    return nil
  }
  if isAll || state.isInteger(at: 0) { return state.advance().text } // `LARGE OBJECT 5`
  guard var name = state.kind(at: 1) == .unknown("@") ? state.readUser() : state.readName() else { return nil }
  if state.currentKind == .leftParen {
    let group = state.position
    state.skipGroup()
    name += state.text(from: group)
  }
  return name
}

extension SqlParserState {
  /// Whether the name of something can stand there, or a word before it.
  fileprivate func isObjectName(at offset: Int) -> Bool {
    switch kind(at: offset) {
    case .quotedIdentifier, .integerLiteral: true
    case .identifier, .keyword: !rightsWords.contains(word(at: offset)) && !(isFirstInLine(at: offset) && isStatementWord(at: offset))
    default: false
    }
  }

  /// Reads `(VERBOSE, FORMAT JSON)`, each option in capital letters.
  fileprivate mutating func readOptions() -> [String] {
    let group = openGroup()
    var options: [String] = []
    repeat {
      let first = position
      while ![.comma, .rightParen].contains(currentKind) && !isAtStatementEnd { advance() }
      if position > first { options.append(text(from: first, isCapital: true)) }
    } while skip(.comma)
    closeGroup(group)
    return options
  }
}

// MARK: - SET

func parseSetStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  var settings: [SetNode] = []
  repeat { settings += parseSettings(&state) } while state.isSetting(at: 1) && state.skip(.comma)
  guard var node = settings.first else { return nil }
  node.others = Array(settings.dropFirst())
  node.range = state.range(from: first)
  return .set(node)
}

/// Words that stand before the name of a setting.
private let scopes: Set = ["GLOBAL", "LOCAL", "PERSIST", "PERSIST_ONLY", "SESSION"]

/// The names of settings that have two words.
private let settingPairs = ["CHARACTER": "SET", "DEFAULT": "ROLE", "RESOURCE": "GROUP", "TIME": "ZONE", "XML": "OPTION"]

/// Reads `GLOBAL a = 1`, `search_path TO a, b`, `NOCOUNT ON`, or `ANSI_NULLS, ANSI_PADDING ON` of SQL Server. Empty if there is
/// no name, which is reported.
private func parseSettings(_ state: inout SqlParserState) -> [SetNode] {
  let first = state.position, scope = state.isScope(at: 0) ? state.advance().word : nil
  var names: [String] = []
  if let second = settingPairs[state.word], state.isWord(second, at: 1) {
    let name = state.position
    state.advance(by: 2)
    names = [state.text(from: name)]
  } else {
    repeat {
      guard let name = state.readName() else { return [] }
      names.append(name)
    } while state.isTransact && state.skip(.comma)
  }
  let sign = state.skipAssignment()
  let hasSign = sign != nil || state.skip(.equals) || state.skipWord("TO")
  if !hasSign && names[0].hasPrefix("@") && state.currentKind != .leftParen { state.reportMissing("'='") } // but `@a.modify('b')`
  let value = hasSign ? parseSettingValues(&state) : parseUnsignedValue(&state)
  let range = state.range(from: first)
  return names.map { SetNode(scope: scope, variable: $0, op: sign ?? "=", value: value, range: range) }
}

/// Reads what stands behind the `=`: `1`, or `a, b`, which is a list.
private func parseSettingValues(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position
  if state.isTransact && state.isWord("CURSOR") && !state.word(at: 1).isEmpty {
    state.skipRaw(from: first) // `CURSOR LOCAL FOR SELECT a`
    return .identifier(state.text(from: first), state.range(from: first))
  }
  var values = [parseSettingValue(&state)]
  while state.currentKind == .comma && !state.isSetting(at: 1) {
    state.advance()
    values.append(parseSettingValue(&state))
  }
  return values.count == 1 ? values[0] : .row(values, state.range(with: values[0]))
}

/// Reads the value of a setting that has no `=` before it. If this is more than one expression, the tree has the text.
private func parseUnsignedValue(_ state: inout SqlParserState) -> SqlExpression {
  var ahead = state
  let value = parseSettingValues(&ahead)
  if ahead.diagnostics.count == state.diagnostics.count && (ahead.currentKind == .comma || ahead.endsSetting) {
    state = ahead
    return value
  }
  if state.isAtStatementEnd || state.isNextStatement || state.currentKind == .comma { return parseExpression(&state) } // It is missing.
  let first = state.position
  repeat { state.advance() } while !state.endsSetting
  return .identifier(state.text(from: first), state.range(from: first))
}

/// Reads one value. Some words are one here that are none elsewhere: `ON`, `DEFAULT`, `DELETE`.
private func parseSettingValue(_ state: inout SqlParserState) -> SqlExpression {
  guard state.isWord("ON") || state.isLonelyWord else { return parseExpression(&state) }
  let token = state.advance()
  return .identifier(token.text, token.range)
}

extension SqlParserState {
  fileprivate func isScope(at offset: Int) -> Bool {
    scopes.contains(word(at: offset)) && isName(at: offset + 1) && !isWord("TO", at: offset + 1)
  }

  /// Whether the next setting stands there: `a.b = 1`, `GLOBAL a = 1`, `NAMES a`.
  fileprivate func isSetting(at offset: Int) -> Bool {
    if isWord("NAMES", at: offset) && isOperand(at: offset + 1) { return true }
    var end = isScope(at: offset) ? offset + 1 : offset
    if case .namedParam = kind(at: end) {} else if !isName(at: end) { return false }
    end += 1
    while kind(at: end) == .dot { end += 2 }
    return kind(at: end) == .equals || kind(at: end) == .otherOperator(":=")
  }

  /// Whether a setting without a `=` ends here. It ends with its line, unless there is a comma at the end of that.
  fileprivate var endsSetting: Bool {
    isAtStatementEnd || isFirstInLine() && previousKind != .comma || dialect != .oracle && isNextStatement
  }

  /// Whether the word here cannot begin an expression, but is all of the value: `journal_mode = DELETE`.
  fileprivate var isLonelyWord: Bool {
    guard !word.isEmpty && !isOperand(at: 0) else { return false }
    return isStatementEnd(at: 1) || [.comma, .rightParen].contains(kind(at: 1)) || isFirstInLine(at: 1)
  }
}

// MARK: - SHOW

/// The words behind what is shown.
private let showWords: Set = ["FOR", "FROM", "IN", "LIKE", "LIMIT", "ON", "WHERE"]

func parseShowStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  let type = state.position
  if state.skipWord("CREATE") { // The name of a thing follows.
    if !state.word.isEmpty { state.advance() }
  } else {
    while !showWords.contains(state.word) && (!state.word.isEmpty || state.currentKind == .dot) && !state.isNextLine(from: first) {
      state.advance()
    }
  }
  guard state.position > type else {
    state.reportMissing("a name")
    return nil
  }
  var node = ShowNode(objectType: state.text(from: type, isCapital: true), range: state.range(from: first))
  let rest = state.position
  while !state.isAtStatementEnd && !state.isNextLine(from: first) { state.advance() }
  if state.position > rest { node.rest = state.text(from: rest) }
  node.range = state.range(from: first)
  return .show(node)
}

// MARK: - EXPLAIN, DESCRIBE

func parseExplainStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  if let table = parseExplainedTable(&state, from: first) { return table }
  let (isAnalyze, options) = readExplainOptions(&state)
  state.depth += 1
  defer { state.depth -= 1 }
  guard let statement = parseStatement(&state).map(Box.init) else {
    state.reportMissing("a statement")
    return nil
  }
  return .explain(ExplainNode(isAnalyze: isAnalyze, options: options, statement: statement, range: state.range(from: first)))
}

/// Reads what stands before the statement: `ANALYZE`, `(COSTS OFF)`, `FORMAT=JSON`, `QUERY PLAN`, `PLAN FOR`.
@inline(never) // or what it needs is in the stack frame of `parseExplainStatement`
private func readExplainOptions(_ state: inout SqlParserState) -> (isAnalyze: Bool, options: [String]) {
  var isAnalyze = false, options: [String] = []
  while true {
    let first = state.position
    switch state.word {
    case "ANALYZE", "EXTENDED", "PARTITIONS", "VERBOSE": state.advance()
    case "FORMAT" where state.kind(at: 1) == .equals: state.advance(by: 3)
    case "QUERY" where state.isWord("PLAN", at: 1): state.advance(by: 2)
    case "PLAN" where ["FOR", "INTO", "SET"].contains(state.word(at: 1)): // Oracle
      while !state.isAtStatementEnd && !state.isWord("FOR") { state.advance() }
      options.append(state.text(from: first, isCapital: true))
      state.expectWord("FOR")
      continue
    case "" where state.currentKind == .leftParen && !state.isNestedQuery():
      options += state.readOptions()
      continue
    default:
      let analyze = options.last { $0.hasPrefix("ANALYZE") }
      if let analyze { isAnalyze = !["ANALYZE OFF", "ANALYZE FALSE", "ANALYZE 0"].contains(analyze) }
      return (isAnalyze, options.filter { !$0.hasPrefix("ANALYZE") })
    }
    options.append(state.text(from: first, isCapital: true))
  }
}

/// `EXPLAIN a b` is the same as `DESCRIBE a b` in MySQL. Nil if something else stands here.
@inline(never) // for the same reason
private func parseExplainedTable(_ state: inout SqlParserState, from first: Int) -> SqlStatement? {
  guard state.dialect.isAny(of: .mysql) && !state.isStatementWord() else { return nil }
  var ahead = state
  guard let table = parseDescribed(&ahead, from: first), ahead.isAtStatementEnd || ahead.isNextLine(from: first) else { return nil }
  state = ahead
  return table
}

func parseDescribeStatement(_ state: inout SqlParserState) -> SqlStatement? {
  if state.dialect.isAny(of: .mysql) && state.isExplained(at: 1) { return parseExplainStatement(&state) }
  let first = state.position
  state.advance()
  return parseDescribed(&state, from: first)
}

/// Reads `a`, or `a b` with a column of the table.
private func parseDescribed(_ state: inout SqlParserState, from first: Int) -> SqlStatement? {
  guard let table = state.readName("a table name") else { return nil }
  var node = DescribeNode(tableName: table, range: state.range(from: first))
  if state.dialect.isAny(of: .mysql) && state.isAlias() { node.column = state.readColumnName() }
  node.range = state.range(from: first)
  return .describe(node)
}

extension SqlParserState {
  /// Whether a statement stands there, or an option before it.
  fileprivate func isExplained(at offset: Int) -> Bool {
    isStatementWord(at: offset) || isNestedQuery(at: offset) || isWord("FORMAT", at: offset) && kind(at: offset + 1) == .equals
  }
}

// MARK: - Others

func parseUseStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  return .use(UseNode(databaseName: name, range: state.range(from: first)))
}

func parseVacuumStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  var node = VacuumNode(range: state.range(from: first))
  if state.currentKind == .leftParen { node.options = state.readOptions() }
  while ["ANALYZE", "FREEZE", "FULL", "VERBOSE"].contains(state.word) { node.options.append(state.advance().word) }
  if state.isName {
    let tables = state.readNames("a table name") { if $0.currentKind == .leftParen { $0.skipGroup() } } // its columns
    (node.tableName, node.otherTables) = (tables.first, Array(tables.dropFirst()))
  }
  if state.skipWord("INTO") { node.into = parseExpression(&state) }
  node.range = state.range(from: first)
  return .vacuum(node)
}

func parsePragmaStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  var value: SqlExpression?
  if state.skip(.equals) {
    value = parseSettingValue(&state)
  } else if state.currentKind == .leftParen {
    let group = state.openGroup()
    value = parseSettingValue(&state)
    state.closeGroup(group)
  }
  return .pragma(PragmaNode(name: name, value: value, range: state.range(from: first)))
}
