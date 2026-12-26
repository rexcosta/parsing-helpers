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
  var end = parseSingleQuery(&state, into: &queries[0])
  if hasWith { queries[0].range = state.range(from: first) }
  while let next = readSetOperator(&state, behind: end) { // In a loop, so the length of a chain costs no stack
    operators.append(next)
    addQuery(state, to: &queries)
    end = parseSingleQuery(&state, into: &queries[operators.count])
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
      let length = groupLength(at: offset), next = offset + length
      return length > 0 && (wordsBehindQuery.contains(word(at: next)) || isLock(at: next)) && isNestedQuery(at: offset)
    }
  }

  /// Whether a query begins there, or in any number of parentheses.
  func isNestedQuery(at offset: Int = 0) -> Bool {
    var inner = offset
    while kind(at: inner) == .leftParen { inner += 1 }
    return ["SELECT", "WITH", "VALUES"].contains(word(at: inner)) && isQuery(at: inner)
  }
}

/// Words that go on with a query in parentheses, and never with an expression or a table. A lock does too.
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
/// - Parameter end: What `parseSingleQuery` says about the query before it.
private func readSetOperator(_ state: inout SqlParserState, behind end: String?) -> SetOperator? {
  guard let kind = SetOperationKind(rawValue: state.word) else { return nil }
  guard state.depth < maxSetOperations else {
    _ = state.skipOverlyDeepNesting()
    return nil
  }
  if let end { state.report("A query with \(end) needs parentheses before '\(state.word)'", .unexpectedToken) }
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
/// - Returns: What it has that belongs to the query as a whole, in the words of a message. Nil if there is nothing.
private func parseSingleQuery(_ state: inout SqlParserState, into node: inout SelectNode) -> String? {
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
  parseEnd(&state, into: &node, canLock: true)
  node.range = state.range(from: first, hasStart: hasStart)
  return node.locks != nil ? "a lock" : state.position > end ? "'ORDER BY' or a limit" : nil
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
///
/// - Parameter canLock: Whether it can lock rows, and is no change.
func parseEnd(_ state: inout SqlParserState, into node: inout SelectNode, canLock: Bool = false) {
  if state.skipWord("ORDER") {
    node.ordersSiblings = state.skipWord("SIBLINGS")
    state.expectWord("BY")
    node.orderBy = parseOrderByList(&state)
  }
  while parseLimit(&state, into: &node) || canLock && parseLock(&state, into: &node) {} // PostgreSQL has them in any order.
  if node.into.isEmpty && state.isWord("INTO") { // MySQL has it before or behind the locks.
    parseInto(&state, into: &node)
    while canLock && parseLock(&state, into: &node) {}
  }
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

// MARK: - Locks

extension SqlParserState {
  /// Whether `FOR UPDATE` or the like stands there, or `LOCK IN SHARE MODE` of MySQL. Otherwise, `LOCK` is a name.
  func isLock(at offset: Int = 0) -> Bool {
    switch word(at: offset) {
    case "FOR": ["KEY", "NO", "SHARE", "UPDATE"].contains(word(at: offset + 1))
    case "LOCK": isWord("IN", at: offset + 1) && isWord("SHARE", at: offset + 2) && isWord("MODE", at: offset + 3)
    default: false
    }
  }
}

/// Reads one of `FOR UPDATE OF a, b NOWAIT`, `FOR KEY SHARE SKIP LOCKED` and `LOCK IN SHARE MODE`. False if there is none.
private func parseLock(_ state: inout SqlParserState, into node: inout SelectNode) -> Bool {
  guard state.isLock() else { return skipLonelyFor(&state) }
  let first = state.position, isShareMode = state.isWord("LOCK")
  state.advance(by: isShareMode ? 4 : 1)
  let strength = isShareMode ? .share : readLockStrength(&state)
  let names = !isShareMode && state.skipWord("OF") ? readLockedNames(&state) : [], wait = parseLockWait(&state)
  while ["NOWAIT", "SKIP", "WAIT"].contains(state.word) {
    state.report("A lock has only one of 'NOWAIT', 'WAIT' and 'SKIP LOCKED'", .unexpectedToken)
    _ = parseLockWait(&state)
  }
  node.locks = node.locks ?? []
  node.locks?.append(SqlRowLock(strength: strength, names: names, wait: wait, range: state.range(from: first)))
  return true
}

/// Consumes a `FOR` with nothing behind it, with an error. False if there is none.
private func skipLonelyFor(_ state: inout SqlParserState) -> Bool {
  guard state.isWord("FOR") && (state.isStatementEnd(at: 1) || state.kind(at: 1) == .rightParen) else { return false }
  state.advance()
  let words = switch state.dialect {
  case .sqlServer: "'XML' or 'JSON'"
  case .oracle: "'UPDATE'"
  default: "'UPDATE' or 'SHARE'"
  }
  state.reportMissing(words)
  return true
}

/// Reads `UPDATE`, `NO KEY UPDATE`, `SHARE` or `KEY SHARE`.
private func readLockStrength(_ state: inout SqlParserState) -> SqlLockStrength {
  if state.skipWord("UPDATE") { return .update }
  if state.skipWord("SHARE") { return .share }
  let isShare = state.isWord("KEY") && !state.isWord("UPDATE", at: 1) // In `FOR KEY UPDATE`, the `NO` is missing.
  for word in isShare ? ["KEY", "SHARE"] : ["NO", "KEY", "UPDATE"] { state.expectWord(word) }
  return isShare ? .keyShare : .noKeyUpdate
}

/// Reads the names behind `OF`: tables, but columns in Oracle, and in the cursors of SQL Server.
private func readLockedNames(_ state: inout SqlParserState) -> [String] {
  let description = [.oracle, .sqlServer].contains(state.dialect) ? "a column name" : "a table name"
  var names: [String] = []
  repeat {
    if isBehindLockedNames(state) {
      state.reportMissing(description)
    } else if let name = state.readName(description) {
      names.append(name)
    }
  } while state.skip(.comma)
  return names
}

/// Whether something stands here that goes on behind the names, so that one is missing: `FOR UPDATE OF SKIP LOCKED`. Only Oracle
/// reserves `NOWAIT`.
private func isBehindLockedNames(_ state: SqlParserState) -> Bool {
  switch state.word {
  case "NOWAIT": state.dialect == .oracle
  case "SKIP": state.isWord("LOCKED", at: 1)
  case "WAIT": state.isInteger(at: 1)
  default: state.isLock()
  }
}

/// Reads `NOWAIT`, `SKIP LOCKED` or `WAIT 5 SECONDS`. Nil if there is none of them.
private func parseLockWait(_ state: inout SqlParserState) -> SqlLockWait? {
  if state.skipWord("NOWAIT") { return .noWait }
  if state.skipWord("SKIP") {
    state.expectWord("LOCKED")
    return .skipLocked
  }
  guard state.skipWord("WAIT") else { return nil }
  let time = parseOperand(&state), hasUnit = ["SECONDS", "MILLISECONDS", "MICROSECONDS"].contains(state.word)
  return .wait(time, unit: hasUnit ? state.advance().word : nil)
}

/// Reads `FOR XML PATH('a'), TYPE` or `FOR JSON AUTO`. The result has all but the `FOR`.
private func readFormat(_ state: inout SqlParserState) -> String {
  state.advance()
  var length = 1
  while state.kind(at: length) == .comma || state.isAlias(at: length) || state.groupLength(at: length) > 0 { length += max(state.groupLength(at: length), 1) }
  return state.readType(length: length)
}
