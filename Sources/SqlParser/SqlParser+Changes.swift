import ParserCore

// MARK: - INSERT

/// Reads `INSERT INTO a …`, and `REPLACE INTO a …` of MySQL and SQLite.
func parseInsertStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  var node = InsertNode(table: "", columns: nil, source: .defaultValues, range: state.range(from: first))
  if state.isWord("REPLACE") { node.orAction = .replace }
  state.advance()
  node.orAction = parseOrAction(&state) ?? node.orAction
  if state.isTop { (node.limit, node.isLimitPercent) = parseTop(&state) }
  if !state.skipWord("INTO") && state.dialect != .mysql && state.dialect != .sqlServer { state.reportMissing("'INTO'") }
  guard let table = readTable(&state) else { return nil }
  node.table = table
  state.skipTableHints()
  if state.isWord("AS") || state.dialect == .oracle { node.alias = state.readAlias() }
  if state.dialect == .mysql && state.currentKind == .leftParen && state.kind(at: 1) == .rightParen {
    state.advance(by: 2)
    node.columns = []
  } else if state.currentKind == .leftParen && !state.isNestedQuery() {
    node.columns = state.readColumnNames(readListedColumn)
  }
  node.returning = parseReturning(&state) // `OUTPUT` of SQL Server stands here.
  guard parseSource(&state, into: &node) else { return nil }
  while let conflict = parseConflictClause(&state) { node.conflicts.append(conflict) }
  node.returning = node.returning ?? parseReturning(&state)
  node.range = state.range(from: first)
  return .insert(node)
}

/// Reads what the new rows are. False if there is nothing, which is reported.
private func parseSource(_ state: inout SqlParserState, into node: inout InsertNode) -> Bool {
  if let source = parseValues(&state) {
    node.source = source
  } else if node.columns == nil && state.skipWord("SET") { // MySQL
    let clauses = parseSetClauses(&state)
    node.columns = clauses.map(\.column)
    node.source = .values([clauses.map(\.value)])
  } else if state.isWord("EXEC") || state.isWord("EXECUTE") {
    guard let call = parseExecuteStatement(&state) else { return false }
    node.source = .execute(call)
  } else if state.isNestedQuery() {
    node.source = .select(parseSelect(&state))
  } else {
    state.reportMissing("'VALUES' or 'SELECT'")
    return false
  }
  if state.skipWord("AS") {
    node.rowAlias = state.readColumnName("a name")
    if state.currentKind == .leftParen { node.rowColumns = state.readColumnNames() }
  }
  return true
}

/// Reads `VALUES (1), (2)` or `DEFAULT VALUES`. Nil if there is none of them.
private func parseValues(_ state: inout SqlParserState) -> InsertSource? {
  if state.skipWord("OVERRIDING") { // PostgreSQL
    _ = state.skipWord("SYSTEM") || state.skipWord("USER")
    state.expectWord("VALUE")
  }
  if state.isWord("DEFAULT") && state.isWord("VALUES", at: 1) {
    state.advance(by: 2)
    return .defaultValues
  }
  guard state.skipWord("VALUES") || state.dialect == .mysql && state.skipWord("VALUE") else { return nil }
  return .values(parseRows(&state))
}

/// Reads `(1, 2), (3, 4)`. MySQL also has `ROW(1, 2)`.
func parseRows(_ state: inout SqlParserState) -> [[SqlExpression]] {
  var rows: [[SqlExpression]] = []
  repeat { rows.append(parseRow(&state)) } while state.skip(.comma)
  return rows
}

private func parseRow(_ state: inout SqlParserState) -> [SqlExpression] {
  _ = state.skipWord("ROW")
  let group = state.openGroup(), isEmpty = state.dialect == .mysql && state.currentKind == .rightParen
  let values = isEmpty ? [] : parseExpressionList(&state)
  state.closeGroup(group)
  return values
}

/// Reads `ON CONFLICT (a) DO …`, or `ON DUPLICATE KEY UPDATE …` of MySQL. Nil if there is none.
private func parseConflictClause(_ state: inout SqlParserState) -> SqlConflictClause? {
  guard state.isWord("ON"), state.isWord("CONFLICT", at: 1) || state.isWord("DUPLICATE", at: 1) else { return nil }
  let first = state.position, isDuplicate = state.isWord("DUPLICATE", at: 1)
  state.advance(by: 2)
  var clause = SqlConflictClause(range: state.range(from: first))
  if isDuplicate {
    state.expectWord("KEY")
    state.expectWord("UPDATE")
    clause.setClauses = parseSetClauses(&state)
  } else {
    parseTarget(&state, into: &clause)
    state.expectWord("DO")
    if state.skipWord("UPDATE") {
      state.expectWord("SET")
      clause.setClauses = parseSetClauses(&state)
      if state.skipWord("WHERE") { clause.whereClause = parseExpression(&state) }
    } else if !state.skipWord("NOTHING") {
      state.reportMissing("'NOTHING' or 'UPDATE'")
    }
  }
  clause.range = state.range(from: first)
  return clause
}

/// Reads `(a, b) WHERE c` or `ON CONSTRAINT a`.
private func parseTarget(_ state: inout SqlParserState, into clause: inout SqlConflictClause) {
  if state.skipWord("ON") {
    state.expectWord("CONSTRAINT")
    clause.constraint = state.readColumnName("a name")
  } else if state.currentKind == .leftParen {
    let group = state.openGroup()
    clause.target = parseOrderByList(&state)
    state.closeGroup(group)
    if state.skipWord("WHERE") { clause.targetCondition = parseExpression(&state) }
  }
}

// MARK: - UPDATE, DELETE

func parseUpdateStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  if state.isTransact && state.isWord("STATISTICS", at: 1) && !state.isWord("AS", at: 2) && !state.isSetClause(at: 2) && !state.isSetClause(at: 3) {
    return parseRawStatement(&state)
  }
  state.advance()
  var node = UpdateNode(table: "", setClauses: [], range: state.range(from: first)), rows = SelectNode(columns: [], range: node.range)
  node.orAction = parseOrAction(&state)
  if state.isTop { (rows.limit, rows.isLimitPercent) = parseTop(&state) }
  guard let table = parseTarget(&state) else { return nil }
  (node.table, node.alias) = table
  rows.joins = parseJoins(&state) // MySQL
  guard state.skipWord("SET") else {
    state.reportMissing("'SET'")
    return nil
  }
  node.setClauses = parseSetClauses(&state)
  node.returning = parseRest(&state, into: &rows)
  (node.from, node.joins, node.whereClause, node.orderBy) = (rows.from, rows.joins, rows.whereClause, rows.orderBy)
  (node.limit, node.isLimitPercent, node.offset) = (rows.limit, rows.isLimitPercent, rows.offset)
  node.range = state.range(from: first)
  return .update(node)
}

func parseDeleteStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  var node = DeleteNode(table: "", range: state.range(from: first)), rows = SelectNode(columns: [], range: node.range)
  node.orAction = parseOrAction(&state)
  if state.isTop { (rows.limit, rows.isLimitPercent) = parseTop(&state) }
  let hasFrom = state.skipWord("FROM") || hasFromBehindTables(state)
  if !hasFrom { state.reportMissing("'FROM'") }
  guard let table = parseTarget(&state) else { return nil }
  (node.table, node.alias) = table
  while state.skip(.comma) { node.otherTables.append(state.readName("a table name") ?? "") }
  if hasFrom && !node.otherTables.isEmpty && !state.isWord("FROM") && !state.isWord("USING") { state.reportMissing("'USING'") }
  node.returning = parseRest(&state, into: &rows)
  (node.from, node.joins, node.whereClause, node.orderBy) = (rows.from, rows.joins, rows.whereClause, rows.orderBy)
  (node.limit, node.isLimitPercent, node.offset) = (rows.limit, rows.isLimitPercent, rows.offset)
  node.range = state.range(from: first)
  return .delete(node)
}

/// Whether the tables of a DELETE need no `FROM` before them: as in `DELETE a, b FROM …` of MySQL, or in any case in Oracle and
/// SQL Server.
private func hasFromBehindTables(_ state: SqlParserState) -> Bool {
  var next = 0
  while state.isName(at: next) || state.kind(at: next) == .dot || state.kind(at: next) == .comma { next += 1 }
  return state.isWord("FROM", at: next) || state.dialect == .oracle || state.dialect == .sqlServer
}

/// Reads the table that a statement changes, and its alias. Nil if there is none, which is reported.
private func parseTarget(_ state: inout SqlParserState) -> (table: String, alias: String?)? {
  state.skipOnly()
  guard let table = readTable(&state) else { return nil }
  state.skipTableHints()
  let alias = state.isOutputClause ? nil : state.readAlias()
  state.skipTableHints()
  return (table, alias)
}

/// Reads the name of a table. In `UPDATE SET a = 1` and `INSERT INTO VALUES (1)` it is missing: only PostgreSQL has tables with
/// these names.
private func readTable(_ state: inout SqlParserState) -> String? {
  if state.dialect == .postgresql || !state.isWord("SET") && !state.isWord("VALUES") { return state.readName("a table name") }
  state.reportMissing("a table name")
  return nil
}

/// Reads what UPDATE and DELETE have behind their own parts: other tables, a condition, an order and a limit as in a query.
///
/// - Returns: What the change gives back. SQL Server has it first, SQLite before the order, and MariaDB at the end.
private func parseRest(_ state: inout SqlParserState, into rows: inout SelectNode) -> ReturningClauseNode? {
  var returning = parseReturning(&state)
  if state.isWord("FROM") || state.isWord("USING") { parseFromClause(&state, into: &rows) }
  if state.skipWord("WHERE") { rows.whereClause = parseExpression(&state) }
  returning = returning ?? parseReturning(&state)
  parseEnd(&state, into: &rows)
  return returning ?? parseReturning(&state)
}

// MARK: - Parts of a change

/// Words that tell MySQL when to run a change. They are not in the tree, but for `IGNORE`.
private let priorities: Set = ["LOW_PRIORITY", "HIGH_PRIORITY", "DELAYED", "QUICK", "IGNORE"]

/// Reads `OR IGNORE` of SQLite, or `IGNORE` of MySQL. Nil if there is none.
private func parseOrAction(_ state: inout SqlParserState) -> SqlOrAction? {
  if state.skipWord("OR") {
    let action = SqlOrAction(rawValue: state.word.lowercased())
    if action == nil { state.reportMissing("'REPLACE' or 'IGNORE'") } else { state.advance() }
    return action
  }
  guard state.dialect == .mysql || state.dialect == .ansi else { return nil }
  var action: SqlOrAction?
  while priorities.contains(state.word), state.isAlias(at: 1) || ["FROM", "INTO"].contains(state.word(at: 1)) { // or it is the table
    if state.isWord("IGNORE") { action = .mysqlIgnore }
    state.advance()
  }
  return action
}

/// Reads `a = 1, t.b = 2, (c, d) = (SELECT 3, 4)`.
private func parseSetClauses(_ state: inout SqlParserState) -> [SetClause] {
  var clauses: [SetClause] = []
  repeat {
    let first = state.position
    let columns = state.currentKind == .leftParen ? state.readColumnNames(readListedColumn) : [readChangedColumn(&state) ?? ""]
    let sign = state.skipAssignment()
    if sign == nil { state.expect(.equals, "=") }
    let value = parseExpression(&state)
    clauses.append(SetClause(columns: columns, op: sign ?? "=", value: value, range: state.range(from: first, hasStart: columns != [""])))
  } while state.skip(.comma)
  return clauses
}

extension SqlParserState {
  /// Whether the `SET` of an `UPDATE` stands there: `SET a.b = 1`, `SET (a, b) = c`. As a statement of T-SQL, `SET` has a `=` only
  /// behind a variable: `SET NOCOUNT ON`, `SET @a = 1`.
  func isSetClause(at offset: Int) -> Bool {
    guard isWord("SET", at: offset) else { return false }
    guard isName(at: offset + 1) else { return kind(at: offset + 1) == .leftParen }
    if case .otherOperator = kind(at: offset + 2) { return true } // `a += 1`, which has two signs in ANSI
    return [.dot, .equals].contains(kind(at: offset + 2)) || kind(at: offset + 3) == .equals
  }

  /// Consumes `:=` of MySQL, or `+=` and the like of SQL Server. Nil if there is none.
  mutating func skipAssignment() -> String? {
    if case .otherOperator(let sign) = currentKind, sign == ":=" || dialect == .sqlServer && sign.hasSuffix("=") { return advance().text }
    guard dialect == .ansi && kind(at: 1) == .equals, [.plus, .minus, .asterisk, .slash, .percent].contains(currentKind) else { return nil }
    return advance().text + advance().text
  }
}

/// Reads a column as it stands before its new value: `a`, `t.a`, in PostgreSQL also `a[1]`, or `@a` in SQL Server.
private func readChangedColumn(_ state: inout SqlParserState) -> String? {
  guard var column = state.readName("a column name") else { return nil }
  while state.currentKind == .leftBracket, state.groupLength(at: 0) > 0 {
    let first = state.position
    state.advance(by: state.groupLength(at: 0))
    column += state.tokens(from: first).map(\.text).joined()
  }
  return column
}

/// The same in a list, where every word is a name.
private func readListedColumn(_ state: inout SqlParserState) -> String? { state.isName ? readChangedColumn(&state) : state.readColumnName() }

/// Reads `RETURNING a, b AS c INTO :d`, or `OUTPUT a INTO b (c)` of SQL Server. Nil if there is none.
private func parseReturning(_ state: inout SqlParserState) -> ReturningClauseNode? {
  let first = state.position, isOutput = state.isOutputClause
  guard isOutput || state.isWord("RETURNING") else { return nil }
  state.advance()
  var columns: [SqlExpression] = []
  repeat { columns.append(parseReturnedColumn(&state)) } while state.skip(.comma)
  var node = ReturningClauseNode(columns: columns, range: state.range(from: first))
  if state.skipWord("INTO") {
    let start = state.position
    node.into = isOutput ? [.identifier(state.readName("a table name") ?? "", state.range(from: start))] : parseExpressionList(&state)
    if isOutput && state.currentKind == .leftParen && !state.isNestedQuery() { node.intoColumns = state.readColumnNames() }
    node.range = state.range(from: first)
  }
  return node
}

private func parseReturnedColumn(_ state: inout SqlParserState) -> SqlExpression {
  if state.currentKind == .asterisk { return .star(state.advance().range) }
  let value = parseExpression(&state)
  return state.readAlias().map { .aliased(value, $0, state.range(with: value)) } ?? value
}

private extension SqlParserState {
  /// Whether `OUTPUT deleted.a` stands here, which is the `RETURNING` of SQL Server.
  var isOutputClause: Bool { isTransact && isWord("OUTPUT") && isOperand(at: 1) }
}

// MARK: - TRUNCATE

func parseCallStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard let name = state.readName() else { return nil }
  let arguments = state.currentKind == .leftParen ? parseArguments(&state) : []
  let result = state.dialect.isAny(of: .oracle) && state.skipWord("INTO") ? parseExpression(&state) : nil
  return .call(CallNode(procedureName: name, arguments: arguments, into: result, range: state.range(from: first)))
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
  if state.isTransact {
    if state.isWord("AS", at: 1) { return parseRawStatement(&state) } // `EXECUTE AS USER = 'a'`
    if state.kind(at: 1) == .leftParen { return parseExecuteText(&state) }
  }
  if state.dialect.isAny(of: .oracle), case .namedParam = state.kind(at: 1), state.kind(at: 2) == .otherOperator(":=") {
    return parseSetStatement(&state) // SQL*Plus runs `:a := b;`.
  }
  state.advance()
  var result: SqlExpression?
  if state.isTransact, case .namedParam = state.currentKind, state.kind(at: 1) == .equals {
    result = parseOperand(&state)
    state.advance()
  }
  return parseProcedure(&state, from: first, into: result)
}

/// Reads the name and the arguments of a procedure that a statement of SQL Server calls.
func parseProcedure(_ state: inout SqlParserState, from first: Int, into result: SqlExpression? = nil) -> SqlStatement? {
  guard let name = state.readName() else { return nil }
  let arguments = parseExecuteArguments(&state, from: first)
  return .call(CallNode(procedureName: name, arguments: arguments, into: result, range: state.range(from: first)))
}

/// Reads `(1, 2)`, `USING @a, @b` (MySQL), or `1, @a OUTPUT` (SQL Server).
///
/// - Parameter first: The position of the `EXEC`.
private func parseExecuteArguments(_ state: inout SqlParserState, from first: Int) -> [SqlExpression] {
  if state.currentKind == .leftParen { return parseArguments(&state) }
  if state.dialect.isAny(of: .mysql) && state.skipWord("USING") { return parseExpressionList(&state) }
  guard state.isTransact else { return [] }
  var arguments: [SqlExpression] = []
  if !state.isAtStatementEnd && !state.isNextStatement && !state.isNextLine(from: first) && !state.isWord("WITH") {
    repeat {
      let argument = parseExpression(&state), isOutput = state.skipWord("OUTPUT") || state.skipWord("OUT")
      arguments.append(isOutput ? .unary("OUTPUT", argument, state.range(with: argument)) : argument)
    } while state.skip(.comma)
  }
  if state.isWord("WITH") && !state.isNextStatement {
    state.advance()
    repeat { // `RECOMPILE`, `RESULT SETS ((a int))`
      if state.skipWord("RESULT") { state.expectWord("SETS") }
      if state.isAtStatementEnd { state.reportMissing("an option") } else { state.advanceOverGroup() }
    } while state.skip(.comma)
  }
  return arguments
}

/// Reads `EXEC ('SELECT ' + @a) AT b` of SQL Server.
private func parseExecuteText(_ state: inout SqlParserState) -> SqlStatement {
  let first = state.position
  state.advance()
  let arguments = parseArguments(&state)
  if state.skipWord("AT") { _ = state.readName() }
  return .executeImmediate(ExecuteImmediateNode(
    dynamicSql: arguments.first ?? missingExpression(&state), intoVariables: nil,
    usingArguments: arguments.count > 1 ? Array(arguments.dropFirst()) : nil, range: state.range(from: first)))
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
  let limit = state.isTop ? parseTop(&state) : nil
  _ = state.skipWord("INTO")
  guard let (table, alias) = parseTarget(&state) else { return nil }
  state.expectWord("USING")
  let source = parseTable(&state)
  state.expectWord("ON")
  let condition = parseExpression(&state)
  var node = MergeNode(targetTable: table, alias: alias, sourceTable: source, onCondition: condition, range: state.range(from: first))
  if let limit { (node.limit, node.isLimitPercent) = limit }
  while let clause = parseMergeClause(&state) { node.clauses.append(clause) }
  if node.clauses.isEmpty { state.reportMissing("'WHEN'") }
  node.returning = parseReturning(&state)
  state.skipQueryHints()
  node.range = state.range(from: first)
  return .merge(node)
}

/// Reads `WHEN MATCHED AND a THEN …`. Nil if there is none.
private func parseMergeClause(_ state: inout SqlParserState) -> MergeClause? {
  let first = state.position
  guard state.skipWord("WHEN") else { return nil }
  var match = state.skipWord("NOT") ? SqlMergeMatch.notMatched : .matched
  state.expectWord("MATCHED")
  if match == .notMatched && state.skipWord("BY") {
    if state.skipWord("SOURCE") { match = .notMatchedBySource } else { state.expectWord("TARGET") }
  }
  var condition = state.skipWord("AND") ? parseExpression(&state) : nil
  state.expectWord("THEN")
  let action = parseMergeAction(&state, &condition)
  return MergeClause(match: match, condition: condition, action: action, range: state.range(from: first))
}

/// - Parameter condition: Becomes the one behind the action, as in Oracle.
private func parseMergeAction(_ state: inout SqlParserState, _ condition: inout SqlExpression?) -> SqlMergeAction {
  if state.skipWord("UPDATE") {
    state.expectWord("SET")
    let changes = parseSetClauses(&state)
    if state.skipWord("WHERE") { condition = parseExpression(&state) }
    guard state.isWord("DELETE") && state.isWord("WHERE", at: 1) else { return .update(changes, deleteCondition: nil) }
    state.advance(by: 2)
    return .update(changes, deleteCondition: parseExpression(&state))
  }
  if state.skipWord("INSERT") {
    let columns = state.currentKind == .leftParen ? state.readColumnNames(readListedColumn) : nil, source = parseValues(&state)
    if source == nil { state.reportMissing("'VALUES'") }
    if state.skipWord("WHERE") { condition = parseExpression(&state) }
    return .insert(columns: columns, source: source ?? .defaultValues)
  }
  if state.skipWord("DELETE") { return .delete }
  if state.skipWord("DO") { state.expectWord("NOTHING") } else { state.reportMissing("'UPDATE', 'INSERT' or 'DELETE'") }
  return .doNothing
}

// MARK: - WITH

/// The words that a change begins with.
private let changeWords: Set = ["INSERT", "UPDATE", "DELETE", "MERGE", "REPLACE"]

extension SqlParserState {
  /// Whether a change begins here, also behind a `WITH`.
  var isChange: Bool { changeWords.contains(word) || isWord("WITH") && changeWords.contains(word(at: endOfWith(at: 0) ?? 0)) }

  /// Where the `WITH a (b) AS (SELECT …), c AS (…)` ends that begins `offset` places on. Nil if a part is missing.
  func endOfWith(at offset: Int) -> Int? {
    var end = offset
    repeat {
      end += isWord("RECURSIVE", at: end + 1) && isName(at: end + 2) ? 3 : 2 // `WITH` or the comma, and the name
      end += groupLength(at: end)
      guard isWord("AS", at: end) else { return nil }
      end += isWord("NOT", at: end + 1) ? 3 : isWord("MATERIALIZED", at: end + 1) ? 2 : 1
      guard groupLength(at: end) > 0 else { return nil }
      end += groupLength(at: end)
    } while kind(at: end) == .comma
    return end
  }
}

/// Reads a query or a change that begins with `WITH`.
func parseWithStatement(_ state: inout SqlParserState) -> SqlStatement? {
  guard state.isChange else { return parseSelectStatement(&state) }
  let first = state.position, tables = parseWithClause(&state)
  guard let change = parseStatement(&state) else { return nil }
  return add(tables, to: change, state.range(from: first))
}

@inline(never) // or the nodes are in the stack frame of the caller
private func add(_ tables: WithClause, to change: SqlStatement, _ range: SourceRange) -> SqlStatement {
  switch change {
  case .insert(var node):
    (node.withClause, node.range) = (tables, range)
    return .insert(node)
  case .update(var node):
    (node.withClause, node.range) = (tables, range)
    return .update(node)
  case .delete(var node):
    (node.withClause, node.range) = (tables, range)
    return .delete(node)
  case .merge(var node):
    (node.withClause, node.range) = (tables, range)
    return .merge(node)
  default: return change
  }
}
