import Foundation
import ParserCore

// MARK: - SqlParser

public struct SqlParser: ParserProtocol, Sendable {
  public typealias Result = SqlParseResult

  public let dialect: SqlDialect

  public init() {
    self.dialect = .ansi
  }

  public init(dialect: SqlDialect) {
    self.dialect = dialect
  }

  // MARK: - ParserProtocol

  public func parse(_ source: String) -> SqlParseResult {
    var lexer = SqlLexer(source, dialect: dialect)
    let tokens = lexer.tokenize()
    var state = ParserState(tokens: tokens, diagnostics: lexer.diagnostics)

    let statements = parseStatementList(&state)

    let range: SourceRange
    if tokens.isEmpty {
      range = .empty
    } else {
      range = SourceRange(start: tokens.first!.range.start, end: tokens.last!.range.end)
    }

    let stmtList = StatementListNode(statements: statements, range: range)
    let root = SqlCSTRootNode(statements: statements, range: range)
    return SqlParseResult(
      value: stmtList,
      ast: root,
      tokens: tokens,
      diagnostics: state.diagnostics
    )
  }

  // MARK: - Public Expression API

  public func parseExpression(_ source: String) -> ExpressionResult {
    var lexer = SqlLexer(source, dialect: dialect)
    let tokens = lexer.tokenize()
    var state = ParserState(tokens: tokens, diagnostics: lexer.diagnostics)

    let expr = parseExpressionPublic(&state)

    return ExpressionResult(
      expression: expr,
      diagnostics: state.diagnostics
    )
  }

  public func tokenize(_ source: String) -> [SqlToken] {
    var lexer = SqlLexer(source, dialect: dialect)
    return lexer.tokenize()
  }

  // MARK: - File-based

  public func parseFile(at url: URL) throws -> SqlParseResult {
    let reader = SourceFileReader()
    let source = try reader.read(at: url)
    return parse(source)
  }
}

// MARK: - Parser State

/// How deep parentheses and set operations may nest. They are read in loops, so they cost no stack to
/// parse, but freeing the resulting tree does: about 400 KB for 1,000 set operations.
private let maxLoopedDepth = 1_000

/// The stack that each of these levels takes away from all other nesting, in bytes, so that a result with
/// both can still be freed on a `Task` thread.
private let stackPerLoopedLevel = 256

/// Keep this small. Helpers take it by value, so it is on the stack several times per nesting level: one more
/// `Bool` took up to a third of the nesting depth away in a release build.
private struct ParserState {
  let tokens: [SqlToken]
  let stack = StackLimit()
  /// Parentheses and set operations around the current token that were read in a loop.
  var loopedDepth = 0
  /// Where the last overly deep group ended, or -1 once something fits again. The levels around the group
  /// still look for their next part there, and must neither report that it is missing nor consume the token.
  /// Those that do not fit either belong to the same report.
  var overlyDeepEnd = -1
  var position: Int = 0
  var diagnostics: DiagnosticCollection

  /// Whether there is no room for the statement, SELECT or expression that starts here.
  mutating func isTooDeep() -> Bool {
    guard stack.isReached(reserving: loopedDepth * stackPerLoopedLevel) else {
      if position != overlyDeepEnd { overlyDeepEnd = -1 }
      return false
    }
    return true
  }

  var currentToken: SqlToken {
    guard position < tokens.count else {
      return tokens[tokens.count - 1] // EOF
    }
    return tokens[position]
  }

  var currentKind: SqlTokenKind {
    currentToken.kind
  }

  var isAtEnd: Bool {
    if case .eof = currentKind { return true }
    return false
  }

  @discardableResult
  mutating func advance() -> SqlToken {
    let token = currentToken
    if position < tokens.count - 1 {
      position += 1
    }
    return token
  }

  /// Reports that nesting is too deep here, then skips to the end of the enclosing group or statement.
  mutating func skipOverlyDeepNesting() -> SourceRange {
    let first = position
    let start = currentToken.range
    if overlyDeepEnd < 0 {
      diagnostics.append(overlyDeepDiagnostic(at: start))
    }
    var open = 0
    while !isAtEnd {
      if case .semicolon = currentKind { break }
      if case .leftParen = currentKind { open += 1 }
      if case .rightParen = currentKind {
        if open == 0 { break }
        open -= 1
      }
      advance()
    }
    overlyDeepEnd = position
    return SourceRange(start: start.start, end: position > first ? tokens[position - 1].range.end : start.end)
  }

  func peek(offset: Int = 1) -> SqlToken {
    let idx = position + offset
    guard idx < tokens.count else {
      return tokens[tokens.count - 1]
    }
    return tokens[idx]
  }

  @discardableResult
  mutating func expect(keyword: String) -> SqlToken? {
    if case .keyword(let kw) = currentKind, kw == keyword {
      return advance()
    }
    guard position != overlyDeepEnd else { return nil }
    diagnostics.append(Diagnostic.error(
      "Expected '\(keyword)'",
      at: currentToken.range,
      code: SqlDiagnosticCode.missingToken.rawValue
    ))
    return nil
  }

  @discardableResult
  mutating func expectKind(_ expected: SqlTokenKind) -> SqlToken? {
    if currentKind == expected {
      return advance()
    }
    guard position != overlyDeepEnd else { return nil }
    diagnostics.append(Diagnostic.error(
      "Expected '\(expected)'",
      at: currentToken.range,
      code: SqlDiagnosticCode.missingToken.rawValue
    ))
    return nil
  }

  func isKeyword(_ kw: String) -> Bool {
    if case .keyword(let k) = currentKind, k == kw {
      return true
    }
    return false
  }

  /// Check for a keyword that might be tokenized as an identifier in some dialects
  func isKeywordOrIdentifier(_ kw: String) -> Bool {
    if case .keyword(let k) = currentKind, k == kw {
      return true
    }
    if case .identifier(let name) = currentKind, name.uppercased() == kw {
      return true
    }
    return false
  }

  func isIdentifierOrKeyword() -> Bool {
    switch currentKind {
    case .identifier, .keyword, .quotedIdentifier:
      return true
    default:
      return false
    }
  }

  /// Extract identifier text from current token (works for identifiers, quoted identifiers, and keywords used as identifiers)
  func identifierText() -> String? {
    switch currentKind {
    case .identifier(let name):
      return name
    case .quotedIdentifier(let name):
      return name
    case .keyword(let name):
      return name
    default:
      return nil
    }
  }
}

// MARK: - Overly Deep Nesting

private func overlyDeepDiagnostic(at range: SourceRange) -> Diagnostic {
  .error(
    "Nesting is too deep to parse; the rest of this group is skipped",
    at: range,
    code: SqlDiagnosticCode.depthLimitExceeded.rawValue
  )
}

private func overlyDeepExpression(_ state: inout ParserState) -> SqlExpression {
  .identifier("", state.skipOverlyDeepNesting())
}

private func overlyDeepSelect(_ state: inout ParserState) -> SelectNode {
  SelectNode(columns: [], range: state.skipOverlyDeepNesting())
}

private func overlyDeepStatement(_ state: inout ParserState) -> SqlStatement {
  let first = state.position
  let range = state.skipOverlyDeepNesting()
  if state.position == first { state.advance() } // or `parseStatementList` would never end
  let skipped = Array(state.tokens[first..<state.position])
  return .error(ErrorNode(rawTokens: skipped, range: range, expectedKinds: [], diagnostic: overlyDeepDiagnostic(at: range)))
}

// MARK: - Statement Keywords (for error recovery)

private let statementKeywords: Set<String> = [
  "SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "ALTER", "DROP",
  "TRUNCATE", "GRANT", "REVOKE", "DENY", "BEGIN", "START", "COMMIT", "ROLLBACK",
  "SAVEPOINT", "RELEASE", "WITH", "MERGE", "EXPLAIN", "USE", "SET", "SHOW",
  "DESCRIBE", "DESC", "CALL", "EXECUTE", "EXEC", "VACUUM", "PRAGMA"
]

// MARK: - Statement List Parsing

private func parseStatementList(_ state: inout ParserState) -> [SqlStatement] {
  var statements: [SqlStatement] = []

  while !state.isAtEnd {
    // Skip leading semicolons (empty statements)
    while case .semicolon = state.currentKind {
      let tok = state.advance()
      statements.append(.empty(tok.range))
    }

    if state.isAtEnd { break }

    let stmt = parseStatement(&state)
    statements.append(stmt)

    // Consume optional trailing semicolon
    if case .semicolon = state.currentKind {
      state.advance()
    }
  }

  return statements
}

// MARK: - Statement Dispatch

private func parseStatement(_ state: inout ParserState) -> SqlStatement {
  guard !state.isTooDeep() else { return overlyDeepStatement(&state) }

  // Check for WITH (CTE) prefix
  if state.isKeyword("WITH") {
    return parseWithStatement(&state)
  }

  switch state.currentKind {
  case .keyword(let kw):
    switch kw {
    case "SELECT":
      return parseSelectStatement(&state)
    case "INSERT":
      return parseInsertStatement(&state)
    case "UPDATE":
      return parseUpdateStatement(&state)
    case "DELETE":
      return parseDeleteStatement(&state)
    case "CREATE":
      return parseCreateStatement(&state)
    case "DROP":
      return parseDropStatement(&state)
    case "TRUNCATE":
      return parseTruncateStatement(&state)
    case "CALL":
      return parseCallStatement(&state)
    case "EXEC", "EXECUTE":
      return parseExecuteStatement(&state)
    case "MERGE":
      return parseMergeStatement(&state)
    case "ALTER":
      return parseAlterStatement(&state)
    case "GRANT":
      return parseGrantStatement(&state)
    case "REVOKE":
      return parseRevokeStatement(&state)
    case "DENY":
      return parseDenyStatement(&state)
    case "BEGIN", "START":
      return parseBeginStatement(&state)
    case "COMMIT":
      return parseCommitStatement(&state)
    case "ROLLBACK":
      return parseRollbackStatement(&state)
    case "SAVEPOINT":
      return parseSavepointStatement(&state)
    case "RELEASE":
      return parseReleaseSavepointStatement(&state)
    case "EXPLAIN":
      return parseExplainStatement(&state)
    case "USE":
      return parseUseStatement(&state)
    case "SET":
      return parseSetStatement(&state)
    case "SHOW":
      return parseShowStatement(&state)
    case "DESCRIBE", "DESC":
      return parseDescribeStatement(&state)
    case "VACUUM":
      return parseVacuumStatement(&state)
    case "PRAGMA":
      return parsePragmaStatement(&state)
    default:
      return recoverToNextStatement(&state, message: "Unexpected keyword '\(kw)'")
    }
  default:
    return recoverToNextStatement(&state, message: "Expected a SQL statement")
  }
}

// MARK: - Error Recovery

private func recoverToNextStatement(_ state: inout ParserState, message: String, expectedKinds: [String] = ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP"]) -> SqlStatement {
  var errorTokens: [SqlToken] = []
  let startRange = state.currentToken.range

  let diag = Diagnostic.error(
    message,
    at: startRange,
    code: SqlDiagnosticCode.unexpectedToken.rawValue
  )
  state.diagnostics.append(diag)

  // Consume tokens until we reach a statement boundary
  while !state.isAtEnd {
    if case .semicolon = state.currentKind {
      break
    }
    if case .keyword(let kw) = state.currentKind, statementKeywords.contains(kw), !errorTokens.isEmpty {
      break
    }
    errorTokens.append(state.advance())
  }

  let endRange = errorTokens.last?.range ?? startRange
  let range = SourceRange(start: startRange.start, end: endRange.end)
  return .error(ErrorNode(rawTokens: errorTokens, range: range, expectedKinds: expectedKinds, diagnostic: diag))
}

// MARK: - WITH (CTE) Parsing

private func parseWithStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseWithClause(_ state: inout ParserState) -> WithClause {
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

private func parseCTE(_ state: inout ParserState) -> CommonTableExpression? {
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

private func parseSelectStatement(_ state: inout ParserState) -> SqlStatement {
  let node = parseSelectNode(&state)
  return .select(node)
}

private func parseSelectNode(_ state: inout ParserState) -> SelectNode {
  guard !state.isTooDeep() else { return overlyDeepSelect(&state) }
  let first = parseSingleSelect(&state)
  return isSetOperator(state) ? parseSetOperations(after: first, &state) : first
}

/// Reads a chain of set operations in a loop and links it up afterwards, so its length costs no stack.
private func parseSetOperations(after first: SelectNode, _ state: inout ParserState) -> SelectNode {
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

private func isSetOperator(_ state: ParserState) -> Bool {
  state.isKeyword("UNION") || state.isKeyword("INTERSECT") || state.isKeyword("EXCEPT") || state.isKeyword("MINUS")
}

private extension SelectNode {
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
private func parseSingleSelect(_ state: inout ParserState) -> SelectNode {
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

private func determineEndRange(state: ParserState, startRange: SourceRange,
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

private func parseSelectColumns(_ state: inout ParserState) -> [SelectColumn] {
  var columns: [SelectColumn] = []

  repeat {
    let col = parseSelectColumn(&state)
    columns.append(col)
  } while consumeComma(&state)

  return columns
}

private func parseSelectColumn(_ state: inout ParserState) -> SelectColumn {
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

private func parseQualifiedExpressionContinuation(_ state: inout ParserState, tableName: String, tableRange: SourceRange) -> SqlExpression {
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

private func parseFromClause(_ state: inout ParserState) -> (FromClause, [JoinClause]) {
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

private func parseTableRef(_ state: inout ParserState) -> TableRef {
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

private func isJoinKeyword(_ state: ParserState) -> Bool {
  switch state.currentKind {
  case .keyword(let kw):
    return ["JOIN", "INNER", "LEFT", "RIGHT", "FULL", "CROSS", "NATURAL"].contains(kw)
  default:
    return false
  }
}

private func parseJoinClause(_ state: inout ParserState) -> JoinClause {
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

private func parseOrderByList(_ state: inout ParserState) -> [OrderByItem] {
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

private func parseSetOperator(_ state: inout ParserState) -> SetOperator {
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

// MARK: - INSERT Statement

private func parseInsertStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseUpdateStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseDeleteStatement(_ state: inout ParserState) -> SqlStatement {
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

// MARK: - CREATE Statement

private func parseCreateStatement(_ state: inout ParserState) -> SqlStatement {
  let startToken = state.advance() // consume CREATE

  // Handle CREATE OR REPLACE
  if state.isKeyword("OR") {
    state.advance()
    if state.isKeyword("REPLACE") { state.advance() }
  }

  // Handle CREATE UNIQUE INDEX
  var isUnique = false
  if state.isKeyword("UNIQUE") {
    isUnique = true
    state.advance()
  }

  if state.isKeyword("TABLE") {
    return parseCreateTable(&state, startRange: startToken.range)
  }

  if state.isKeyword("VIEW") {
    return parseCreateView(&state, startRange: startToken.range)
  }

  if state.isKeyword("INDEX") {
    return parseCreateIndex(&state, startRange: startToken.range, isUnique: isUnique)
  }

  if state.isKeyword("SCHEMA") || state.isKeyword("DATABASE") {
    return parseCreateSchema(&state, startRange: startToken.range)
  }

  if state.isKeyword("TRIGGER") {
    return parseCreateProgram(&state, startRange: startToken.range, kind: .trigger)
  }

  if state.isKeyword("FUNCTION") {
    return parseCreateProgram(&state, startRange: startToken.range, kind: .function)
  }

  if state.isKeyword("PROCEDURE") {
    return parseCreateProgram(&state, startRange: startToken.range, kind: .procedure)
  }

  return recoverToNextStatement(&state, message: "Unsupported CREATE statement type")
}

private func parseCreateTable(_ state: inout ParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // consume TABLE

  var ifNotExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "NOT")
    state.expect(keyword: "EXISTS")
    ifNotExists = true
  }

  guard let tableName = state.identifierText() else {
    return recoverToNextStatement(&state, message: "Expected table name after CREATE TABLE")
  }
  state.advance()

  state.expectKind(.leftParen)

  var columns: [SqlColumnDefinition] = []
  var tableConstraints: [TableConstraint] = []

  repeat {
    if state.isAtEnd { break }
    if case .rightParen = state.currentKind { break }

    // Check if this is a table-level constraint
    if state.isKeyword("PRIMARY") || state.isKeyword("UNIQUE") ||
        state.isKeyword("FOREIGN") || state.isKeyword("CHECK") ||
        state.isKeyword("CONSTRAINT") {
      if let tc = parseTableConstraint(&state) {
        tableConstraints.append(tc)
      }
    } else {
      if let col = parseColumnDefinition(&state) {
        columns.append(col)
      }
    }
  } while consumeComma(&state)

  state.expectKind(.rightParen)

  let endPos = state.tokens[state.position - 1].range.end
  let node = CreateTableNode(
    ifNotExists: ifNotExists,
    name: tableName,
    columns: columns,
    constraints: tableConstraints,
    range: SourceRange(start: startRange.start, end: endPos)
  )
  return .createTable(node)
}

private func parseColumnDefinition(_ state: inout ParserState) -> SqlColumnDefinition? {
  guard let colName = state.identifierText() else {
    state.diagnostics.append(Diagnostic.error(
      "Expected column name",
      at: state.currentToken.range,
      code: SqlDiagnosticCode.missingToken.rawValue
    ))
    // Skip to next comma or right paren
    while !state.isAtEnd {
      if case .comma = state.currentKind { break }
      if case .rightParen = state.currentKind { break }
      state.advance()
    }
    return nil
  }
  let startRange = state.currentToken.range
  state.advance()

  // Data type
  let dataType = parseDataType(&state)

  // Column constraints
  var constraints: [ColumnConstraint] = []
  while !state.isAtEnd {
    if case .comma = state.currentKind { break }
    if case .rightParen = state.currentKind { break }

    if state.isKeyword("PRIMARY") {
      state.advance()
      state.expect(keyword: "KEY")
      constraints.append(.primaryKey)
    } else if state.isKeyword("NOT") {
      state.advance()
      state.expect(keyword: "NULL")
      constraints.append(.notNull)
    } else if state.isKeyword("NULL") {
      // Explicit NULL (nullable) - just skip
      state.advance()
    } else if state.isKeyword("UNIQUE") {
      state.advance()
      constraints.append(.unique)
    } else if state.isKeyword("DEFAULT") {
      state.advance()
      let expr = parseExpression(&state)
      constraints.append(.defaultValue(expr))
    } else if state.isKeyword("REFERENCES") {
      state.advance()
      let refTable = state.identifierText() ?? ""
      if state.isIdentifierOrKeyword() { state.advance() }
      var refCol: String?
      if case .leftParen = state.currentKind {
        state.advance()
        refCol = state.identifierText()
        if state.isIdentifierOrKeyword() { state.advance() }
        state.expectKind(.rightParen)
      }
      constraints.append(.references(refTable, refCol))
    } else if state.isKeyword("CHECK") {
      state.advance()
      state.expectKind(.leftParen)
      let expr = parseExpression(&state)
      state.expectKind(.rightParen)
      constraints.append(.check(expr))
    } else if state.isKeyword("CONSTRAINT") {
      // Named constraint: CONSTRAINT name ...
      state.advance()
      if state.isIdentifierOrKeyword() { state.advance() } // skip constraint name
      // Continue to parse the actual constraint in next iteration
    } else {
      break
    }
  }

  let endPos = state.position > 0 ? state.tokens[state.position - 1].range.end : startRange.end
  return SqlColumnDefinition(
    name: colName,
    dataType: dataType,
    constraints: constraints,
    range: SourceRange(start: startRange.start, end: endPos)
  )
}

private func parseDataType(_ state: inout ParserState) -> DataType {
  // Collect the type name
  guard state.isIdentifierOrKeyword() else {
    return .unknown(name: "")
  }
  let typeName = (state.identifierText() ?? "").uppercased()

  // Stop if we hit a column constraint keyword
  if ["PRIMARY", "NOT", "NULL", "UNIQUE", "DEFAULT", "REFERENCES", "CHECK", "CONSTRAINT"].contains(typeName) {
    return .unknown(name: "")
  }

  state.advance()

  // Handle multi-word types like DOUBLE PRECISION, CHARACTER VARYING
  var fullTypeName = typeName
  if typeName == "DOUBLE" && state.isKeywordOrIdentifier("PRECISION") {
    state.advance()
    fullTypeName = "DOUBLE PRECISION"
  } else if typeName == "CHARACTER" && state.isKeywordOrIdentifier("VARYING") {
    state.advance()
    fullTypeName = "CHARACTER VARYING"
  }

  // Check for parameterized types: TYPE(n) or TYPE(p,s)
  var param1: Int?
  var param2: Int?
  if case .leftParen = state.currentKind {
    state.advance()
    if case .integerLiteral(let s) = state.currentKind {
      param1 = Int(s)
      state.advance()
    }
    if case .comma = state.currentKind {
      state.advance()
      if case .integerLiteral(let s) = state.currentKind {
        param2 = Int(s)
        state.advance()
      }
    }
    if case .rightParen = state.currentKind { state.advance() }
  }

  switch fullTypeName {
  case "INT": return .int
  case "INTEGER": return .integer
  case "BIGINT": return .bigint
  case "SMALLINT": return .smallint
  case "TINYINT": return .tinyint
  case "DECIMAL": return .decimal(precision: param1, scale: param2)
  case "NUMERIC": return .numeric(precision: param1, scale: param2)
  case "FLOAT": return .float(precision: param1)
  case "DOUBLE", "DOUBLE PRECISION": return .double
  case "REAL": return .real
  case "CHAR": return .char(length: param1)
  case "VARCHAR", "CHARACTER VARYING": return .varchar(length: param1)
  case "TEXT": return .text
  case "NCHAR": return .nchar(length: param1)
  case "NVARCHAR": return .nvarchar(length: param1)
  case "CLOB": return .clob
  case "DATE": return .date
  case "TIME": return .time
  case "TIMESTAMP": return .timestamp
  case "DATETIME": return .datetime
  case "INTERVAL": return .interval
  case "BLOB": return .blob
  case "BINARY": return .binary(length: param1)
  case "VARBINARY": return .varbinary(length: param1)
  case "BYTEA": return .bytea
  case "BOOLEAN", "BOOL": return .boolean
  case "JSON": return .json
  case "JSONB": return .jsonb
  case "SERIAL": return .serial
  case "BIGSERIAL": return .bigserial
  case "UUID": return .uuid
  case "ROWID": return .rowid
  default: return .unknown(name: fullTypeName + (param1.map { "(\($0)" + (param2.map { ",\($0))" } ?? ")") } ?? ""))
  }
}

/// Parse a data type as a raw string (for CAST expressions where we keep the string form).
private func parseDataTypeString(_ state: inout ParserState) -> String {
  var typeParts: [String] = []

  // Collect type name (may be multi-word like DOUBLE PRECISION, CHARACTER VARYING)
  while state.isIdentifierOrKeyword() {
    // Stop if we hit a column constraint keyword
    if let text = state.identifierText() {
      let upper = text.uppercased()
      if ["PRIMARY", "NOT", "NULL", "UNIQUE", "DEFAULT", "REFERENCES", "CHECK", "CONSTRAINT"].contains(upper) {
        break
      }
      typeParts.append(text)
      state.advance()
    } else {
      break
    }
  }

  // Optional (precision, scale) e.g. VARCHAR(255), DECIMAL(10, 2)
  if case .leftParen = state.currentKind {
    var parenText = "("
    state.advance()
    var depth = 1
    while !state.isAtEnd && depth > 0 {
      if case .leftParen = state.currentKind { depth += 1 }
      if case .rightParen = state.currentKind { depth -= 1 }
      if depth > 0 {
        parenText += state.currentToken.text
        state.advance()
      }
    }
    parenText += ")"
    if case .rightParen = state.currentKind {
      state.advance()
    }
    typeParts.append(parenText)
  }

  return typeParts.joined(separator: " ")
}

private func parseTableConstraint(_ state: inout ParserState) -> TableConstraint? {
  // Skip optional CONSTRAINT name
  if state.isKeyword("CONSTRAINT") {
    state.advance()
    if state.isIdentifierOrKeyword() { state.advance() } // constraint name
  }

  if state.isKeyword("PRIMARY") {
    state.advance()
    state.expect(keyword: "KEY")
    state.expectKind(.leftParen)
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    return .primaryKey(cols)
  }

  if state.isKeyword("UNIQUE") {
    state.advance()
    state.expectKind(.leftParen)
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    return .unique(cols)
  }

  if state.isKeyword("FOREIGN") {
    state.advance()
    state.expect(keyword: "KEY")
    state.expectKind(.leftParen)
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    state.expect(keyword: "REFERENCES")
    let refTable = state.identifierText() ?? ""
    if state.isIdentifierOrKeyword() { state.advance() }
    var refCols: [String] = []
    if case .leftParen = state.currentKind {
      state.advance()
      repeat {
        if let col = state.identifierText() {
          refCols.append(col)
          state.advance()
        }
      } while consumeComma(&state)
      state.expectKind(.rightParen)
    }
    return .foreignKey(cols, refTable, refCols)
  }

  if state.isKeyword("CHECK") {
    state.advance()
    state.expectKind(.leftParen)
    let expr = parseExpression(&state)
    state.expectKind(.rightParen)
    return .check(expr)
  }

  // Unknown constraint, skip
  state.advance()
  return nil
}

// MARK: - DROP Statement

private func parseDropStatement(_ state: inout ParserState) -> SqlStatement {
  let startToken = state.advance() // consume DROP

  if state.isKeyword("TABLE") {
    state.advance()

    var ifExists = false
    if state.isKeyword("IF") {
      state.advance()
      state.expect(keyword: "EXISTS")
      ifExists = true
    }

    guard let tableName = state.identifierText() else {
      return recoverToNextStatement(&state, message: "Expected table name after DROP TABLE")
    }
    state.advance()

    let endPos = state.tokens[state.position - 1].range.end
    let node = DropTableNode(
      ifExists: ifExists,
      name: tableName,
      range: SourceRange(start: startToken.range.start, end: endPos)
    )
    return .dropTable(node)
  }

  if state.isKeyword("VIEW") {
    return parseDropView(&state, startRange: startToken.range)
  }

  if state.isKeyword("INDEX") {
    return parseDropIndex(&state, startRange: startToken.range)
  }

  if state.isKeyword("SCHEMA") || state.isKeyword("DATABASE") {
    return parseDropSchema(&state, startRange: startToken.range)
  }

  return recoverToNextStatement(&state, message: "Unsupported DROP statement type")
}

// MARK: - RETURNING Clause

private func parseReturningClause(_ state: inout ParserState) -> ReturningClauseNode {
  let retStart = state.currentToken.range.start
  state.advance() // consume RETURNING
  let exprs = parseExpressionList(&state)
  let retEnd = state.tokens[state.position - 1].range.end
  return ReturningClauseNode(columns: exprs, range: SourceRange(start: retStart, end: retEnd))
}

// MARK: - TRUNCATE Statement

private func parseTruncateStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // TRUNCATE
  if state.isKeyword("TABLE") { state.advance() }
  let tableName = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .truncateTable(TruncateTableNode(tableName: tableName, range: SourceRange(start: start, end: end)))
}

// MARK: - CALL Statement

private func parseCallStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseExecuteStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseMergeStatement(_ state: inout ParserState) -> SqlStatement {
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

// MARK: - ALTER Statement

private func parseAlterStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // ALTER
  state.expect(keyword: "TABLE")
  let tableName = readIdentifier(&state)

  var actions: [AlterTableAction] = []
  repeat {
    if state.isKeyword("ADD") {
      state.advance()
      if state.isKeyword("COLUMN") { state.advance() }
      if let col = parseColumnDefinition(&state) {
        actions.append(.addColumn(col))
      }
    } else if state.isKeyword("DROP") {
      state.advance()
      if state.isKeyword("COLUMN") { state.advance() }
      let colName = readIdentifier(&state)
      actions.append(.dropColumn(colName))
    } else if state.isKeyword("RENAME") {
      state.advance()
      if state.isKeyword("TO") {
        state.advance()
        let newName = readIdentifier(&state)
        actions.append(.renameTable(to: newName))
      } else if state.isKeyword("COLUMN") {
        state.advance()
        let oldName = readIdentifier(&state)
        state.expect(keyword: "TO")
        let newName = readIdentifier(&state)
        actions.append(.renameColumn(from: oldName, to: newName))
      } else {
        let oldName = readIdentifier(&state)
        state.expect(keyword: "TO")
        let newName = readIdentifier(&state)
        actions.append(.renameColumn(from: oldName, to: newName))
      }
    } else if state.isKeyword("MODIFY") || state.isKeywordOrIdentifier("ALTER") {
      state.advance()
      if state.isKeyword("COLUMN") { state.advance() }
      if let col = parseColumnDefinition(&state) {
        actions.append(.modifyColumn(col))
      }
    } else {
      break
    }
  } while consumeComma(&state)

  let end = state.tokens[state.position - 1].range.end
  return .alterTable(AlterTableNode(tableName: tableName, actions: actions, range: SourceRange(start: start, end: end)))
}

// MARK: - CREATE VIEW

private func parseCreateView(_ state: inout ParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // VIEW
  let viewName = readIdentifier(&state)
  var columns: [String]?
  if case .leftParen = state.currentKind {
    state.advance()
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    if case .rightParen = state.currentKind { state.advance() }
    columns = cols
  }
  state.expect(keyword: "AS")
  let query = parseStatement(&state)
  let end = state.tokens[state.position - 1].range.end
  return .createView(CreateViewNode(name: viewName, columns: columns, query: Box(query), range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - DROP VIEW

private func parseDropView(_ state: inout ParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // VIEW
  var ifExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "EXISTS")
    ifExists = true
  }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .dropView(DropViewNode(name: name, ifExists: ifExists, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - CREATE INDEX

private func parseCreateIndex(_ state: inout ParserState, startRange: SourceRange, isUnique: Bool) -> SqlStatement {
  state.advance() // INDEX
  let indexName = readIdentifier(&state)
  state.expect(keyword: "ON")
  let tableName = readIdentifier(&state)
  state.expectKind(.leftParen)
  var columns: [String] = []
  repeat {
    if let col = state.identifierText() {
      columns.append(col)
      state.advance()
      // Skip optional ASC/DESC
      if state.isKeyword("ASC") || state.isKeyword("DESC") { state.advance() }
    }
  } while consumeComma(&state)
  if case .rightParen = state.currentKind { state.advance() }
  let end = state.tokens[state.position - 1].range.end
  return .createIndex(CreateIndexNode(name: indexName, tableName: tableName, columns: columns, isUnique: isUnique, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - DROP INDEX

private func parseDropIndex(_ state: inout ParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // INDEX
  var ifExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "EXISTS")
    ifExists = true
  }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .dropIndex(DropIndexNode(name: name, ifExists: ifExists, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - CREATE SCHEMA

private func parseCreateSchema(_ state: inout ParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // SCHEMA or DATABASE
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .createSchema(CreateSchemaNode(name: name, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - DROP SCHEMA

private func parseDropSchema(_ state: inout ParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // SCHEMA or DATABASE
  var ifExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "EXISTS")
    ifExists = true
  }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .dropSchema(DropSchemaNode(name: name, ifExists: ifExists, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - CREATE TRIGGER / FUNCTION / PROCEDURE

private func parseCreateProgram(_ state: inout ParserState, startRange: SourceRange, kind: ProgramKind) -> SqlStatement {
  state.advance() // TRIGGER / FUNCTION / PROCEDURE
  let name = readIdentifier(&state)
  // Consume everything until the end of the statement as a raw body
  var bodyTokens: [SqlToken] = []
  let bodyStart = state.currentToken.range.start
  while !state.isAtEnd && state.currentKind != .semicolon {
    bodyTokens.append(state.advance())
  }
  let bodyEnd = bodyTokens.last?.range.end ?? bodyStart
  let body = RawBodyNode(tokens: bodyTokens, range: SourceRange(start: bodyStart, end: bodyEnd))
  let end = bodyEnd
  return .createProgram(CreateProgramNode(kind: kind, name: name, body: body, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - GRANT Statement

private func parseGrantStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseRevokeStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseDenyStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseBeginStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // BEGIN or START
  if state.isKeyword("TRANSACTION") { state.advance() }
  if state.isKeyword("WORK") { state.advance() }
  let end = state.tokens[state.position - 1].range.end
  return .beginTransaction(BeginTransactionNode(range: SourceRange(start: start, end: end)))
}

// MARK: - COMMIT

private func parseCommitStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // COMMIT
  if state.isKeyword("TRANSACTION") { state.advance() }
  if state.isKeyword("WORK") { state.advance() }
  let end = state.tokens[state.position - 1].range.end
  return .commit(CommitNode(range: SourceRange(start: start, end: end)))
}

// MARK: - ROLLBACK

private func parseRollbackStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseSavepointStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // SAVEPOINT
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .savepoint(SavepointNode(name: name, range: SourceRange(start: start, end: end)))
}

// MARK: - RELEASE SAVEPOINT

private func parseReleaseSavepointStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // RELEASE
  if state.isKeyword("SAVEPOINT") { state.advance() }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .releaseSavepoint(ReleaseSavepointNode(name: name, range: SourceRange(start: start, end: end)))
}

// MARK: - EXPLAIN

private func parseExplainStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseUseStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // USE
  let dbName = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .use(UseNode(databaseName: dbName, range: SourceRange(start: start, end: end)))
}

// MARK: - SET

private func parseSetStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseShowStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parseDescribeStatement(_ state: inout ParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // DESCRIBE or DESC
  let tableName = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .describe(DescribeNode(tableName: tableName, range: SourceRange(start: start, end: end)))
}

// MARK: - VACUUM

private func parseVacuumStatement(_ state: inout ParserState) -> SqlStatement {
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

private func parsePragmaStatement(_ state: inout ParserState) -> SqlStatement {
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

// MARK: - Helper: Read Identifier

private func readIdentifier(_ state: inout ParserState) -> String {
  if let text = state.identifierText() {
    state.advance()
    return text
  }
  // If not an identifier, return empty and let the caller handle it
  return ""
}

// MARK: - Expression Parsing (Pratt / Precedence Climbing)

/// Precedence levels (lowest to highest)
private enum Precedence: Int, Comparable {
  case none = 0
  case or = 1
  case and = 2
  case not = 3          // unary NOT
  case isInLikeBetween = 4
  case comparison = 5
  case addition = 6
  case multiplication = 7
  case concatenation = 8
  case unary = 9
  case postfix = 10

  static func < (lhs: Precedence, rhs: Precedence) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

/// Entry point for the public parseExpression API on SqlParser.
private func parseExpressionPublic(_ state: inout ParserState) -> SqlExpression {
  return parseExpression(&state, minPrecedence: 0)
}

private func parseExpression(_ state: inout ParserState, minPrecedence: Int = 0) -> SqlExpression {
  let left = parsePrimaryExpression(&state)
  return parseExpressionContinuation(&state, left: left, minPrecedence: minPrecedence)
}

private func parseExpressionContinuation(_ state: inout ParserState, left: SqlExpression, minPrecedence: Int) -> SqlExpression {
  var left = left

  while !state.isAtEnd {
    // Check for postfix IS [NOT] NULL
    if state.isKeyword("IS") && minPrecedence <= Precedence.isInLikeBetween.rawValue {
      let startRange = expressionRange(left)
      state.advance()
      var negated = false
      if state.isKeyword("NOT") {
        negated = true
        state.advance()
      }
      if state.isKeyword("NULL") {
        state.advance()
        let endPos = state.tokens[state.position - 1].range.end
        left = .isNull(left, negated, SourceRange(start: startRange.start, end: endPos))
        continue
      }
      // IS TRUE / IS FALSE (treat as comparison)
      // Fallback: reconstruct as binary
      let rightExpr = parsePrimaryExpression(&state)
      let endPos = state.tokens[state.position - 1].range.end
      let op = negated ? "IS NOT" : "IS"
      left = .binary(left, op, rightExpr, SourceRange(start: startRange.start, end: endPos))
      continue
    }

    // Check for [NOT] IN
    if (state.isKeyword("IN") || (state.isKeyword("NOT") && isKeywordAt(state, offset: 1, keyword: "IN")))
        && minPrecedence <= Precedence.isInLikeBetween.rawValue {
      let startRange = expressionRange(left)
      var negated = false
      if state.isKeyword("NOT") {
        negated = true
        state.advance()
      }
      state.advance() // consume IN
      state.expectKind(.leftParen)

      // Check if subquery
      if state.isKeyword("SELECT") {
        let selectNode = parseSelectNode(&state)
        state.expectKind(.rightParen)
        let endPos = state.tokens[state.position - 1].range.end
        left = .inSubquery(left, Box(.select(selectNode)), negated, SourceRange(start: startRange.start, end: endPos))
      } else {
        let items = parseExpressionList(&state)
        state.expectKind(.rightParen)
        let endPos = state.tokens[state.position - 1].range.end
        left = .inList(left, items, negated, SourceRange(start: startRange.start, end: endPos))
      }
      continue
    }

    // Check for [NOT] BETWEEN
    if (state.isKeyword("BETWEEN") || (state.isKeyword("NOT") && isKeywordAt(state, offset: 1, keyword: "BETWEEN")))
        && minPrecedence <= Precedence.isInLikeBetween.rawValue {
      let startRange = expressionRange(left)
      var negated = false
      if state.isKeyword("NOT") {
        negated = true
        state.advance()
      }
      state.advance() // consume BETWEEN
      let low = parseExpression(&state, minPrecedence: Precedence.comparison.rawValue)
      state.expect(keyword: "AND")
      let high = parseExpression(&state, minPrecedence: Precedence.comparison.rawValue)
      let endPos = state.tokens[state.position - 1].range.end
      left = .between(left, low, high, negated, SourceRange(start: startRange.start, end: endPos))
      continue
    }

    // Check for [NOT] LIKE
    if (state.isKeyword("LIKE") || (state.isKeyword("NOT") && isKeywordAt(state, offset: 1, keyword: "LIKE")))
        && minPrecedence <= Precedence.isInLikeBetween.rawValue {
      let startRange = expressionRange(left)
      var negated = false
      if state.isKeyword("NOT") {
        negated = true
        state.advance()
      }
      state.advance() // consume LIKE
      let pattern = parseExpression(&state, minPrecedence: Precedence.comparison.rawValue)
      var escape: SqlExpression?
      if state.isKeyword("ESCAPE") {
        state.advance()
        escape = parseExpression(&state, minPrecedence: Precedence.comparison.rawValue)
      }
      let endPos = state.tokens[state.position - 1].range.end
      left = .like(left, pattern, escape, negated, SourceRange(start: startRange.start, end: endPos))
      continue
    }

    // Binary operators
    if let (op, prec) = infixOperator(state) {
      if prec.rawValue < minPrecedence {
        break
      }
      state.advance()
      let right = parseExpression(&state, minPrecedence: prec.rawValue + 1)
      let startRange = expressionRange(left)
      let endRange = expressionRange(right)
      left = .binary(left, op, right, SourceRange(start: startRange.start, end: endRange.end))
      continue
    }

    break
  }

  return left
}

private func isKeywordAt(_ state: ParserState, offset: Int, keyword: String) -> Bool {
  let token = state.peek(offset: offset)
  if case .keyword(let kw) = token.kind, kw == keyword {
    return true
  }
  return false
}

private func infixOperator(_ state: ParserState) -> (String, Precedence)? {
  switch state.currentKind {
    // Logical
  case .keyword(let kw) where kw == "OR":
    return ("OR", .or)
  case .keyword(let kw) where kw == "AND":
    return ("AND", .and)

    // Comparison
  case .equals:
    return ("=", .comparison)
  case .notEquals:
    return ("!=", .comparison)
  case .lessThan:
    return ("<", .comparison)
  case .greaterThan:
    return (">", .comparison)
  case .lessOrEqual:
    return ("<=", .comparison)
  case .greaterOrEqual:
    return (">=", .comparison)

    // Arithmetic
  case .plus:
    return ("+", .addition)
  case .minus:
    return ("-", .addition)
  case .asterisk:
    return ("*", .multiplication)
  case .slash:
    return ("/", .multiplication)
  case .percent:
    return ("%", .multiplication)

    // Concatenation
  case .doublePipe:
    return ("||", .concatenation)

    // Bitwise
  case .bitwiseAnd:
    return ("&", .addition)
  case .bitwiseOr:
    return ("|", .addition)
  case .bitwiseXor:
    return ("^", .addition)

    // Dialect-specific comparison operators
  case .nullSafeEquals:
    return ("<=>", .comparison)
  case .tildeAsterisk:
    return ("~*", .comparison)
  case .exclamationTilde:
    return ("!~", .comparison)
  case .exclamationTildeAsterisk:
    return ("!~*", .comparison)
  case .atGreaterThan:
    return ("@>", .comparison)
  case .lessThanAt:
    return ("<@", .comparison)
  case .questionPipe:
    return ("?|", .comparison)
  case .questionAmpersand:
    return ("?&", .comparison)

  default:
    return nil
  }
}

/// Only picks the function for the case at hand. It is on the stack once per nesting level, so anything
/// that needs locals belongs in one of the functions it calls.
private func parsePrimaryExpression(_ state: inout ParserState) -> SqlExpression {
  guard !state.isTooDeep(), state.position != state.overlyDeepEnd else { return overlyDeepExpression(&state) }

  switch state.currentKind {
  case .keyword(let name):
    switch name {
    case "NOT": return parseUnaryExpression(&state, "NOT", .not)
    case "EXISTS": return parseExistsExpression(&state)
    case "CASE": return parseCaseExpression(&state)
    case "CAST": return parseCastExpression(&state)
    case "NULL", "TRUE", "FALSE": return parseLeafExpression(&state)
    // Keywords that can be function names: COUNT, SUM, AVG, MIN, MAX, COALESCE, etc.
    default: return parseIdentifierOrFunctionCall(&state, name: name)
    }
  case .identifier(let name): return parseIdentifierOrFunctionCall(&state, name: name)
  case .minus: return parseUnaryExpression(&state, "-", .unary)
  case .plus: return parseUnaryExpression(&state, "+", .unary)
  case .tilde: return parseUnaryExpression(&state, "~", .unary)
  case .leftParen: return parseParenthesizedOrSubquery(&state)
  default: return parseLeafExpression(&state)
  }
}

private func parseUnaryExpression(_ state: inout ParserState, _ op: String, _ precedence: Precedence) -> SqlExpression {
  let start = state.advance().range.start
  let expr = parseExpression(&state, minPrecedence: precedence.rawValue)
  return .unary(op, expr, SourceRange(start: start, end: expressionRange(expr).end))
}

private func parseExistsExpression(_ state: inout ParserState) -> SqlExpression {
  let start = state.advance().range.start
  state.expectKind(.leftParen)
  let selectNode = parseSelectNode(&state)
  state.expectKind(.rightParen)
  return .exists(Box(.select(selectNode)), SourceRange(start: start, end: state.tokens[state.position - 1].range.end))
}

/// An expression without parts of its own, or the error for a token that starts none.
private func parseLeafExpression(_ state: inout ParserState) -> SqlExpression {
  let tok = state.advance()
  switch tok.kind {
  case .keyword("NULL"): return .nullLiteral(tok.range)
  case .keyword("TRUE"): return .boolLiteral(true, tok.range)
  case .keyword("FALSE"): return .boolLiteral(false, tok.range)
  case .stringLiteral(let val): return .stringLiteral(val, tok.range)
  case .integerLiteral(let val): return .integerLiteral(val, tok.range)
  case .decimalLiteral(let val): return .decimalLiteral(val, tok.range)
  case .asterisk: return .star(tok.range)
  case .questionMark: return .placeholder("?", tok.range)
  case .numberedParam(let p), .namedParam(let p): return .placeholder(p, tok.range)
  case .quotedIdentifier(let name): return parseIdentifierDotContinuation(&state, name: name, startRange: tok.range)
  default:
    state.diagnostics.append(Diagnostic.error(
      "Unexpected token '\(tok.text)' in expression",
      at: tok.range,
      code: SqlDiagnosticCode.unexpectedToken.rawValue
    ))
    return .identifier(tok.text, tok.range)
  }
}

private func parseIdentifierOrFunctionCall(_ state: inout ParserState, name: String) -> SqlExpression {
  let tok = state.advance()

  // Check for function call: name(
  if case .leftParen = state.currentKind {
    return parseFunctionCall(&state, name: name, startRange: tok.range)
  }

  return parseIdentifierDotContinuation(&state, name: name, startRange: tok.range)
}

private func parseIdentifierDotContinuation(_ state: inout ParserState, name: String, startRange: SourceRange) -> SqlExpression {
  // Check for qualified: name.column or name.*
  if case .dot = state.currentKind {
    state.advance() // consume dot
    if case .asterisk = state.currentKind {
      let starTok = state.advance()
      return .qualifiedStar(name, SourceRange(start: startRange.start, end: starTok.range.end))
    }
    if let colName = state.identifierText() {
      let colTok = state.advance()
      return .qualifiedIdentifier(name, colName, SourceRange(start: startRange.start, end: colTok.range.end))
    }
  }

  return .identifier(name, startRange)
}

private func parseFunctionCall(_ state: inout ParserState, name: String, startRange: SourceRange) -> SqlExpression {
  state.advance() // consume (

  let upperName = name.uppercased()

  // Check for aggregate functions
  let isAggregate = ["COUNT", "SUM", "AVG", "MIN", "MAX"].contains(upperName)

  // COUNT(*) special case
  if isAggregate, case .asterisk = state.currentKind {
    state.advance()
    state.expectKind(.rightParen)
    let endPos = state.tokens[state.position - 1].range.end
    return .aggregate(upperName, nil, false, SourceRange(start: startRange.start, end: endPos))
  }

  // Check for DISTINCT
  var isDistinct = false
  if state.isKeyword("DISTINCT") {
    isDistinct = true
    state.advance()
  }

  // Empty function call: func()
  if case .rightParen = state.currentKind {
    state.advance()
    let endPos = state.tokens[state.position - 1].range.end
    if isAggregate {
      return .aggregate(upperName, nil, isDistinct, SourceRange(start: startRange.start, end: endPos))
    }
    return .functionCall(upperName, [], isDistinct, SourceRange(start: startRange.start, end: endPos))
  }

  // Parse arguments
  if isAggregate && isDistinct {
    // Aggregate with DISTINCT: expect single expression
    let expr = parseExpression(&state)
    state.expectKind(.rightParen)
    let endPos = state.tokens[state.position - 1].range.end
    return .aggregate(upperName, expr, true, SourceRange(start: startRange.start, end: endPos))
  }

  if isAggregate {
    let expr = parseExpression(&state)
    // If there's a comma, it might have more args — treat as function call
    if case .comma = state.currentKind {
      var args: [SqlExpression] = [expr]
      while consumeComma(&state) {
        args.append(parseExpression(&state))
      }
      state.expectKind(.rightParen)
      let endPos = state.tokens[state.position - 1].range.end
      return .functionCall(upperName, args, false, SourceRange(start: startRange.start, end: endPos))
    }
    state.expectKind(.rightParen)
    let endPos = state.tokens[state.position - 1].range.end
    return .aggregate(upperName, expr, false, SourceRange(start: startRange.start, end: endPos))
  }

  let args = parseExpressionList(&state)
  state.expectKind(.rightParen)
  let endPos = state.tokens[state.position - 1].range.end
  return .functionCall(upperName, args, isDistinct, SourceRange(start: startRange.start, end: endPos))
}

private func parseCaseExpression(_ state: inout ParserState) -> SqlExpression {
  let startRange = state.currentToken.range
  state.advance() // consume CASE

  // Simple CASE: CASE expr WHEN val THEN result ...
  // Searched CASE: CASE WHEN condition THEN result ...
  var operand: SqlExpression?
  if !state.isKeyword("WHEN") && !state.isKeyword("END") {
    operand = parseExpression(&state)
  }

  var whenClauses: [WhenClause] = []
  while state.isKeyword("WHEN") {
    state.advance()
    let condition = parseExpression(&state)
    state.expect(keyword: "THEN")
    let result = parseExpression(&state)
    whenClauses.append(WhenClause(condition: condition, result: result))
  }

  var elseExpr: SqlExpression?
  if state.isKeyword("ELSE") {
    state.advance()
    elseExpr = parseExpression(&state)
  }

  state.expect(keyword: "END")
  let endPos = state.tokens[state.position - 1].range.end
  return .caseExpr(operand, whenClauses, elseExpr, SourceRange(start: startRange.start, end: endPos))
}

private func parseCastExpression(_ state: inout ParserState) -> SqlExpression {
  let startRange = state.currentToken.range
  state.advance() // consume CAST
  state.expectKind(.leftParen)
  let expr = parseExpression(&state)
  state.expect(keyword: "AS")
  let dataType = parseDataTypeString(&state)
  state.expectKind(.rightParen)
  let endPos = state.tokens[state.position - 1].range.end
  return .cast(expr, dataType, SourceRange(start: startRange.start, end: endPos))
}

private func parseParenthesizedOrSubquery(_ state: inout ParserState) -> SqlExpression {
  isKeywordAt(state, offset: 1, keyword: "SELECT") ? parseSubqueryExpression(&state) : parseParentheses(&state)
}

private func parseSubqueryExpression(_ state: inout ParserState) -> SqlExpression {
  let start = state.advance().range.start // consume (
  let selectNode = parseSelectNode(&state)
  state.expectKind(.rightParen)
  return .subquery(Box(.select(selectNode)), SourceRange(start: start, end: state.tokens[state.position - 1].range.end))
}

/// Counts directly nested parentheses in a loop, so their depth costs no stack.
private func parseParentheses(_ state: inout ParserState) -> SqlExpression {
  let outerDepth = state.loopedDepth
  defer { state.loopedDepth = outerDepth }
  var starts = [state.advance().range.start]
  var isTooDeep = false
  while case .leftParen = state.currentKind, !isKeywordAt(state, offset: 1, keyword: "SELECT"), !isTooDeep {
    if state.loopedDepth < maxLoopedDepth {
      state.loopedDepth += 1
      starts.append(state.advance().range.start)
    } else {
      isTooDeep = true
    }
  }

  var expr = isTooDeep ? overlyDeepExpression(&state) : parseExpression(&state)
  while let start = starts.popLast() {
    state.expectKind(.rightParen)
    expr = .parenthesized(expr, SourceRange(start: start, end: state.tokens[state.position - 1].range.end))
    if !starts.isEmpty { // this group is the first operand of the group around it
      state.loopedDepth -= 1
      expr = parseExpressionContinuation(&state, left: expr, minPrecedence: 0)
    }
  }
  return expr
}

// MARK: - Utility

private func parseExpressionList(_ state: inout ParserState) -> [SqlExpression] {
  var exprs: [SqlExpression] = []
  exprs.append(parseExpression(&state))
  while consumeComma(&state) {
    exprs.append(parseExpression(&state))
  }
  return exprs
}

private func consumeComma(_ state: inout ParserState) -> Bool {
  if case .comma = state.currentKind {
    state.advance()
    return true
  }
  return false
}

private func parseOptionalAlias(_ state: inout ParserState) -> String? {
  if state.isKeyword("AS") {
    state.advance()
    guard let alias = state.identifierText() else { return nil }
    state.advance()
    return alias
  }

  // Implicit alias (identifier not followed by clause keyword)
  if state.isIdentifierOrKeyword(), !isClauseKeyword(state) {
    let alias = state.identifierText()
    state.advance()
    return alias
  }

  return nil
}

/// Identifiers that act as clause keywords even when not reserved (dialect-dependent)
private let softClauseKeywords: Set<String> = ["LIMIT", "OFFSET"]

private let clauseKeywordSet: Set<String> = [
  "FROM", "WHERE", "GROUP", "HAVING", "ORDER", "LIMIT", "OFFSET",
  "UNION", "INTERSECT", "EXCEPT", "MINUS", "JOIN", "INNER", "LEFT", "RIGHT",
  "FULL", "CROSS", "NATURAL", "ON", "SET", "VALUES", "INTO",
  "SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP", "ALTER",
  "AND", "OR", "NOT", "IN", "BETWEEN", "LIKE", "IS", "EXISTS",
  "CASE", "WHEN", "THEN", "ELSE", "END", "AS", "ASC", "DESC",
  "PRIMARY", "KEY", "FOREIGN", "REFERENCES", "UNIQUE", "CHECK",
  "DEFAULT", "CONSTRAINT", "NULL", "TRUE", "FALSE", "CAST",
  "WITH", "RECURSIVE", "USING", "RETURNING"
]

private func isClauseKeyword(_ state: ParserState) -> Bool {
  switch state.currentKind {
  case .keyword(let kw):
    return clauseKeywordSet.contains(kw)
  case .identifier(let name):
    return softClauseKeywords.contains(name.uppercased())
  default:
    return false
  }
}

private func expressionRange(_ expr: SqlExpression) -> SourceRange {
  switch expr {
  case .identifier(_, let r): return r
  case .qualifiedIdentifier(_, _, let r): return r
  case .stringLiteral(_, let r): return r
  case .integerLiteral(_, let r): return r
  case .decimalLiteral(_, let r): return r
  case .boolLiteral(_, let r): return r
  case .nullLiteral(let r): return r
  case .binary(_, _, _, let r): return r
  case .unary(_, _, let r): return r
  case .parenthesized(_, let r): return r
  case .functionCall(_, _, _, let r): return r
  case .aggregate(_, _, _, let r): return r
  case .star(let r): return r
  case .qualifiedStar(_, let r): return r
  case .caseExpr(_, _, _, let r): return r
  case .cast(_, _, let r): return r
  case .inList(_, _, _, let r): return r
  case .inSubquery(_, _, _, let r): return r
  case .between(_, _, _, _, let r): return r
  case .like(_, _, _, _, let r): return r
  case .isNull(_, _, let r): return r
  case .exists(_, let r): return r
  case .subquery(_, let r): return r
  case .placeholder(_, let r): return r
  }
}
