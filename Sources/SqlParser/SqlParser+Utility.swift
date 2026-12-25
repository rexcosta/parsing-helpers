import ParserCore

// MARK: - GRANT, REVOKE, DENY

func parseGrantStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position, (privileges, object) = parsePrivileges(&state)
  state.expectWord("TO")
  guard let user = state.readName() else { return nil }
  return .grant(GrantNode(privileges: privileges, onObject: object, toGrantee: user, range: state.range(from: first)))
}

func parseRevokeStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position, (privileges, object) = parsePrivileges(&state)
  state.expectWord("FROM")
  guard let user = state.readName() else { return nil }
  return .revoke(RevokeNode(privileges: privileges, onObject: object, fromGrantee: user, range: state.range(from: first)))
}

func parseDenyStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position, (privileges, object) = parsePrivileges(&state)
  state.expectWord("TO")
  guard let user = state.readName() else { return nil }
  return .deny(DenyNode(privileges: privileges, onObject: object, toGrantee: user, range: state.range(from: first)))
}

/// Reads `GRANT SELECT, INSERT ON a.b`, also with REVOKE and DENY.
private func parsePrivileges(_ state: inout SqlParserState) -> (privileges: [String], object: String?) {
  var privileges: [String] = []
  repeat {
    state.advance() // the first word, or a comma
    if state.word.isEmpty { state.reportMissing("a privilege") } else { privileges.append(state.word); state.advance() }
  } while state.currentKind == .comma
  return (privileges, state.skipWord("ON") ? state.readName() : nil)
}

// MARK: - Transactions

func parseBeginStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  skipTransactionWords(&state)
  return .beginTransaction(BeginTransactionNode(range: state.range(from: first)))
}

func parseCommitStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  skipTransactionWords(&state)
  return .commit(CommitNode(range: state.range(from: first)))
}

func parseRollbackStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  skipTransactionWords(&state)
  guard state.skipWord("TO") else { return .rollback(RollbackNode(toSavepoint: nil, range: state.range(from: first))) }
  _ = state.skipWord("SAVEPOINT")
  let name = state.readName()
  return .rollback(RollbackNode(toSavepoint: name, range: state.range(from: first)))
}

/// Reads `COMMIT TRANSACTION`, `BEGIN WORK` and so on. The last word means nothing.
private func skipTransactionWords(_ state: inout SqlParserState) {
  state.advance()
  _ = state.skipWord("TRANSACTION") || state.skipWord("WORK")
}

func parseSavepointStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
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

// MARK: - Utility

func parseExplainStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  let isAnalyze = state.skipWord("ANALYZE")
  state.depth += 1
  defer { state.depth -= 1 }
  guard let statement = parseStatement(&state).map(Box.init) else {
    state.reportMissing("a statement")
    return nil
  }
  return .explain(ExplainNode(isAnalyze: isAnalyze, statement: statement, range: state.range(from: first)))
}

func parseUseStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  return .use(UseNode(databaseName: name, range: state.range(from: first)))
}

func parseSetStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  _ = state.skip(.equals) || state.skipWord("TO")
  let value = parseSetting(&state)
  return .set(SetNode(variable: name, value: value, range: state.range(from: first)))
}

/// Reads the value of a setting. Elsewhere, `ON` is no name.
private func parseSetting(_ state: inout SqlParserState) -> SqlExpression {
  guard state.isWord("ON") else { return parseExpression(&state) }
  let token = state.advance()
  return .identifier(token.text, token.range)
}

/// Keeps the words as they are, for example `CREATE TABLE users`.
func parseShowStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  var words: [String] = []
  while !state.word.isEmpty {
    words.append(state.word)
    state.advance()
  }
  return .show(ShowNode(objectType: words.joined(separator: " "), range: state.range(from: first)))
}

func parseDescribeStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let table = state.readName("a table name") else { return nil }
  return .describe(DescribeNode(tableName: table, range: state.range(from: first)))
}

func parseVacuumStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  let table = state.isName ? state.readName() : nil
  return .vacuum(VacuumNode(tableName: table, range: state.range(from: first)))
}

func parsePragmaStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  var value: SqlExpression?
  if state.skip(.equals) {
    value = parseSetting(&state)
  } else if state.currentKind == .leftParen {
    let group = state.openGroup()
    value = parseSetting(&state)
    state.closeGroup(group)
  }
  return .pragma(PragmaNode(name: name, value: value, range: state.range(from: first)))
}
