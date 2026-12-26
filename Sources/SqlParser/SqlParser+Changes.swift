import ParserCore

// MARK: - INSERT, UPDATE, DELETE

func parseInsertStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  state.expectWord("INTO")
  guard let table = state.readName("a table name") else { return nil }
  let columns = state.currentKind == .leftParen && !state.isNestedQuery() ? state.readColumnNames() : nil
  let source: InsertSource
  if state.skipWord("VALUES") {
    source = .values(parseRows(&state))
  } else if state.isNestedQuery() {
    source = .select(parseSelect(&state))
  } else {
    state.reportMissing("'VALUES' or 'SELECT'")
    return nil
  }
  let returning = parseReturning(&state)
  return .insert(InsertNode(table: table, columns: columns, source: source, returning: returning, range: state.range(from: first)))
}

/// Reads `(1, 2), (3, 4)`. MySQL also has `ROW(1, 2)`.
func parseRows(_ state: inout SqlParserState) -> [[SqlExpression]] {
  var rows: [[SqlExpression]] = []
  repeat { rows.append(parseRow(&state)) } while state.skip(.comma)
  return rows
}

private func parseRow(_ state: inout SqlParserState) -> [SqlExpression] {
  _ = state.skipWord("ROW")
  let group = state.openGroup(), values = parseExpressionList(&state)
  state.closeGroup(group)
  return values
}

func parseUpdateStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let table = state.readName("a table name") else { return nil }
  let alias = state.readAlias()
  guard state.skipWord("SET") else {
    state.reportMissing("'SET'")
    return nil
  }
  let changes = parseSetClauses(&state)
  let condition = state.skipWord("WHERE") ? parseExpression(&state) : nil
  let returning = parseReturning(&state)
  return .update(UpdateNode(
    table: table, alias: alias, setClauses: changes, whereClause: condition, returning: returning, range: state.range(from: first)))
}

/// Reads `a = 1, t.b = 2`.
private func parseSetClauses(_ state: inout SqlParserState) -> [SetClause] {
  var clauses: [SetClause] = []
  repeat {
    let first = state.position, column = state.readName("a column name")
    state.expect(.equals, "=")
    let value = parseExpression(&state)
    clauses.append(SetClause(column: column ?? "", value: value, range: state.range(from: first, hasStart: column != nil)))
  } while state.skip(.comma)
  return clauses
}

func parseDeleteStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  state.expectWord("FROM")
  guard let table = state.readName("a table name") else { return nil }
  let alias = state.readAlias()
  let condition = state.skipWord("WHERE") ? parseExpression(&state) : nil
  let returning = parseReturning(&state)
  return .delete(DeleteNode(table: table, alias: alias, whereClause: condition, returning: returning, range: state.range(from: first)))
}

private func parseReturning(_ state: inout SqlParserState) -> ReturningClauseNode? {
  let first = state.position
  guard state.skipWord("RETURNING") else { return nil }
  var columns: [SqlExpression] = []
  repeat {
    columns.append(state.currentKind == .asterisk ? .star(state.advance().range) : parseExpression(&state))
  } while state.skip(.comma)
  return ReturningClauseNode(columns: columns, range: state.range(from: first))
}

func parseTruncateStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  _ = state.skipWord("TABLE")
  guard let table = state.readName("a table name") else { return nil }
  return .truncateTable(TruncateTableNode(tableName: table, range: state.range(from: first)))
}

// MARK: - CALL, EXECUTE

func parseCallStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  let arguments = state.currentKind == .leftParen ? parseArguments(&state) : []
  return .call(CallNode(procedureName: name, arguments: arguments, range: state.range(from: first)))
}

/// Reads `(1, a => 2)` or `()`.
private func parseArguments(_ state: inout SqlParserState) -> [SqlExpression] {
  let group = state.openGroup()
  var arguments: [SqlExpression] = []
  if state.currentKind != .rightParen {
    repeat { arguments.append(parseArgument(&state)) } while state.skip(.comma)
  }
  state.closeGroup(group)
  return arguments
}

func parseExecuteStatement(_ state: inout SqlParserState) -> SqlStatement? {
  if state.isWord("IMMEDIATE", at: 1) { return parseExecuteImmediate(&state) }
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  // SQL Server has no parentheses here: `EXEC name 1, 2`.
  let hasArguments = !state.isAtEnd && state.currentKind != .semicolon && !statementWords.contains(state.word)
  let arguments = state.currentKind == .leftParen ? parseArguments(&state) : hasArguments ? parseExpressionList(&state) : []
  return .call(CallNode(procedureName: name, arguments: arguments, range: state.range(from: first)))
}

private func parseExecuteImmediate(_ state: inout SqlParserState) -> SqlStatement {
  let first = state.position
  state.advance()
  state.advance()
  let sql = parseExpression(&state)
  let variables = state.skipWord("INTO") ? parseExpressionList(&state) : nil
  let arguments = state.skipWord("USING") ? parseExpressionList(&state) : nil
  return .executeImmediate(ExecuteImmediateNode(
    dynamicSql: sql, intoVariables: variables, usingArguments: arguments, range: state.range(from: first)))
}

// MARK: - MERGE

func parseMergeStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  _ = state.skipWord("INTO")
  guard let target = state.readName("a table name") else { return nil }
  _ = state.readAlias()
  state.expectWord("USING")
  let source = parseExpression(&state)
  _ = state.readAlias()
  state.expectWord("ON")
  let condition = parseExpression(&state)
  var clauses: [MergeClause] = []
  while let clause = parseMergeClause(&state) { clauses.append(clause) }
  return .merge(MergeNode(targetTable: target, sourceTable: source, onCondition: condition, clauses: clauses, range: state.range(from: first)))
}

/// Reads `WHEN MATCHED THEN …` or `WHEN NOT MATCHED THEN …`. Nil if there is none.
private func parseMergeClause(_ state: inout SqlParserState) -> MergeClause? {
  guard state.skipWord("WHEN") else { return nil }
  let isMatched = !state.skipWord("NOT")
  state.expectWord("MATCHED")
  state.expectWord("THEN")
  if isMatched {
    if state.skipWord("DELETE") { return .whenMatched(setClauses: []) }
    state.expectWord("UPDATE")
    state.expectWord("SET")
    return .whenMatched(setClauses: parseSetClauses(&state))
  }
  state.expectWord("INSERT")
  let columns = state.currentKind == .leftParen ? state.readColumnNames() : []
  state.expectWord("VALUES")
  return .whenNotMatched(columns: columns, values: parseRow(&state))
}
