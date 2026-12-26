import ParserCore

/// Only picks the function for the case at hand, as `parseWord` does. Both are on the stack once per nesting level, so anything
/// that needs locals belongs in one of the functions they call.
func parseOperand(_ state: inout SqlParserState) -> SqlExpression {
  guard !state.isTooDeep() else { return .identifier("", state.skipOverlyDeepNesting()) }
  switch state.currentKind {
  case .identifier, .keyword, .quotedIdentifier: return parseWord(&state)
  case .leftParen: return state.isQuery(at: 1) ? parseSubquery(&state) : parseParentheses(&state)
  default: return parseSign(&state) ?? parseArray(&state) ?? parseLiteral(&state)
  }
}

private func parseWord(_ state: inout SqlParserState) -> SqlExpression {
  if let expression = (wordParsers[state.word] ?? parseTypedText)(&state) { return expression }
  guard state.isName else { return missingExpression(&state) }
  let first = state.position, name = parseName(&state)
  return state.currentKind == .leftParen ? parseCall(&state, first) : name
}

/// What reads an expression that begins with a word with a meaning of its own. Nil if it is only a name there. A table and no
/// `switch`: in a debug build, each case would take stack once per nesting level.
private let wordParsers: [String: @Sendable (inout SqlParserState) -> SqlExpression?] = [
  "NOT": { parsePrefix(&$0, "NOT", .not) }, "PRIOR": parsePrefixWord, "CONNECT_BY_ROOT": parsePrefixWord, "BINARY": parsePrefixWord,
  "NULL": parseLiteral, "TRUE": parseLiteral, "FALSE": parseLiteral, "INTERVAL": parseInterval, "NEXT": parseNextValue,
  "DATE": parseTypedText, "TIME": parseTypedText, "TIMESTAMP": parseTypedText,
  "CASE": parseCase, "CAST": parseCast, "EXISTS": parseExists, "ROW": parseRow, "ARRAY": parseArray,
  "ALL": parseReservedCall, "INSERT": parseReservedCall, "UPDATE": parseReservedCall,
]

/// Consumes nothing, because the token here goes on with the statement: `SELECT a, FROM t`.
func missingExpression(_ state: inout SqlParserState) -> SqlExpression {
  state.reportMissing("an expression")
  return .identifier("", state.range(from: state.position))
}

/// Reads an operator that stands before its operand.
func parsePrefix(_ state: inout SqlParserState, _ name: String, _ level: SqlOperatorLevel) -> SqlExpression {
  let first = state.position
  state.advance()
  let operand = parseExpression(&state, level)
  return .unary(name, operand, state.range(from: first))
}

private func parseSign(_ state: inout SqlParserState) -> SqlExpression? {
  guard let (name, level) = state.prefixOperator else { return nil }
  return parsePrefix(&state, name, level)
}

private func parsePrefixWord(_ state: inout SqlParserState) -> SqlExpression? {
  let isBinary = state.isWord("BINARY") // of MySQL. The others are of Oracle.
  let isType = isBinary && state.kind(at: 1) == .leftParen // `CONVERT(BINARY(16), a)`
  guard [.ansi, isBinary ? .mysql : .oracle].contains(state.dialect), state.isPrefix, !isType else { return nil }
  return parsePrefix(&state, state.word, .sign)
}

/// Reads `NEXT VALUE FOR sequence`.
private func parseNextValue(_ state: inout SqlParserState) -> SqlExpression? {
  guard state.isWord("VALUE", at: 1), state.isWord("FOR", at: 2) else { return nil }
  let first = state.position
  state.advance(by: 3)
  let start = state.position, name = state.readName() ?? ""
  return .unary("NEXT VALUE FOR", .identifier(name, state.range(from: start)), state.range(from: first))
}

/// `a > ALL (SELECT b)`. `INSERT(a, 1, 2, 'b')` is a function in MySQL, and `UPDATE(a)` in SQL Server. But no name can be one of
/// these words.
private func parseReservedCall(_ state: inout SqlParserState) -> SqlExpression? {
  guard state.kind(at: 1) == .leftParen else { return nil }
  state.advance()
  return parseCall(&state, state.position - 1)
}

// MARK: - Literals

/// Reads an expression of one token, or a text.
private func parseLiteral(_ state: inout SqlParserState) -> SqlExpression {
  let token = state.currentToken
  if case .stringLiteral = token.kind { return parseText(&state) }
  let literal: SqlExpression? = switch token.kind {
  case .integerLiteral(let text): .integerLiteral(text, token.range)
  case .decimalLiteral(let text): .decimalLiteral(text, token.range)
  case .hexLiteral(let text): .hexLiteral(text, token.range)
  case .bitLiteral(let text): .bitLiteral(text, token.range)
  case .questionMark: .placeholder("?", token.range)
  case .numberedParam(let name), .namedParam(let name): .placeholder(name, token.range)
  case .keyword("NULL"): .nullLiteral(token.range)
  case .keyword("TRUE"): .boolLiteral(true, token.range)
  case .keyword("FALSE"): .boolLiteral(false, token.range)
  default: nil
  }
  guard let literal else { return missingExpression(&state) }
  state.advance()
  return literal
}

/// Reads a text, and the texts behind it that go on with it: all in MySQL, and those on a new line in the other dialects.
/// In SQLite and SQL Server, the second one is an alias.
private func parseText(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position
  var text = ""
  while case .stringLiteral(let part) = state.currentKind {
    let isJoined = state.dialect == .mysql || state.isFirstInLine() && state.dialect != .sqlite && state.dialect != .sqlServer
    guard state.position == first || isJoined else { break }
    text += part
    state.advance()
  }
  return .stringLiteral(text, state.range(from: first))
}

/// Reads a text with its type before it: `DATE '2020-01-01'`. Nil if there is no text, or if it is an alias: `DATE(a) 'b'`. In
/// PostgreSQL any type can stand there, and in MySQL also the alphabet of the text: `_utf8mb4'x'`.
private func parseTypedText(_ state: inout SqlParserState) -> SqlExpression? {
  let first = state.position, word = state.word
  guard ["DATE", "TIME", "TIMESTAMP"].contains(word) || state.dialect == .postgresql || state.dialect == .mysql && word.hasPrefix("_")
  else { return nil }
  let length = state.typeLength
  guard state.isName, case .stringLiteral = state.kind(at: length) else { return nil }
  if state.kind(at: 1) == .leftParen {
    guard case .integerLiteral = state.kind(at: 2) else { return nil }
  }
  let type = state.readType(length: length), text = parseText(&state)
  return .cast(text, type, state.range(from: first))
}

/// Whether `INTERVAL` is no name here: a text follows or, in standard SQL and MySQL, any value with a unit behind it.
private func isInterval(_ state: SqlParserState) -> Bool {
  if case .stringLiteral = state.kind(at: 1) { return true }
  var offset = 1, isBehindOperand = false
  guard state.dialect == .ansi || state.dialect == .mysql, state.isOperand(at: offset) else { return false }
  for _ in 0..<20 { // The value is short. Without a limit, a long sum of columns with this name would take very long.
    switch state.kind(at: offset) {
    case .comma, .rightParen, .rightBracket, .semicolon, .batchSeparator, .eof: return false
    case .identifier, .keyword:
      if isBehindOperand && state.unitLength(at: offset) > 0 { return true }
      guard state.isName(at: offset) && !state.isWord("INTERVAL", at: offset) || state.isWord("NULL", at: offset) else { return false }
      isBehindOperand = true
    default:
      isBehindOperand = state.isOperand(at: offset) && ![.plus, .minus, .tilde].contains(state.kind(at: offset))
    }
    offset += max(state.groupLength(at: offset), 1)
  }
  return false
}

/// Reads `INTERVAL '1-2' YEAR TO MONTH`, `INTERVAL 1 DAY` or `INTERVAL '1 day'`.
private func parseInterval(_ state: inout SqlParserState) -> SqlExpression? {
  guard isInterval(state) else { return parseTypedText(&state) } // `INTERVAL(3) '1 day'` in PostgreSQL
  let first = state.position
  state.advance()
  var isText = false
  if case .stringLiteral = state.currentKind { isText = true } // Then `+ a` is not a part of the value.
  let value = isText ? parseText(&state) : parseExpression(&state), length = state.unitLength(at: 0)
  return .interval(value, length > 0 ? state.readType(length: length) : nil, state.range(from: first))
}

// MARK: - Groups

private func parseSubquery(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position, group = state.openGroup(), query = parseQuery(&state)
  state.closeGroup(group)
  return .subquery(query, state.range(from: first))
}

/// Reads `(a)`, or `(a, b)` as a row. Counts directly nested parentheses in a loop, so their depth costs no stack.
private func parseParentheses(_ state: inout SqlParserState) -> SqlExpression {
  var groups: [Int] = []
  while state.currentKind == .leftParen, !state.isQuery(at: 1), !state.isTooDeep() {
    groups.append(state.position)
    state.depth += 1
    state.advance()
  }
  var expression = parseExpression(&state)
  while let first = groups.popLast() {
    var items = [expression]
    while state.skip(.comma) { items.append(parseExpression(&state)) }
    state.closeGroup(first)
    expression = items.count > 1 ? .row(items, state.range(from: first)) : .parenthesized(expression, state.range(from: first))
    state.depth -= 1
    state.height += 1
    if !groups.isEmpty { expression = parseOperators(&state, behind: expression, .assignment) } // the first operand in the group around it
  }
  return expression
}

/// Reads `ROW(a, b)`.
private func parseRow(_ state: inout SqlParserState) -> SqlExpression? {
  guard state.kind(at: 1) == .leftParen else { return nil }
  let first = state.position
  state.advance()
  let group = state.openGroup(), items = state.currentKind == .rightParen ? [] : parseExpressionList(&state)
  state.closeGroup(group)
  return .row(items, state.range(from: first))
}

/// Reads `ARRAY[a, b]`, or `[a, b]` inside of one.
private func parseArray(_ state: inout SqlParserState) -> SqlExpression? {
  let first = state.position
  guard state.kind(at: state.isWord("ARRAY") ? 1 : 0) == .leftBracket else { return nil }
  _ = state.skipWord("ARRAY")
  let group = state.position
  state.advance()
  let items = state.currentKind == .rightBracket ? [] : parseExpressionList(&state)
  state.closeGroup(group)
  return .array(items, state.range(from: first))
}

private func parseExists(_ state: inout SqlParserState) -> SqlExpression? {
  guard state.kind(at: 1) == .leftParen else { return nil }
  let first = state.position
  state.advance()
  let group = state.openGroup(), query = parseQuery(&state)
  state.closeGroup(group)
  return .exists(query, state.range(from: first))
}

private func parseCast(_ state: inout SqlParserState) -> SqlExpression? {
  guard state.kind(at: 1) == .leftParen else { return nil }
  let first = state.position
  state.advance()
  let group = state.openGroup(), value = parseExpression(&state)
  state.expectWord("AS")
  let type = state.readType()
  state.closeGroup(group)
  return .cast(value, type, state.range(from: first))
}

// MARK: - CASE

private func parseCase(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position
  state.advance()
  let operand = state.isWord("WHEN") || state.isWord("END") ? nil : parseExpression(&state)
  var clauses: [WhenClause] = []
  while state.skipWord("WHEN") {
    let condition = parseExpression(&state)
    state.expectWord("THEN")
    clauses.append(WhenClause(condition: condition, result: parseCaseResult(&state)))
  }
  if clauses.isEmpty { state.reportMissing("'WHEN'") }
  let otherwise = state.skipWord("ELSE") ? parseCaseResult(&state) : nil
  state.expectWord("END")
  return .caseExpr(operand, clauses, otherwise, state.range(from: first))
}

/// Elsewhere, `end` can be the name of a column.
private func parseCaseResult(_ state: inout SqlParserState) -> SqlExpression {
  state.isWord("END") ? missingExpression(&state) : parseExpression(&state)
}
