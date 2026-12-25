import ParserCore

// MARK: - INSERT Statement

func parseInsertStatement(_ state: inout SqlParserState) -> SqlStatement {
  let startToken = state.advance() // consume INSERT
  state.expect(keyword: "INTO")

  guard let tableName = state.identifierText() else {
    return recoverToNextStatement(&state, message: "Expected table name after INSERT INTO")
  }
  state.advance()

  // Optional column list
  var columns: [String]?
  if case .leftParen = state.currentKind {
    // Check if this is a column list (not VALUES with parens)
    // It's a column list if the next non-paren token is an identifier
    state.advance() // consume (
    var cols: [String] = []
    repeat {
      if let colName = state.identifierText() {
        cols.append(colName)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    columns = cols
  }

  // VALUES or SELECT
  let source: InsertSource
  if state.isKeyword("VALUES") {
    state.advance()
    var rows: [[SqlExpression]] = []
    repeat {
      state.expectKind(.leftParen)
      let row = parseExpressionList(&state)
      state.expectKind(.rightParen)
      rows.append(row)
    } while consumeComma(&state)
    source = .values(rows)
  } else if state.isKeyword("SELECT") {
    let selectNode = parseSelectNode(&state)
    source = .select(Box(selectNode))
  } else {
    return recoverToNextStatement(&state, message: "Expected VALUES or SELECT after INSERT INTO")
  }

  // RETURNING clause
  var returning: ReturningClauseNode?
  if state.isKeywordOrIdentifier("RETURNING") {
    returning = parseReturningClause(&state)
  }

  let endPos = state.tokens[state.position - 1].range.end
  let node = InsertNode(
    table: tableName,
    columns: columns,
    source: source,
    returning: returning,
    range: SourceRange(start: startToken.range.start, end: endPos)
  )
  return .insert(node)
}

// MARK: - UPDATE Statement

func parseUpdateStatement(_ state: inout SqlParserState) -> SqlStatement {
  let startToken = state.advance() // consume UPDATE

  guard let tableName = state.identifierText() else {
    return recoverToNextStatement(&state, message: "Expected table name after UPDATE")
  }
  state.advance()

  let alias = parseOptionalAlias(&state)

  state.expect(keyword: "SET")

  var setClauses: [SetClause] = []
  repeat {
    let clauseStart = state.currentToken.range
    guard let colName = state.identifierText() else {
      break
    }
    state.advance()
    state.expectKind(.equals)
    let value = parseExpression(&state)
    let clauseEnd = state.tokens[state.position - 1].range.end
    setClauses.append(SetClause(
      column: colName,
      value: value,
      range: SourceRange(start: clauseStart.start, end: clauseEnd)
    ))
  } while consumeComma(&state)

  var whereClause: SqlExpression?
  if state.isKeyword("WHERE") {
    state.advance()
    whereClause = parseExpression(&state)
  }

  // RETURNING clause
  var returning: ReturningClauseNode?
  if state.isKeywordOrIdentifier("RETURNING") {
    returning = parseReturningClause(&state)
  }

  let endPos = state.tokens[state.position - 1].range.end
  let node = UpdateNode(
    table: tableName,
    alias: alias,
    setClauses: setClauses,
    whereClause: whereClause,
    returning: returning,
    range: SourceRange(start: startToken.range.start, end: endPos)
  )
  return .update(node)
}

// MARK: - DELETE Statement

func parseDeleteStatement(_ state: inout SqlParserState) -> SqlStatement {
  let startToken = state.advance() // consume DELETE
  state.expect(keyword: "FROM")

  guard let tableName = state.identifierText() else {
    return recoverToNextStatement(&state, message: "Expected table name after DELETE FROM")
  }
  state.advance()

  let alias = parseOptionalAlias(&state)

  var whereClause: SqlExpression?
  if state.isKeyword("WHERE") {
    state.advance()
    whereClause = parseExpression(&state)
  }

  // RETURNING clause
  var returning: ReturningClauseNode?
  if state.isKeywordOrIdentifier("RETURNING") {
    returning = parseReturningClause(&state)
  }

  let endPos = state.tokens[state.position - 1].range.end
  let node = DeleteNode(
    table: tableName,
    alias: alias,
    whereClause: whereClause,
    returning: returning,
    range: SourceRange(start: startToken.range.start, end: endPos)
  )
  return .delete(node)
}

// MARK: - RETURNING Clause

private func parseReturningClause(_ state: inout SqlParserState) -> ReturningClauseNode {
  let retStart = state.currentToken.range.start
  state.advance() // consume RETURNING
  let exprs = parseExpressionList(&state)
  let retEnd = state.tokens[state.position - 1].range.end
  return ReturningClauseNode(columns: exprs, range: SourceRange(start: retStart, end: retEnd))
}

// MARK: - TRUNCATE Statement

func parseTruncateStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // TRUNCATE
  if state.isKeyword("TABLE") { state.advance() }
  let tableName = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .truncateTable(TruncateTableNode(tableName: tableName, range: SourceRange(start: start, end: end)))
}

// MARK: - CALL Statement

func parseCallStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // CALL
  let procName = readIdentifier(&state)
  var args: [SqlExpression] = []
  if case .leftParen = state.currentKind {
    state.advance()
    if case .rightParen = state.currentKind {
      state.advance()
    } else {
      args = parseExpressionList(&state)
      if case .rightParen = state.currentKind { state.advance() }
    }
  }
  let end = state.tokens[state.position - 1].range.end
  return .call(CallNode(procedureName: procName, arguments: args, range: SourceRange(start: start, end: end)))
}

// MARK: - EXECUTE Statement

func parseExecuteStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // EXEC or EXECUTE

  // EXECUTE IMMEDIATE 'sql'
  if state.isKeyword("IMMEDIATE") {
    state.advance()
    let dynamicSql = parseExpression(&state)
    var intoVars: [SqlExpression]?
    var usingArgs: [SqlExpression]?
    if state.isKeyword("INTO") {
      state.advance()
      intoVars = parseExpressionList(&state)
    }
    if state.isKeyword("USING") {
      state.advance()
      usingArgs = parseExpressionList(&state)
    }
    let end = state.tokens[state.position - 1].range.end
    return .executeImmediate(ExecuteImmediateNode(dynamicSql: dynamicSql, intoVariables: intoVars, usingArguments: usingArgs, range: SourceRange(start: start, end: end)))
  }

  // EXEC procedure_name [args] (SQL Server style)
  let procName = readIdentifier(&state)
  var args: [SqlExpression] = []
  // SQL Server EXEC doesn't use parentheses — args are comma-separated
  if !state.isAtEnd && state.currentKind != .semicolon {
    if case .leftParen = state.currentKind {
      state.advance()
      if case .rightParen = state.currentKind {
        state.advance()
      } else {
        args = parseExpressionList(&state)
        if case .rightParen = state.currentKind { state.advance() }
      }
    } else {
      // Bare arguments without parens
      while !state.isAtEnd && state.currentKind != .semicolon {
        if case .keyword(let kw) = state.currentKind, statementKeywords.contains(kw) { break }
        args.append(parseExpression(&state))
        if case .comma = state.currentKind { state.advance() } else { break }
      }
    }
  }
  let end = state.tokens[state.position - 1].range.end
  return .call(CallNode(procedureName: procName, arguments: args, range: SourceRange(start: start, end: end)))
}

// MARK: - MERGE Statement

func parseMergeStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // MERGE
  if state.isKeyword("INTO") { state.advance() }
  let targetTable = readIdentifier(&state)
  // Optional alias
  if state.isIdentifierOrKeyword() && !state.isKeyword("USING") {
    state.advance()
  }
  state.expect(keyword: "USING")
  let sourceTable = parseExpression(&state)
  // Optional alias for source
  if state.isIdentifierOrKeyword() && !state.isKeyword("ON") {
    state.advance()
  }
  state.expect(keyword: "ON")
  let onCondition = parseExpression(&state)

  var clauses: [MergeClause] = []
  while state.isKeyword("WHEN") {
    state.advance() // WHEN
    if state.isKeyword("MATCHED") {
      state.advance() // MATCHED
      if state.isKeyword("THEN") { state.advance() }
      if state.isKeyword("UPDATE") {
        state.advance()
        state.expect(keyword: "SET")
        var setClauses: [SetClause] = []
        repeat {
          let clauseStart = state.currentToken.range
          guard let colName = state.identifierText() else { break }
          state.advance()
          // Handle qualified column names (e.g., target.name)
          var fullColName = colName
          if case .dot = state.currentKind {
            state.advance() // consume dot
            if let qualName = state.identifierText() {
              fullColName = qualName
              state.advance()
            }
          }
          state.expectKind(.equals)
          let value = parseExpression(&state)
          let clauseEnd = state.tokens[state.position - 1].range.end
          setClauses.append(SetClause(column: fullColName, value: value, range: SourceRange(start: clauseStart.start, end: clauseEnd)))
        } while consumeComma(&state)
        clauses.append(.whenMatched(setClauses: setClauses))
      } else if state.isKeyword("DELETE") {
        state.advance()
        clauses.append(.whenMatched(setClauses: []))
      }
    } else if state.isKeyword("NOT") {
      state.advance() // NOT
      if state.isKeyword("MATCHED") { state.advance() }
      if state.isKeyword("THEN") { state.advance() }
      if state.isKeyword("INSERT") {
        state.advance()
        var columns: [String] = []
        if case .leftParen = state.currentKind {
          state.advance()
          repeat {
            if let colName = state.identifierText() {
              columns.append(colName)
              state.advance()
            }
          } while consumeComma(&state)
          if case .rightParen = state.currentKind { state.advance() }
        }
        state.expect(keyword: "VALUES")
        state.expectKind(.leftParen)
        let values = parseExpressionList(&state)
        if case .rightParen = state.currentKind { state.advance() }
        clauses.append(.whenNotMatched(columns: columns, values: values))
      }
    } else {
      break
    }
  }

  let end = state.tokens[state.position - 1].range.end
  return .merge(MergeNode(targetTable: targetTable, sourceTable: sourceTable, onCondition: onCondition, clauses: clauses, range: SourceRange(start: start, end: end)))
}
