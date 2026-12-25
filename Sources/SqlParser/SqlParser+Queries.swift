import ParserCore

func parseSelectStatement(_ state: inout SqlParserState) -> SqlStatement? { statement(of: parseSelect(&state)) }

/// The same as a query that is a part of an expression or a table.
func parseQuery(_ state: inout SqlParserState) -> Box<SqlStatement> { Box(statement(of: parseSelect(&state))) }

/// Reads a query with the `WITH` before it and the set operations behind it.
///
/// The queries are in an array while they are read, and the result is in a box: a node is large, and in a variable it would be on
/// the stack once per nesting level. For the same reason, the functions below fill it in place, and those that copy one are not
/// on the stack while a query is read.
func parseSelect(_ state: inout SqlParserState) -> Box<SelectNode> {
  let first = state.position, hasWith = state.isWord("WITH"), outerDepth = state.depth
  var queries: [SelectNode] = [], operators: [SetOperator] = []
  addQuery(state, to: &queries)
  if state.isTooDeep() {
    queries[0].range = state.skipOverlyDeepNesting()
    return link(queries, operators)
  }
  if hasWith { queries[0].withClause = parseWithClause(&state) }
  var hasEnd = parseSingleQuery(&state, into: &queries[0])
  if hasWith { queries[0].range = state.range(from: first) }
  while let next = readSetOperator(&state, hasEnd) { // In a loop, so the length of a chain costs no stack
    operators.append(next)
    addQuery(state, to: &queries)
    hasEnd = parseSingleQuery(&state, into: &queries[operators.count])
  }
  state.depth = outerDepth
  state.height += operators.count * 3 / 2
  return link(queries, operators)
}

private func addQuery(_ state: SqlParserState, to queries: inout [SelectNode]) {
  queries.append(SelectNode(columns: [], range: state.range(from: state.position)))
}

@inline(never) // or the copy is in the stack frame of the caller
private func statement(of query: Box<SelectNode>) -> SqlStatement { .select(query.value) }

extension SqlParserState {
  /// Whether a query begins `offset` places on, and not an expression as in `(SELECT 1) + 1`.
  func isQuery(at offset: Int = 0) -> Bool {
    switch word(at: offset) {
    case "SELECT": return true
    case "WITH": // It is a name if no other one follows: `f(with)`.
      if case .stringLiteral = kind(at: offset + 1) { return true }
      return isName(at: offset + 1)
    case "VALUES": return dialect == .mysql ? isWord("ROW", at: offset + 1) : kind(at: offset + 1) == .leftParen // In MySQL a function too
    default:
      let length = groupLength(at: offset)
      return length > 0 && wordsBehindQuery.contains(word(at: offset + length)) && isNestedQuery(at: offset)
    }
  }

  /// Whether a query begins there, or in any number of parentheses.
  func isNestedQuery(at offset: Int = 0) -> Bool {
    var inner = offset
    while kind(at: inner) == .leftParen { inner += 1 }
    return ["SELECT", "WITH", "VALUES"].contains(word(at: inner)) && isQuery(at: inner)
  }
}

/// Words that go on with a query in parentheses, and never with an expression or a table.
private let wordsBehindQuery: Set = ["UNION", "INTERSECT", "EXCEPT", "MINUS", "ORDER", "LIMIT", "OFFSET", "FETCH"]

// MARK: - WITH

func parseWithClause(_ state: inout SqlParserState) -> WithClause {
  let first = state.position
  state.advance()
  let isRecursive = state.isName(at: 1) && state.skipWord("RECURSIVE") // It can be the name of the table too.
  var tables: [CommonTableExpression] = []
  repeat { tables.append(parseCommonTable(&state)) } while state.skip(.comma)
  return WithClause(isRecursive: isRecursive, ctes: tables, range: state.range(from: first))
}

/// Reads `name (columns) AS (SELECT …)`. In PostgreSQL, a change that returns something can stand in the place of the query.
private func parseCommonTable(_ state: inout SqlParserState) -> CommonTableExpression {
  let first = state.position, name = state.readName()
  let columns = state.currentKind == .leftParen && !state.isQuery(at: 1) ? state.readColumnNames() : nil
  state.expectWord("AS")
  if state.skipWord("NOT") { state.expectWord("MATERIALIZED") } else { _ = state.skipWord("MATERIALIZED") }
  let group = state.openGroup()
  let query = (state.isChange ? parseStatement(&state) : parseSelectStatement(&state)) ?? .empty(state.range(from: state.position))
  state.closeGroup(group)
  return CommonTableExpression(name: name ?? "", columns: columns, query: query, range: state.range(from: first, hasStart: name != nil))
}

// MARK: - Set operations

private struct SetOperator {
  let kind: SetOperationKind
  let isAll: Bool
  let start: SourcePosition
}

/// How many levels there may be around a set operation. Freeing one takes about 400 bytes, as much as one and a half levels of
/// an expression.
private let maxSetOperations = 1_000

/// Reads `UNION ALL` and the like. Nil if there is none.
///
/// - Parameter hasEnd: Whether an order or a limit stands before it.
private func readSetOperator(_ state: inout SqlParserState, _ hasEnd: Bool) -> SetOperator? {
  guard let kind = SetOperationKind(rawValue: state.word) else { return nil }
  guard state.depth < maxSetOperations else {
    _ = state.skipOverlyDeepNesting()
    return nil
  }
  if hasEnd { state.report("A query with 'ORDER BY' or a limit needs parentheses before '\(state.word)'", .unexpectedToken) }
  state.depth += 1
  let start = state.advance().range.start, isAll = state.skipWord("ALL")
  if !isAll { _ = state.skipWord("DISTINCT") }
  return SetOperator(kind: kind, isAll: isAll, start: start)
}

/// Makes one node of a chain. Each query holds the operation behind it, so this begins at the end.
private func link(_ queries: [SelectNode], _ operators: [SetOperator]) -> Box<SelectNode> {
  var node = queries[operators.count]
  for (query, next) in zip(queries, operators).reversed() {
    let end = node.range.end, operation = SetOperation(kind: next.kind, all: next.isAll, right: node, range: SourceRange(start: next.start, end: end))
    node = query
    node.setOperation = Box(operation)
    node.range = SourceRange(start: query.range.start, end: end)
  }
  return Box(node)
}

/// Reads one query up to, but not including, any set operation behind it.
///
/// - Returns: Whether it has an order, a limit or something else that belongs to the query as a whole.
private func parseSingleQuery(_ state: inout SqlParserState, into node: inout SelectNode) -> Bool {
  let first = state.position
  var hasStart = true
  if state.currentKind == .leftParen {
    parseNestedQuery(&state, into: &node)
  } else if state.skipWord("VALUES") {
    node.values = parseRows(&state)
  } else {
    hasStart = state.isWord("SELECT")
    parseClauses(&state, into: &node)
  }
  let end = state.position
  parseEnd(&state, into: &node)
  node.range = state.range(from: first, hasStart: hasStart)
  return state.position > end
}

private func parseNestedQuery(_ state: inout SqlParserState, into node: inout SelectNode) {
  let group = state.openGroup()
  node.nested = parseSelect(&state)
  state.closeGroup(group)
}

// MARK: - SELECT

private func parseClauses(_ state: inout SqlParserState, into node: inout SelectNode) {
  state.expectWord("SELECT")
  while parseOption(&state, into: &node) {}
  if state.dialect != .postgresql || !state.isWord("FROM") { // `EXISTS (SELECT FROM t)`
    repeat { node.columns.append(parseSelectColumn(&state)) } while state.skip(.comma)
  }
  if state.isWord("INTO") { parseInto(&state, into: &node) }
  if state.isWord("FROM") { parseFromClause(&state, into: &node) }
  if state.skipWord("WHERE") { node.whereClause = parseExpression(&state) }
  if state.isStart || state.isWord("CONNECT") { node.hierarchy = parseHierarchy(&state) }
  if state.skipWord("GROUP") {
    state.expectWord("BY")
    node.groupBy = parseExpressionList(&state)
  }
  if state.skipWord("HAVING") { node.having = parseExpression(&state) }
  if state.isWindowClause() { node.windows = parseNamedWindows(&state) }
}

/// Words behind `SELECT` that tell MySQL how to run the query. They are not in the tree.
private let hints: Set = [
  "HIGH_PRIORITY", "STRAIGHT_JOIN", "SQL_SMALL_RESULT", "SQL_BIG_RESULT", "SQL_BUFFER_RESULT", "SQL_CACHE", "SQL_NO_CACHE", "SQL_CALC_FOUND_ROWS",
]

/// Reads a word that stands between `SELECT` and the columns. False if there is none.
private func parseOption(_ state: inout SqlParserState, into node: inout SelectNode) -> Bool {
  // Otherwise it is the name of a column.
  let isOption = state.isOperand(at: 1) || state.kind(at: 1) == .asterisk
    || ["ALL", "DISTINCT", "DISTINCTROW", "STRAIGHT_JOIN"].contains(state.word(at: 1))
  switch state.word {
  case "DISTINCT", "DISTINCTROW": // The second one is of MySQL.
    state.advance()
    node.isDistinct = true
    if state.skipWord("ON") { node.distinctOn = parseRows(&state).first ?? [] }
  case "UNIQUE" where isOption: // Oracle
    state.advance()
    node.isDistinct = true
  case "ALL": state.advance()
  case "TOP" where state.isTop:
    (node.limit, node.isLimitPercent) = parseTop(&state)
    node.isLimitWithTies = state.skipTies()
  case let word where isOption && hints.contains(word) && [.mysql, .ansi].contains(state.dialect): state.advance()
  default: return false
  }
  return true
}

private func parseSelectColumn(_ state: inout SqlParserState) -> SelectColumn {
  if state.currentKind == .asterisk { return .allColumns(state.advance().range) }
  if let alias = readAliasBeforeColumn(&state) { return .expr(parseExpression(&state), alias: alias) }
  let expression = parseExpression(&state)
  if case .qualifiedStar(let table, let range) = expression { return .qualifiedAllColumns(table, range) }
  return .expr(expression, alias: state.readAlias())
}

/// Reads `Total =` in `SELECT Total = SUM(a)`, which is the same as `SUM(a) AS Total` in SQL Server. Nil if it does not stand here.
private func readAliasBeforeColumn(_ state: inout SqlParserState) -> String? {
  guard state.dialect == .sqlServer, state.kind(at: 1) == .equals, state.isAlias() else { return nil }
  let alias = state.readColumnName()
  state.advance()
  return alias
}

/// Reads `INTO a`, or `INTO @a, @b`.
private func parseInto(_ state: inout SqlParserState, into node: inout SelectNode) {
  state.advance()
  if ["TEMP", "TEMPORARY", "UNLOGGED"].contains(state.word) && state.isName(at: 1) { state.advance() } // PostgreSQL
  _ = state.skipWord("TABLE")
  node.into = parseExpressionList(&state)
}

private extension SqlParserState {
  /// Whether `START WITH` stands here. Behind a query, `START` can also begin the next statement.
  var isStart: Bool { isWord("START") && isWord("WITH", at: 1) }
}

/// Reads `START WITH … CONNECT BY …`. The two parts can stand in any order.
private func parseHierarchy(_ state: inout SqlParserState) -> SqlHierarchy {
  let first = state.position
  var start = parseStart(&state)
  state.expectWord("CONNECT")
  state.expectWord("BY")
  let isNoCycle = state.isWord("NOCYCLE") && state.isOperand(at: 1)
  if isNoCycle { state.advance() }
  let condition = parseExpression(&state)
  if start == nil { start = parseStart(&state) }
  return SqlHierarchy(start: start, condition: condition, isNoCycle: isNoCycle, range: state.range(from: first))
}

private func parseStart(_ state: inout SqlParserState) -> SqlExpression? {
  guard state.isStart else { return nil }
  state.advance(by: 2)
  return parseExpression(&state)
}

// MARK: - Order and limit

/// Reads what stands behind a query and belongs to it as a whole.
func parseEnd(_ state: inout SqlParserState, into node: inout SelectNode) {
  if state.skipWord("ORDER") {
    node.ordersSiblings = state.skipWord("SIBLINGS")
    state.expectWord("BY")
    node.orderBy = parseOrderByList(&state)
  }
  while parseLimit(&state, into: &node) {}
  if node.into.isEmpty && state.isWord("INTO") { parseInto(&state, into: &node) } // MySQL
  if state.isWord("FOR") && (state.isWord("XML", at: 1) || state.isWord("JSON", at: 1)) { node.format = readFormat(&state) }
  state.skipQueryHints()
}

func parseOrderByList(_ state: inout SqlParserState) -> [OrderByItem] {
  var items: [OrderByItem] = []
  repeat {
    let expression = parseExpression(&state)
    items.append(parseOrder(&state, of: expression))
  } while state.skip(.comma)
  return items
}

/// Reads the `DESC NULLS LAST` behind `expression`, if it is there.
func parseOrder(_ state: inout SqlParserState, of expression: SqlExpression) -> OrderByItem {
  let direction: SortDirection? = state.skipWord("ASC") ? .asc : state.skipWord("DESC") ? .desc : nil
  let nulls = state.isWord("NULLS") ? SqlNullsOrder(rawValue: state.word(at: 1)) : nil
  if nulls != nil { state.advance(by: 2) }
  return OrderByItem(expression: expression, direction: direction, nulls: nulls, range: state.range(with: expression))
}

/// Reads one of `LIMIT 10`, `LIMIT 5, 10`, `OFFSET 5 ROWS` and `FETCH FIRST 10 ROWS ONLY`. False if there is none.
private func parseLimit(_ state: inout SqlParserState, into node: inout SelectNode) -> Bool {
  switch state.word {
  case "LIMIT" where node.limit == nil:
    state.advance()
    if state.skipWord("ALL") { return true } // No limit, in PostgreSQL
    node.limit = parseExpression(&state)
    if state.skip(.comma) { // The number before the comma is the offset.
      node.offset = node.limit
      node.limit = parseExpression(&state)
    }
  case "OFFSET" where node.offset == nil:
    state.advance()
    node.offset = parseExpression(&state)
    _ = state.skipWord("ROWS") || state.skipWord("ROW")
  case "FETCH" where node.limit == nil && (state.isWord("FIRST", at: 1) || state.isWord("NEXT", at: 1)):
    if state.isTransact && state.isWord("FROM", at: 2) { return false } // the next statement: `FETCH NEXT FROM a`
    parseFetch(&state, into: &node)
  default: return false
  }
  return true
}

private func parseFetch(_ state: inout SqlParserState, into node: inout SelectNode) {
  if state.dialect == .sqlServer && node.offset == nil { state.report("'FETCH' needs an 'OFFSET' before it", .missingToken) }
  state.advance(by: 2)
  let hasNumber = !state.isWord("ROW") && !state.isWord("ROWS")
  node.limit = hasNumber ? parseExpression(&state) : .integerLiteral("1", state.range(from: state.position))
  node.isLimitPercent = state.skipWord("PERCENT")
  if !state.skipWord("ROWS") && !state.skipWord("ROW") { state.reportMissing("'ROWS'") }
  node.isLimitWithTies = state.skipTies()
  if !node.isLimitWithTies { state.expectWord("ONLY") }
}

/// Reads `TOP 10 PERCENT`.
func parseTop(_ state: inout SqlParserState) -> (SqlExpression, isPercent: Bool) {
  state.advance()
  let limit = parseOperand(&state) // and not `10 * a` in `TOP 10 *`
  return (limit, state.skipWord("PERCENT"))
}

extension SqlParserState {
  /// Whether `TOP 10` stands here, and `TOP` is no name. `TOP (10)` can also be a function, but not in SQL Server.
  var isTop: Bool {
    switch kind(at: 1) {
    case _ where !isWord("TOP"): false
    case .integerLiteral, .decimalLiteral: true
    case .leftParen, .namedParam: dialect == .sqlServer
    default: false
    }
  }

  fileprivate mutating func skipTies() -> Bool {
    guard skipWord("WITH") else { return false }
    expectWord("TIES")
    return true
  }

  /// Leaves out `OPTION (MAXDOP 1)`: hints to the optimizer in SQL Server.
  mutating func skipQueryHints() {
    if skipWord("OPTION") { skipGroup() }
  }
}

/// Reads `FOR XML PATH('a'), TYPE` or `FOR JSON AUTO`. The result has all but the `FOR`.
private func readFormat(_ state: inout SqlParserState) -> String {
  state.advance()
  var length = 1
  while state.kind(at: length) == .comma || state.isAlias(at: length) || state.groupLength(at: length) > 0 { length += max(state.groupLength(at: length), 1) }
  return state.readType(length: length)
}
