import ParserCore

/// Reads `FROM a, b JOIN c ON …`.
func parseFromClause(_ state: inout SqlParserState, into node: inout SelectNode) {
  let first = state.position
  state.advance()
  let table = parseTable(&state)
  node.from = FromClause(table: table, range: state.range(from: first))
  node.joins = parseJoins(&state)
}

// MARK: - Joins

/// Reads the joins behind a table, and more tables behind commas. A comma binds less than a join, so `b JOIN c` is one table
/// in `a, b JOIN c`. Only SQLite goes from left to right.
func parseJoins(_ state: inout SqlParserState) -> [JoinClause] {
  var joins = parseJoinChain(&state)
  while state.currentKind == .comma {
    if isJoin(state, at: 1) { // `FROM a, LEFT JOIN b ON c`
      state.reportUnexpected()
      state.advance()
      joins += parseJoinChain(&state)
      continue
    }
    let comma = state.position, start = state.start
    state.advance()
    var table = parseTable(&state), others = parseJoinChain(&state)
    if !table.isLateral { state.hint(.implicitCrossJoin, at: comma, "',' joins each row with every other one; use 'CROSS JOIN' or 'JOIN … ON'") }
    if !others.isEmpty && state.dialect != .sqlite {
      table = .joined(table, others, alias: nil, SourceRange(start: table.range.start, end: state.lastEnd))
      others = []
    }
    joins.append(JoinClause(joinType: .cross, table: table, condition: nil, range: SourceRange(start: start, end: table.range.end)))
    joins += others
  }
  return joins
}

/// Reads `LEFT JOIN b ON … JOIN c USING (…)`. In `LEFT JOIN b JOIN c ON … ON …`, the second condition belongs to the first
/// join, and `b JOIN c` is its table.
private func parseJoinChain(_ state: inout SqlParserState) -> [JoinClause] {
  var joins: [JoinClause] = []
  while true {
    if let join = parseJoin(&state) {
      joins.append(join)
    } else if hasCondition(state), let index = joins.lastIndex(where: { $0.condition == nil && $0.joinType.takesCondition }) {
      guard !state.isTreeTooDeep else {
        _ = state.skipOverlyDeepNesting()
        return joins
      }
      state.height += 2 // Freeing this level takes as much stack as two of an expression.
      let join = joins[index], tableRange = SourceRange(start: join.table.range.start, end: state.lastEnd)
      let table = TableRef.joined(join.table, Array(joins[(index + 1)...]), alias: nil, tableRange), condition = parseCondition(&state)
      let range = SourceRange(start: join.range.start, end: state.lastEnd)
      joins[index...] = [JoinClause(joinType: join.joinType, table: table, condition: condition, range: range)]
    } else {
      return joins
    }
  }
}

/// Reads `LEFT JOIN t ON …`. Nil if there is no join.
private func parseJoin(_ state: inout SqlParserState) -> JoinClause? {
  let first = state.position
  guard let (type, isNatural) = parseJoinType(&state) else { return nil }
  let table = parseTable(&state)
  var condition: JoinCondition? = isNatural ? .natural : nil
  if hasCondition(state) {
    if isNatural { state.report("A natural join has no '\(state.word)'", .unexpectedToken) }
    let own = parseCondition(&state)
    if !isNatural { condition = own }
  }
  return JoinClause(joinType: type, table: table, condition: condition, range: state.range(from: first))
}

private func parseJoinType(_ state: inout SqlParserState) -> (JoinType, isNatural: Bool)? {
  if state.isWord("APPLY", at: 1), let type = JoinType(rawValue: state.word + " APPLY") {
    state.advance(by: 2)
    return (type, false)
  }
  if state.skipWord("JOIN") || state.skipWord("STRAIGHT_JOIN") { return (.inner, false) } // The second one is of MySQL.
  let isNatural = state.skipWord("NATURAL")
  guard let type = JoinType(rawValue: state.word) else {
    if isNatural { state.expectWord("JOIN") }
    return isNatural ? (.inner, true) : nil
  }
  state.advance()
  if type == .left || type == .right || type == .full { _ = state.skipWord("OUTER") }
  if ["LOOP", "HASH", "MERGE", "REMOTE"].contains(state.word) { state.advance() } // A hint in SQL Server
  state.expectWord("JOIN")
  return (type, isNatural)
}

/// Whether a join begins there, and no table with a name like `left`.
private func isJoin(_ state: SqlParserState, at offset: Int) -> Bool {
  let word = state.word(at: offset)
  return word == "JOIN" || ["INNER", "LEFT", "RIGHT", "FULL", "CROSS", "NATURAL", "OUTER"].contains(word)
    && ["JOIN", "OUTER", "APPLY"].contains(state.word(at: offset + 1))
}

private extension JoinType {
  var takesCondition: Bool { self != .cross && self != .crossApply && self != .outerApply }
}

/// `INSERT INTO a SELECT * FROM b JOIN c ON CONFLICT DO NOTHING` has no condition.
private func hasCondition(_ state: SqlParserState) -> Bool {
  let isConflict = state.isWord("CONFLICT", at: 1) && (state.kind(at: 2) == .leftParen || ["DO", "ON"].contains(state.word(at: 2)))
  return state.isWord("ON") && !isConflict && !(state.isWord("DUPLICATE", at: 1) && state.isWord("KEY", at: 2)) || state.isWord("USING")
}

private func parseCondition(_ state: inout SqlParserState) -> JoinCondition {
  if state.skipWord("ON") { return .on(parseExpression(&state)) }
  state.advance()
  return .using(state.readColumnNames())
}

// MARK: - Tables

private extension TableRef {
  /// Whether it can use the tables before it, so it has rows of its own for each row of them.
  var isLateral: Bool {
    switch self {
    case .lateral, .function: true
    case .renamed(let table, _, _): table.isLateral
    case .named, .subquery, .joined: false
    }
  }
}

/// Reads a table, a query or a function, with its alias. Only picks the function for the case at hand, because it is on the
/// stack once per nesting level.
func parseTable(_ state: inout SqlParserState) -> TableRef {
  state.skipOnly()
  if state.currentKind == .leftParen { return state.isQuery(at: 1) ? parseDerivedTable(&state) : parseJoinedTable(&state) }
  return state.isWord("LATERAL") && isLateral(state) ? parseLateral(&state) : parseNamedTable(&state)
}

extension SqlParserState {
  /// Consumes the `ONLY` before a table. In PostgreSQL it leaves out the tables that inherit from this one. If no table follows,
  /// it is a name.
  mutating func skipOnly() {
    if (dialect == .postgresql || dialect == .ansi) && isOperand(at: 1) { _ = skipWord("ONLY") }
  }
}

/// Whether the word is no name here: a query or a function follows.
private func isLateral(_ state: SqlParserState) -> Bool {
  state.kind(at: 1) == .leftParen || state.isName(at: 1) && (state.kind(at: 2) == .leftParen || state.kind(at: 2) == .dot)
}

private func parseLateral(_ state: inout SqlParserState) -> TableRef {
  let first = state.position
  state.advance()
  let table = parseTable(&state)
  return .lateral(table, state.range(from: first))
}

/// Reads `(SELECT …) AS name`.
private func parseDerivedTable(_ state: inout SqlParserState) -> TableRef {
  let first = state.position, group = state.openGroup(), query = parseQuery(&state)
  state.closeGroup(group)
  return parseAlias(&state, from: first) { .subquery(query, alias: $0, $1) }
}

/// Reads `(a JOIN b ON …)` or `(a, b)`. Parentheses around one table mean nothing.
private func parseJoinedTable(_ state: inout SqlParserState) -> TableRef {
  guard !state.isTooDeep() else { return .named("", alias: nil, state.skipOverlyDeepNesting()) }
  let first = state.position, group = state.openGroup()
  state.depth += 1
  let table = parseTable(&state), joins = parseJoins(&state)
  state.depth -= 1
  state.closeGroup(group)
  if joins.isEmpty, case .subquery(let query, nil, _) = table { // The alias in `((SELECT 1)) a` is that of the query.
    return parseAlias(&state, from: first) { .subquery(query, alias: $0, $1) }
  }
  if joins.isEmpty && !state.isAlias() && !state.isWord("AS") { return table }
  return parseAlias(&state, from: first) { .joined(table, joins, alias: $0, $1) }
}

/// Reads `a.b AS c` or `f(a) AS c`.
private func parseNamedTable(_ state: inout SqlParserState) -> TableRef {
  let first = state.position
  guard let name = state.readName("a table name") else { return .named("", alias: nil, state.range(from: first)) }
  guard state.currentKind == .leftParen && !state.isLockHint else { return parseAlias(&state, from: first) { .named(name, alias: $0, $1) } }
  let call = parseCall(&state, first)
  return parseFunctionAlias(&state, of: call, from: first)
}

private func parseFunctionAlias(_ state: inout SqlParserState, of call: SqlExpression, from first: Int) -> TableRef {
  var call = call, columns: [SqlColumnAlias]?
  if state.isWord("WITH") && state.isWord("ORDINALITY", at: 1) {
    state.advance(by: 2)
    call = .unary("WITH ORDINALITY", call, state.range(from: first))
  }
  if (state.isWord("WITH") || state.isWord("AS")) && state.kind(at: 1) == .leftParen && !state.isLockHint(at: 1) {
    state.advance() // `OPENJSON(a) WITH (b int '$.c')`, `json_to_record(a) AS (b int)`
    columns = state.readColumnAliases()
  }
  let table = parseAlias(&state, from: first) { .function(call, alias: $0, $1) }
  return columns.map { .renamed(table, $0, table.range) } ?? table
}

/// Reads what stands behind a table: its alias, names for its columns, and hints, which are not in the tree.
///
/// - Parameter table: Makes the table from its alias and its range.
private func parseAlias(_ state: inout SqlParserState, from first: Int, _ table: (String?, SourceRange) -> TableRef) -> TableRef {
  state.skipTableHints()
  let alias = state.readAlias()
  state.skipTableHints()
  let named = table(alias, state.range(from: first))
  guard alias != nil && state.currentKind == .leftParen else { return named }
  let columns = state.readColumnAliases()
  return .renamed(named, columns, state.range(from: first))
}

// MARK: - Columns and hints

/// Hints that old texts for SQL Server have without a `WITH` before them.
private let lockHints: Set = [
  "NOLOCK", "READUNCOMMITTED", "READCOMMITTED", "REPEATABLEREAD", "SERIALIZABLE", "HOLDLOCK", "UPDLOCK", "XLOCK", "ROWLOCK", "PAGLOCK",
  "TABLOCK", "TABLOCKX", "READPAST", "NOWAIT",
]

extension SqlParserState {
  /// Reads `(a, b)`, `(a int, b text)`, or `(a int '$.b')` behind `OPENJSON`. The path is not in the tree.
  fileprivate mutating func readColumnAliases() -> [SqlColumnAlias] {
    let group = openGroup()
    var columns: [SqlColumnAlias] = []
    repeat {
      let first = position
      guard let name = readColumnName() else { continue }
      let type = isName ? readType(length: typeLength) : nil
      if case .stringLiteral = currentKind { advance() }
      if skipWord("AS") { expectWord("JSON") }
      columns.append(SqlColumnAlias(name: name, type: type, range: range(from: first)))
    } while skip(.comma)
    closeGroup(group)
    return columns
  }

  /// Whether `(NOLOCK)` stands there, and not the arguments of a function.
  fileprivate func isLockHint(at offset: Int) -> Bool {
    kind(at: offset) == .leftParen && lockHints.contains(word(at: offset + 1)) && [.comma, .rightParen].contains(kind(at: offset + 2))
      && [.sqlServer, .ansi].contains(dialect)
  }

  fileprivate var isLockHint: Bool { isLockHint(at: 0) }

  /// Leaves out hints to the optimizer: `WITH (NOLOCK)`, `USE INDEX (a)`, `INDEXED BY a`.
  mutating func skipTableHints() {
    while true {
      if isLockHint {
        skipGroup()
      } else if isWord("WITH") && kind(at: 1) == .leftParen {
        advance()
        skipGroup()
      } else if ["USE", "FORCE", "IGNORE"].contains(word) && ["INDEX", "KEY"].contains(word(at: 1)) {
        advance(by: 2)
        if skipWord("FOR"), !skipWord("JOIN") { advance(by: 2) } // `FOR ORDER BY`
        skipGroup()
      } else if isWord("INDEXED") && isWord("BY", at: 1) {
        advance(by: 2)
        _ = readName()
      } else if isWord("NOT") && isWord("INDEXED", at: 1) {
        advance(by: 2)
      } else {
        return
      }
    }
  }
}
