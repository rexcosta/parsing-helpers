import ParserCore

// MARK: - CREATE

func parseCreateStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  let modifiers = state.readModifiers(), object = state.word
  switch object {
  case "INDEX": return parseCreateIndex(&state, first, modifiers)
  case _ where modifiers.contains("UNIQUE"): return nil
  case "TABLE":
    state.advance()
    return parseCreateTable(&state, first, isTemporary: modifiers.contains("TEMPORARY"))
  case "VIEW": return parseCreateView(&state, first, modifiers)
  case "SCHEMA", "DATABASE": if !state.isPartOfDatabase { return parseCreateSchema(&state, first) }
  case "PROC": return parseCreateProgram(&state, first, .procedure)
  default: if let kind = ProgramKind(rawValue: object.lowercased()) { return parseCreateProgram(&state, first, kind) }
  }
  return parseObject(&state, first, "CREATE")
}

/// Words that can stand between `CREATE` and the kind of what is made.
private let modifiers: Set = [
  "TEMP", "TEMPORARY", "GLOBAL", "LOCAL", "PRIVATE", "UNLOGGED", "VIRTUAL", "FOREIGN", "EXTERNAL", "MATERIALIZED",
  "RECURSIVE", "NO", "FORCE", "NOFORCE", "EDITIONABLE", "NONEDITIONABLE", "CONSTRAINT", "UNIQUE", "CLUSTERED", "NONCLUSTERED",
  "COLUMNSTORE", "FULLTEXT", "SPATIAL", "BITMAP",
]

extension SqlParserState {
  /// Whether `DATABASE LINK` or a like word stands here, which is no database.
  fileprivate var isPartOfDatabase: Bool { ["AUDIT", "ENCRYPTION", "LINK", "SCOPED"].contains(word(at: 1)) && isName(at: 2) }

  /// Reads the words between `CREATE` and the kind of what is made, with `TEMPORARY` for `TEMP`. Those with a value, such as
  /// `DEFINER = a`, and `OR REPLACE` are left out.
  mutating func readModifiers() -> [String] {
    var words: [String] = []
    if skipWord("OR") && !skipWord("ALTER") { expectWord("REPLACE") }
    while true {
      if modifiers.contains(word) {
        words.append(word == "TEMP" ? "TEMPORARY" : word)
        advance()
      } else if skipWord("DEFINER") {
        expect(.equals, "=")
        _ = readUser()
      } else if isWord("ALGORITHM") && kind(at: 1) == .equals || isWord("SQL") && isWord("SECURITY", at: 1) {
        advance(by: 3)
      } else {
        return words
      }
    }
  }
}

private func parseCreateView(_ state: inout SqlParserState, _ first: Int, _ modifiers: [String]) -> SqlStatement? {
  state.advance()
  let isOptional = state.skipIfNotExists()
  guard let name = state.readName() else { return nil }
  let isLate = state.skipLateIfNotExists(), isSign = state.word.isEmpty && state.currentKind != .leftParen
  if isSign || !modifiers.contains("MATERIALIZED") && state.isWord("AS", at: 1) { state.skipUnexpected() }
  let columns = state.currentKind == .leftParen ? state.readColumnNames() : nil
  while !state.isWord("AS") && (state.isWord("WITH") || !state.isNestedQuery()) && state.skipOption() {}
  state.expectWord("AS")
  guard state.isNestedQuery() else {
    state.reportMissing("a query")
    return nil
  }
  var node = CreateViewNode(name: name, columns: columns, query: parseQuery(&state), range: state.range(from: first))
  node.ifNotExists = isOptional || isLate
  (node.isTemporary, node.isMaterialized) = (modifiers.contains("TEMPORARY"), modifiers.contains("MATERIALIZED"))
  if state.isWord("WITH") { while state.skipOption() {} } // `WITH CHECK OPTION`, `WITH NO DATA`
  node.range = state.range(from: first)
  return .createView(node)
}

private func parseCreateIndex(_ state: inout SqlParserState, _ first: Int, _ modifiers: [String]) -> SqlStatement? {
  state.advance()
  _ = state.skipWord("CONCURRENTLY")
  let isOptional = state.skipIfNotExists()
  guard let name = state.isWord("ON") ? "" : state.readName() else { return nil } // PostgreSQL finds a name itself.
  let isLate = state.skipLateIfNotExists()
  if state.isWord("ON", at: 1) { state.skipUnexpected() }
  var node = CreateIndexNode(
    name: name, ifNotExists: isOptional || isLate, tableName: "", columns: [], isUnique: modifiers.contains("UNIQUE"),
    range: state.range(from: first))
  let kinds = modifiers.filter { $0 != "UNIQUE" }
  node.method = kinds.isEmpty ? state.readMethod() : kinds.joined(separator: " ")
  state.expectWord("ON")
  if state.kind(at: 1) != .leftParen { state.skipOnly() }
  guard let table = state.readName("a table name") else { return nil }
  node.tableName = table
  node.method = state.readMethod() ?? node.method
  if state.currentKind == .leftParen || !modifiers.contains("COLUMNSTORE") {
    (node.parts, node.columns) = parseKeyParts(&state, hasClasses: state.dialect == .postgresql || state.dialect == .ansi)
  }
  let end = state.position
  while state.position > end || !state.word.isEmpty {
    if let method = state.readMethod() {
      node.method = method
    } else if state.skipWord("INCLUDE") {
      node.included = state.readColumnNames()
    } else if state.skipWord("WHERE") {
      node.whereClause = parseExpression(&state)
    } else if !state.skipOption() {
      break
    }
  }
  node.range = state.range(from: first)
  return .createIndex(node)
}

private func parseCreateSchema(_ state: inout SqlParserState, _ first: Int) -> SqlStatement? {
  state.advance()
  let isOptional = state.skipIfNotExists()
  _ = state.skipWord("AUTHORIZATION") // Without a name, the schema has that of its owner.
  guard let name = state.readName() else { return nil }
  let isLate = state.skipLateIfNotExists()
  if !state.word.isEmpty { while state.skipOption() {} }
  return .createSchema(CreateSchemaNode(name: name, ifNotExists: isOptional || isLate, range: state.range(from: first)))
}

/// The body of a program is kept as it is.
private func parseCreateProgram(_ state: inout SqlParserState, _ first: Int, _ kind: ProgramKind) -> SqlStatement? {
  state.advance()
  _ = state.skipIfNotExists()
  guard let name = state.readName() else { return nil }
  _ = state.skipLateIfNotExists()
  let start = state.position
  state.skipProgram()
  let body = RawBodyNode(tokens: state.tokens(from: start), range: state.range(from: start))
  return .createProgram(CreateProgramNode(kind: kind, name: name, body: body, range: state.range(from: first)))
}

// MARK: - DROP, TRUNCATE

func parseDropStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  _ = state.skipWord("TEMPORARY") || state.skipWord("MATERIALIZED")
  let object = state.word
  guard ["TABLE", "VIEW", "INDEX", "SCHEMA", "DATABASE"].contains(object) && !state.isPartOfDatabase else {
    return parseObject(&state, first, "DROP")
  }
  state.advance()
  if object == "INDEX" { _ = state.skipWord("CONCURRENTLY") }
  let isOptional = state.skipIfExists()
  var table: String?
  let names = state.readNames(object == "TABLE" ? "a table name" : "a name") {
    if object == "INDEX" && $0.skipWord("ON") { table = $0.readName("a table name") }
  }
  guard let name = names.first else { return nil }
  let others = Array(names.dropFirst()), isCascade = state.skipRemovalOptions(), range = state.range(from: first)
  switch object {
  case "TABLE":
    var node = DropTableNode(ifExists: isOptional, name: name, range: range)
    (node.otherNames, node.isCascade) = (others, isCascade)
    return .dropTable(node)
  case "VIEW": return .dropView(DropViewNode(name: name, otherNames: others, ifExists: isOptional, isCascade: isCascade, range: range))
  case "INDEX":
    var node = DropIndexNode(name: name, otherNames: others, ifExists: isOptional, isCascade: isCascade, range: range)
    node.tableName = table
    return .dropIndex(node)
  default: return .dropSchema(DropSchemaNode(name: name, otherNames: others, ifExists: isOptional, isCascade: isCascade, range: range))
  }
}

func parseTruncateStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  _ = state.skipWord("TABLE")
  state.skipOnly()
  let names = state.readNames("a table name")
  guard let name = names.first else { return nil }
  _ = state.skipRemovalOptions()
  return .truncateTable(TruncateTableNode(tableName: name, otherTables: Array(names.dropFirst()), range: state.range(from: first)))
}

/// What can follow the names in `DROP` and `TRUNCATE`, with the number of words or groups behind each.
private let removalOptions = [
  "CASCADE": 0, "CONSTRAINTS": 0, "RESTRICT": 0, "PURGE": 0, "WITH": 1, "ALGORITHM": 1, "LOCK": 1, "RESTART": 1, "CONTINUE": 1,
  "DROP": 1, "REUSE": 1, "KEEP": 1, "ONLINE": 0, "INVALIDATE": 0, "CHECKPOINT": 1,
]

extension SqlParserState {
  /// Leaves out what can follow the names in `DROP` and `TRUNCATE`. True if `CASCADE` is one of it.
  mutating func skipRemovalOptions() -> Bool {
    var isCascade = false
    while let count = removalOptions[word], !isNextStatement {
      isCascade = isCascade || isWord("CASCADE")
      advance()
      _ = skip(.equals)
      if count > 0 { skipPart() }
    }
    return isCascade
  }

  /// Reads the kind of an index: `USING gin`. Nil if there is none.
  fileprivate mutating func readMethod() -> String? { skipWord("USING") ? readName()?.uppercased() : nil }

  /// Reads the name of a user or a role: `joe`, and in MySQL also `'joe'@'localhost'` and `CURRENT_USER()`.
  mutating func readUser(_ description: String = "a name") -> String? {
    guard let name = nameText, word.isEmpty || isName else { return readName(description) } // A parameter, or nothing
    advance()
    if currentKind == .leftParen { skipGroup() }
    if skip(.unknown("@")) { return "\(name)@\(readColumnName("a host") ?? "")" }
    guard case .namedParam = currentKind, currentToken.text.hasPrefix("@") else { return name }
    return name + advance().text
  }
}
