import ParserCore

// MARK: - WITH (CTE) Parsing

func parseWithStatement(_ state: inout SqlParserState) -> SqlStatement {
  let withClause = parseWithClause(&state)

  // After WITH clause, we expect SELECT
  if state.isKeyword("SELECT") {
    var selectNode = parseSelectNode(&state)
    selectNode = SelectNode(
      withClause: withClause,
      isDistinct: selectNode.isDistinct,
      columns: selectNode.columns,
      from: selectNode.from,
      joins: selectNode.joins,
      whereClause: selectNode.whereClause,
      groupBy: selectNode.groupBy,
      having: selectNode.having,
      orderBy: selectNode.orderBy,
      limit: selectNode.limit,
      offset: selectNode.offset,
      setOperation: selectNode.setOperation?.value,
      range: SourceRange(start: withClause.range.start, end: selectNode.range.end)
    )
    return .select(selectNode)
  }

  return recoverToNextStatement(&state, message: "Expected SELECT after WITH clause")
}

private func parseWithClause(_ state: inout SqlParserState) -> WithClause {
  let startToken = state.advance() // consume WITH
  var isRecursive = false

  if state.isKeyword("RECURSIVE") {
    isRecursive = true
    state.advance()
  }

  var ctes: [CommonTableExpression] = []

  repeat {
    if let cte = parseCTE(&state) {
      ctes.append(cte)
    }
  } while consumeComma(&state)

  let endRange = ctes.last.map { $0.range } ?? startToken.range
  return WithClause(
    isRecursive: isRecursive,
    ctes: ctes,
    range: SourceRange(start: startToken.range.start, end: endRange.end)
  )
}

private func parseCTE(_ state: inout SqlParserState) -> CommonTableExpression? {
  guard let name = state.identifierText() else {
    state.diagnostics.append(Diagnostic.error(
      "Expected CTE name",
      at: state.currentToken.range,
      code: SqlDiagnosticCode.missingToken.rawValue
    ))
    return nil
  }
  let startRange = state.currentToken.range
  state.advance()

  // Optional column list
  var columns: [String]?
  if case .leftParen = state.currentKind {
    state.advance()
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

  // AS
  state.expect(keyword: "AS")

  // (SELECT ...)
  state.expectKind(.leftParen)
  let selectNode = parseSelectNode(&state)
  let endToken = state.currentToken
  state.expectKind(.rightParen)

  let range = SourceRange(start: startRange.start, end: endToken.range.end)
  return CommonTableExpression(name: name, columns: columns, query: selectNode, range: range)
}

// MARK: - SELECT Statement

func parseSelectStatement(_ state: inout SqlParserState) -> SqlStatement {
  let node = parseSelectNode(&state)
  return .select(node)
}

func parseSelectNode(_ state: inout SqlParserState) -> SelectNode {
  guard !state.isTooDeep() else { return overlyDeepSelect(&state) }
  let first = parseSingleSelect(&state)
  return isSetOperator(state) ? parseSetOperations(after: first, &state) : first
}

/// Reads a chain of set operations in a loop and links it up afterwards, so its length costs no stack.
private func parseSetOperations(after first: SelectNode, _ state: inout SqlParserState) -> SelectNode {
  let outerDepth = state.loopedDepth
  defer { state.loopedDepth = outerDepth }
  var selects = [first]
  var operators: [SetOperator] = []
  while isSetOperator(state) {
    guard state.loopedDepth < maxLoopedDepth else {
      _ = state.skipOverlyDeepNesting()
      break
    }
    state.loopedDepth += 1
    operators.append(parseSetOperator(&state))
    selects.append(parseSingleSelect(&state))
  }

  // Each SELECT holds the operation that follows it, so the chain is linked from its end.
  var node = selects.removeLast()
  while let op = operators.popLast() {
    let range = SourceRange(start: op.start, end: node.range.end)
    node = selects.removeLast().followed(by: SetOperation(kind: op.kind, all: op.all, right: node, range: range))
  }
  return node
}

private struct SetOperator {
  let kind: SetOperationKind
  let all: Bool
  let start: SourcePosition
}

private func isSetOperator(_ state: SqlParserState) -> Bool {
  state.isKeyword("UNION") || state.isKeyword("INTERSECT") || state.isKeyword("EXCEPT") || state.isKeyword("MINUS")
}

extension SelectNode {
  /// The same SELECT with `operation` after it, reaching to the end of that operation.
  func followed(by operation: SetOperation) -> SelectNode {
    SelectNode(
      withClause: withClause, isDistinct: isDistinct, columns: columns, from: from, joins: joins,
      whereClause: whereClause, groupBy: groupBy, having: having, orderBy: orderBy, limit: limit,
      offset: offset, setOperation: operation,
      range: SourceRange(start: range.start, end: operation.range.end)
    )
  }
}

/// Parses one SELECT up to, but not including, any set operation after it.
private func parseSingleSelect(_ state: inout SqlParserState) -> SelectNode {
  let startToken = state.advance() // consume SELECT
  var isDistinct = false

  // DISTINCT / ALL
  if state.isKeyword("DISTINCT") {
    isDistinct = true
    state.advance()
  } else if state.isKeyword("ALL") {
    state.advance()
  }

  // Columns
  let columns = parseSelectColumns(&state)

  // FROM
  var from: FromClause?
  var joins: [JoinClause] = []
  if state.isKeyword("FROM") {
    (from, joins) = parseFromClause(&state)
  }

  // WHERE
  var whereClause: SqlExpression?
  if state.isKeyword("WHERE") {
    state.advance()
    whereClause = parseExpression(&state)
  }

  // GROUP BY
  var groupBy: [SqlExpression]?
  if state.isKeyword("GROUP") {
    state.advance()
    state.expect(keyword: "BY")
    groupBy = parseExpressionList(&state)
  }

  // HAVING
  var having: SqlExpression?
  if state.isKeyword("HAVING") {
    state.advance()
    having = parseExpression(&state)
  }

  // ORDER BY
  var orderBy: [OrderByItem]?
  if state.isKeyword("ORDER") {
    state.advance()
    state.expect(keyword: "BY")
    orderBy = parseOrderByList(&state)
  }

  // LIMIT (not a keyword in ANSI, may come as identifier)
  var limit: SqlExpression?
  if state.isKeywordOrIdentifier("LIMIT") {
    state.advance()
    limit = parseExpression(&state)
  }

  // OFFSET (not a keyword in ANSI, may come as identifier)
  var offset: SqlExpression?
  if state.isKeywordOrIdentifier("OFFSET") {
    state.advance()
    offset = parseExpression(&state)
  }

  let endRange = determineEndRange(state: state, startRange: startToken.range,
                                   offset: offset, limit: limit,
                                   orderBy: orderBy, having: having, groupBy: groupBy,
                                   whereClause: whereClause, joins: joins, from: from, columns: columns)

  return SelectNode(
    isDistinct: isDistinct,
    columns: columns,
    from: from,
    joins: joins,
    whereClause: whereClause,
    groupBy: groupBy,
    having: having,
    orderBy: orderBy,
    limit: limit,
    offset: offset,
    range: SourceRange(start: startToken.range.start, end: endRange)
  )
}

private func determineEndRange(state: SqlParserState, startRange: SourceRange,
                               offset: SqlExpression?, limit: SqlExpression?,
                               orderBy: [OrderByItem]?, having: SqlExpression?, groupBy: [SqlExpression]?,
                               whereClause: SqlExpression?, joins: [JoinClause], from: FromClause?,
                               columns: [SelectColumn]) -> SourcePosition {
  // Use the previous token's end position
  if state.position > 0 {
    let prevToken = state.tokens[state.position - 1]
    return prevToken.range.end
  }
  return startRange.end
}

// MARK: - Select Columns

private func parseSelectColumns(_ state: inout SqlParserState) -> [SelectColumn] {
  var columns: [SelectColumn] = []

  repeat {
    let col = parseSelectColumn(&state)
    columns.append(col)
  } while consumeComma(&state)

  return columns
}

private func parseSelectColumn(_ state: inout SqlParserState) -> SelectColumn {
  // Check for *
  if case .asterisk = state.currentKind {
    let tok = state.advance()
    return .allColumns(tok.range)
  }

  // Check for table.* or table.column or identifier
  if let name = state.identifierText() {
    let nextToken = state.peek()
    if case .dot = nextToken.kind {
      // Could be table.* or table.column
      let tableToken = state.advance() // consume identifier
      state.advance() // consume dot

      if case .asterisk = state.currentKind {
        let starTok = state.advance()
        let range = SourceRange(start: tableToken.range.start, end: starTok.range.end)
        return .qualifiedAllColumns(name, range)
      }
      // table.column — parse rest as expression starting from qualified identifier
      let expr = parseQualifiedExpressionContinuation(&state, tableName: name, tableRange: tableToken.range)
      let alias = parseOptionalAlias(&state)
      return .expr(expr, alias: alias)
    }
  }

  // General expression
  let expr = parseExpression(&state)
  let alias = parseOptionalAlias(&state)
  return .expr(expr, alias: alias)
}

private func parseQualifiedExpressionContinuation(_ state: inout SqlParserState, tableName: String, tableRange: SourceRange) -> SqlExpression {
  guard let colName = state.identifierText() else {
    // Error: expected column name after table.
    state.diagnostics.append(Diagnostic.error(
      "Expected column name after '\(tableName).'",
      at: state.currentToken.range,
      code: SqlDiagnosticCode.missingToken.rawValue
    ))
    return .identifier(tableName, tableRange)
  }
  let colToken = state.advance()
  let range = SourceRange(start: tableRange.start, end: colToken.range.end)
  let baseExpr = SqlExpression.qualifiedIdentifier(tableName, colName, range)

  // Continue with any binary/postfix operators
  return parseExpressionContinuation(&state, left: baseExpr, minPrecedence: 0)
}

// MARK: - FROM Clause

private func parseFromClause(_ state: inout SqlParserState) -> (FromClause, [JoinClause]) {
  let fromToken = state.advance() // consume FROM
  let table = parseTableRef(&state)
  let fromEnd = tableRefEndRange(table)
  let fromClause = FromClause(table: table, range: SourceRange(start: fromToken.range.start, end: fromEnd))

  var joins: [JoinClause] = []
  while isJoinKeyword(state) {
    joins.append(parseJoinClause(&state))
  }

  return (fromClause, joins)
}

private func tableRefEndRange(_ ref: TableRef) -> SourcePosition {
  switch ref {
  case .named(_, _, let range): return range.end
  case .subquery(_, _, let range): return range.end
  }
}

private func parseTableRef(_ state: inout SqlParserState) -> TableRef {
  // Subquery: ( SELECT ... ) alias
  if case .leftParen = state.currentKind {
    // Check if this is a subquery
    let next = state.peek()
    if case .keyword(let kw) = next.kind, kw == "SELECT" {
      let startRange = state.currentToken.range
      state.advance() // consume (
      let selectNode = parseSelectNode(&state)
      state.expectKind(.rightParen)

      let alias: String
      if state.isKeyword("AS") {
        state.advance()
        alias = state.identifierText() ?? "subquery"
        state.advance()
      } else if state.isIdentifierOrKeyword(), !isClauseKeyword(state) {
        alias = state.identifierText() ?? "subquery"
        state.advance()
      } else {
        alias = "subquery"
      }

      let endPos = state.tokens[state.position - 1].range.end
      return .subquery(Box(.select(selectNode)), alias: alias, SourceRange(start: startRange.start, end: endPos))
    }
  }

  guard let name = state.identifierText() else {
    state.diagnostics.append(Diagnostic.error(
      "Expected table name",
      at: state.currentToken.range,
      code: SqlDiagnosticCode.missingToken.rawValue
    ))
    let range = state.currentToken.range
    return .named("", alias: nil, range)
  }

  let tok = state.advance()
  let alias = parseOptionalAlias(&state)
  let endPos = (alias != nil && state.position > 0) ? state.tokens[state.position - 1].range.end : tok.range.end
  return .named(name, alias: alias, SourceRange(start: tok.range.start, end: endPos))
}

// MARK: - JOIN

private func isJoinKeyword(_ state: SqlParserState) -> Bool {
  switch state.currentKind {
  case .keyword(let kw):
    return ["JOIN", "INNER", "LEFT", "RIGHT", "FULL", "CROSS", "NATURAL"].contains(kw)
  default:
    return false
  }
}

private func parseJoinClause(_ state: inout SqlParserState) -> JoinClause {
  let startRange = state.currentToken.range
  var joinType: JoinType = .inner

  // Parse join type keywords
  switch state.currentKind {
  case .keyword(let kw):
    switch kw {
    case "INNER":
      joinType = .inner
      state.advance()
      state.expect(keyword: "JOIN")
    case "LEFT":
      joinType = .left
      state.advance()
      if state.isKeyword("OUTER") { state.advance() }
      state.expect(keyword: "JOIN")
    case "RIGHT":
      joinType = .right
      state.advance()
      if state.isKeyword("OUTER") { state.advance() }
      state.expect(keyword: "JOIN")
    case "FULL":
      joinType = .full
      state.advance()
      if state.isKeyword("OUTER") { state.advance() }
      state.expect(keyword: "JOIN")
    case "CROSS":
      joinType = .cross
      state.advance()
      state.expect(keyword: "JOIN")
    case "NATURAL":
      joinType = .natural
      state.advance()
      state.expect(keyword: "JOIN")
    case "JOIN":
      joinType = .inner
      state.advance()
    default:
      state.advance()
    }
  default:
    state.advance()
  }

  let table = parseTableRef(&state)

  var condition: JoinCondition?
  if state.isKeyword("ON") {
    state.advance()
    let expr = parseExpression(&state)
    condition = .on(expr)
  } else if state.isKeyword("USING") {
    state.advance()
    state.expectKind(.leftParen)
    var cols: [String] = []
    repeat {
      if let colName = state.identifierText() {
        cols.append(colName)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    condition = .using(cols)
  }

  let endPos = state.position > 0 ? state.tokens[state.position - 1].range.end : startRange.end
  return JoinClause(
    joinType: joinType,
    table: table,
    condition: condition,
    range: SourceRange(start: startRange.start, end: endPos)
  )
}

// MARK: - ORDER BY

private func parseOrderByList(_ state: inout SqlParserState) -> [OrderByItem] {
  var items: [OrderByItem] = []
  repeat {
    let startRange = state.currentToken.range
    let expr = parseExpression(&state)
    var direction: SortDirection?
    if state.isKeyword("ASC") {
      direction = .asc
      state.advance()
    } else if state.isKeyword("DESC") {
      direction = .desc
      state.advance()
    }
    let endPos = state.position > 0 ? state.tokens[state.position - 1].range.end : startRange.end
    items.append(OrderByItem(expression: expr, direction: direction, range: SourceRange(start: startRange.start, end: endPos)))
  } while consumeComma(&state)
  return items
}

// MARK: - Set Operations

private func parseSetOperator(_ state: inout SqlParserState) -> SetOperator {
  let startRange = state.currentToken.range
  let kind: SetOperationKind
  switch state.currentKind {
  case .keyword(let kw):
    switch kw {
    case "UNION": kind = .union
    case "INTERSECT": kind = .intersect
    case "EXCEPT": kind = .except
    case "MINUS": kind = .minus
    default: kind = .union
    }
  default:
    kind = .union
  }
  state.advance()

  var all = false
  if state.isKeyword("ALL") {
    all = true
    state.advance()
  } else if state.isKeyword("DISTINCT") {
    state.advance()
  }

  return SetOperator(kind: kind, all: all, start: startRange.start)
}
