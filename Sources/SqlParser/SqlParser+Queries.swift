import ParserCore

// MARK: - WITH

func parseWithStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position, clause = parseWithClause(&state)
  guard state.isWord("SELECT") else {
    state.reportMissing("'SELECT'")
    return nil
  }
  var node = parseSelect(&state)
  node.withClause = clause
  node.range = state.range(from: first)
  return .select(node)
}

private func parseWithClause(_ state: inout SqlParserState) -> WithClause {
  let first = state.position
  state.advance()
  let isRecursive = state.skipWord("RECURSIVE")
  var tables: [CommonTableExpression] = []
  repeat { tables.append(parseCommonTable(&state)) } while state.skip(.comma)
  return WithClause(isRecursive: isRecursive, ctes: tables, range: state.range(from: first))
}

/// Reads `name (columns) AS (SELECT …)`.
private func parseCommonTable(_ state: inout SqlParserState) -> CommonTableExpression {
  let first = state.position
  let name = state.isName ? state.readColumnName() : nil
  if name == nil { state.reportMissing("a name") }
  let columns = state.currentKind == .leftParen && !state.isWord("SELECT", at: 1) ? state.readColumnNames() : nil
  state.expectWord("AS")
  let group = state.openGroup(), query = parseSelect(&state)
  state.closeGroup(group)
  return CommonTableExpression(name: name ?? "", columns: columns, query: query, range: state.range(from: first))
}

// MARK: - SELECT

func parseSelectStatement(_ state: inout SqlParserState) -> SqlStatement? { .select(parseSelect(&state)) }

/// Reads a SELECT with the set operations behind it. The functions below fill the node in place, because it is large, and
/// each copy would be on the stack once per nesting level.
func parseSelect(_ state: inout SqlParserState) -> SelectNode {
  var node = SelectNode(columns: [], range: state.range(from: state.position))
  if state.isTooDeep() {
    node.range = state.skipOverlyDeepNesting()
  } else {
    parseSingleSelect(&state, into: &node)
    if setOperation(state) != nil { parseSetOperations(&state, behind: &node) }
  }
  return node
}

/// The same as a query that is a part of an expression or a table.
func parseQuery(_ state: inout SqlParserState) -> Box<SqlStatement> { Box(.select(parseSelect(&state))) }

private func setOperation(_ state: SqlParserState) -> SetOperationKind? { SetOperationKind(rawValue: state.word) }

/// How many levels there may be around a set operation. Freeing one takes about 400 bytes, more than `isTooDeep` reserves.
private let maxSetOperations = 1_000

/// Reads a chain of set operations in a loop and links it up afterwards, so its length costs no stack.
private func parseSetOperations(_ state: inout SqlParserState, behind node: inout SelectNode) {
  let outerDepth = state.depth
  defer { state.depth = outerDepth }
  var selects: [SelectNode] = [], operators: [(kind: SetOperationKind, isAll: Bool, start: SourcePosition)] = []
  while let kind = setOperation(state) {
    guard state.depth < maxSetOperations else {
      _ = state.skipOverlyDeepNesting()
      break
    }
    state.depth += 1
    let start = state.advance().range.start, isAll = state.skipWord("ALL")
    if !isAll { _ = state.skipWord("DISTINCT") }
    operators.append((kind, isAll, start))
    selects.append(node)
    node = SelectNode(columns: [], range: state.range(from: state.position))
    parseSingleSelect(&state, into: &node)
  }

  // Each SELECT holds the operation that follows it, so the chain is linked from its end.
  while let (kind, isAll, start) = operators.popLast() {
    let end = node.range.end, operation = SetOperation(kind: kind, all: isAll, right: node, range: SourceRange(start: start, end: end))
    node = selects.removeLast()
    node.setOperation = Box(operation)
    node.range = SourceRange(start: node.range.start, end: end)
  }
}

/// Reads one SELECT up to, but not including, any set operation behind it.
private func parseSingleSelect(_ state: inout SqlParserState, into node: inout SelectNode) {
  let first = state.position
  state.expectWord("SELECT")
  node.isDistinct = state.skipWord("DISTINCT")
  if !node.isDistinct { _ = state.skipWord("ALL") }
  repeat { node.columns.append(parseSelectColumn(&state)) } while state.skip(.comma)
  if state.isWord("FROM") { parseFromClause(&state, into: &node) }
  if state.skipWord("WHERE") { node.whereClause = parseExpression(&state) }
  if state.skipWord("GROUP") {
    state.expectWord("BY")
    node.groupBy = parseExpressionList(&state)
  }
  if state.skipWord("HAVING") { node.having = parseExpression(&state) }
  if state.isWord("WINDOW") && state.isWord("AS", at: 2) { node.windows = parseNamedWindows(&state) }
  if state.skipWord("ORDER") {
    state.expectWord("BY")
    node.orderBy = parseOrderByList(&state)
  }
  if state.skipWord("LIMIT") { node.limit = parseExpression(&state) }
  if state.skipWord("OFFSET") { node.offset = parseExpression(&state) }
  node.range = state.range(from: first)
}

private func parseSelectColumn(_ state: inout SqlParserState) -> SelectColumn {
  let expression = parseExpression(&state)
  switch expression {
  case .star(let range): return .allColumns(range)
  case .qualifiedStar(let table, let range): return .qualifiedAllColumns(table, range)
  default: return .expr(expression, alias: state.readAlias())
  }
}

func parseOrderByList(_ state: inout SqlParserState) -> [OrderByItem] {
  var items: [OrderByItem] = []
  repeat {
    let expression = parseExpression(&state)
    let direction: SortDirection? = state.skipWord("ASC") ? .asc : state.skipWord("DESC") ? .desc : nil
    let nulls = state.isWord("NULLS") ? SqlNullsOrder(rawValue: state.word(at: 1)) : nil
    if nulls != nil { state.advance(by: 2) }
    items.append(OrderByItem(expression: expression, direction: direction, nulls: nulls, range: state.range(with: expression)))
  } while state.skip(.comma)
  return items
}

// MARK: - FROM

private func parseFromClause(_ state: inout SqlParserState, into node: inout SelectNode) {
  let first = state.position
  state.advance()
  node.from = FromClause(table: parseTable(&state), range: state.range(from: first))
  while let join = parseJoin(&state) { node.joins.append(join) }
}

private func parseTable(_ state: inout SqlParserState) -> TableRef {
  if state.currentKind == .leftParen && state.isWord("SELECT", at: 1) { return parseDerivedTable(&state) }
  let first = state.position
  guard let name = state.readName("a table name") else { return .named("", alias: nil, state.range(from: first)) }
  let alias = state.readAlias()
  return .named(name, alias: alias, state.range(from: first))
}

/// Reads `(SELECT …) AS name`.
private func parseDerivedTable(_ state: inout SqlParserState) -> TableRef {
  let first = state.position, group = state.openGroup(), query = parseQuery(&state)
  state.closeGroup(group)
  let alias = state.readAlias()
  return .subquery(query, alias: alias ?? "subquery", state.range(from: first))
}

/// Reads `LEFT JOIN t ON …`. Nil if there is no join.
private func parseJoin(_ state: inout SqlParserState) -> JoinClause? {
  let first = state.position
  guard let type = parseJoinType(&state) else { return nil }
  let table = parseTable(&state)
  var condition: JoinCondition?
  if state.skipWord("ON") {
    condition = .on(parseExpression(&state))
  } else if state.skipWord("USING") {
    condition = .using(state.readColumnNames())
  }
  return JoinClause(joinType: type, table: table, condition: condition, range: state.range(from: first))
}

private func parseJoinType(_ state: inout SqlParserState) -> JoinType? {
  if state.skipWord("JOIN") { return .inner }
  guard let type = JoinType(rawValue: state.word) else { return nil }
  state.advance()
  if type == .left || type == .right || type == .full { _ = state.skipWord("OUTER") }
  state.expectWord("JOIN")
  return type
}
