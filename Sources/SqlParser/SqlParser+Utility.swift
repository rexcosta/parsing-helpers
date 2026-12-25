import ParserCore

// MARK: - GRANT Statement

func parseGrantStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // GRANT
  var privileges: [String] = []
  repeat {
    privileges.append(readIdentifier(&state))
  } while consumeComma(&state)
  var onObject: String?
  if state.isKeyword("ON") {
    state.advance()
    onObject = readIdentifier(&state)
  }
  state.expect(keyword: "TO")
  let grantee = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .grant(GrantNode(privileges: privileges, onObject: onObject, toGrantee: grantee, range: SourceRange(start: start, end: end)))
}

// MARK: - REVOKE Statement

func parseRevokeStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // REVOKE
  var privileges: [String] = []
  repeat {
    privileges.append(readIdentifier(&state))
  } while consumeComma(&state)
  var onObject: String?
  if state.isKeyword("ON") {
    state.advance()
    onObject = readIdentifier(&state)
  }
  state.expect(keyword: "FROM")
  let grantee = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .revoke(RevokeNode(privileges: privileges, onObject: onObject, fromGrantee: grantee, range: SourceRange(start: start, end: end)))
}

// MARK: - DENY Statement

func parseDenyStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // DENY
  var privileges: [String] = []
  repeat {
    privileges.append(readIdentifier(&state))
  } while consumeComma(&state)
  var onObject: String?
  if state.isKeyword("ON") {
    state.advance()
    onObject = readIdentifier(&state)
  }
  state.expect(keyword: "TO")
  let grantee = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .deny(DenyNode(privileges: privileges, onObject: onObject, toGrantee: grantee, range: SourceRange(start: start, end: end)))
}

// MARK: - BEGIN / START TRANSACTION

func parseBeginStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // BEGIN or START
  if state.isKeyword("TRANSACTION") { state.advance() }
  if state.isKeyword("WORK") { state.advance() }
  let end = state.tokens[state.position - 1].range.end
  return .beginTransaction(BeginTransactionNode(range: SourceRange(start: start, end: end)))
}

// MARK: - COMMIT

func parseCommitStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // COMMIT
  if state.isKeyword("TRANSACTION") { state.advance() }
  if state.isKeyword("WORK") { state.advance() }
  let end = state.tokens[state.position - 1].range.end
  return .commit(CommitNode(range: SourceRange(start: start, end: end)))
}

// MARK: - ROLLBACK

func parseRollbackStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // ROLLBACK
  if state.isKeyword("TRANSACTION") { state.advance() }
  if state.isKeyword("WORK") { state.advance() }
  var toSavepoint: String?
  if state.isKeyword("TO") {
    state.advance()
    if state.isKeyword("SAVEPOINT") { state.advance() }
    toSavepoint = readIdentifier(&state)
  }
  let end = state.tokens[state.position - 1].range.end
  return .rollback(RollbackNode(toSavepoint: toSavepoint, range: SourceRange(start: start, end: end)))
}

// MARK: - SAVEPOINT

func parseSavepointStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // SAVEPOINT
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .savepoint(SavepointNode(name: name, range: SourceRange(start: start, end: end)))
}

// MARK: - RELEASE SAVEPOINT

func parseReleaseSavepointStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // RELEASE
  if state.isKeyword("SAVEPOINT") { state.advance() }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .releaseSavepoint(ReleaseSavepointNode(name: name, range: SourceRange(start: start, end: end)))
}

// MARK: - EXPLAIN

func parseExplainStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // EXPLAIN
  var isAnalyze = false
  if state.isKeyword("ANALYZE") {
    isAnalyze = true
    state.advance()
  }
  let stmt = parseStatement(&state)
  let end = state.tokens[state.position - 1].range.end
  return .explain(ExplainNode(isAnalyze: isAnalyze, statement: Box(stmt), range: SourceRange(start: start, end: end)))
}

// MARK: - USE

func parseUseStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // USE
  let dbName = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .use(UseNode(databaseName: dbName, range: SourceRange(start: start, end: end)))
}

// MARK: - SET

func parseSetStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // SET
  let variable = readIdentifier(&state)
  // Optional = or TO
  if case .equals = state.currentKind { state.advance() }
  else if state.isKeyword("TO") { state.advance() }
  let value = parseExpression(&state)
  let end = state.tokens[state.position - 1].range.end
  return .set(SetNode(variable: variable, value: value, range: SourceRange(start: start, end: end)))
}

// MARK: - SHOW

func parseShowStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // SHOW
  // Collect the object type (e.g. "TABLES", "DATABASES", "CREATE TABLE t")
  var parts: [String] = []
  while !state.isAtEnd && state.currentKind != .semicolon {
    if let text = state.identifierText() {
      parts.append(text)
      state.advance()
    } else {
      break
    }
  }
  let objectType = parts.joined(separator: " ")
  let end = state.tokens[state.position - 1].range.end
  return .show(ShowNode(objectType: objectType, range: SourceRange(start: start, end: end)))
}

// MARK: - DESCRIBE

func parseDescribeStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // DESCRIBE or DESC
  let tableName = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .describe(DescribeNode(tableName: tableName, range: SourceRange(start: start, end: end)))
}

// MARK: - VACUUM

func parseVacuumStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // VACUUM
  var tableName: String?
  if state.isIdentifierOrKeyword() && state.currentKind != .semicolon {
    tableName = readIdentifier(&state)
  }
  let end = state.tokens[state.position - 1].range.end
  return .vacuum(VacuumNode(tableName: tableName, range: SourceRange(start: start, end: end)))
}

// MARK: - PRAGMA

func parsePragmaStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // PRAGMA
  let name = readIdentifier(&state)
  var value: SqlExpression?
  if case .equals = state.currentKind {
    state.advance()
    value = parseExpression(&state)
  } else if case .leftParen = state.currentKind {
    state.advance()
    value = parseExpression(&state)
    if case .rightParen = state.currentKind { state.advance() }
  }
  let end = state.tokens[state.position - 1].range.end
  return .pragma(PragmaNode(name: name, value: value, range: SourceRange(start: start, end: end)))
}
