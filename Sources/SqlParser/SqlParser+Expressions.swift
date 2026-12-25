import ParserCore

func parseExpressionList(_ state: inout SqlParserState) -> [SqlExpression] {
  var expressions: [SqlExpression] = []
  repeat { expressions.append(parseExpression(&state)) } while state.skip(.comma)
  return expressions
}

/// An expression up to the end of the text, for `SqlParser.parseExpression`.
func parseWholeExpression(_ state: inout SqlParserState) -> SqlExpression {
  let expression = parseExpression(&state)
  if !state.isAtEnd { state.reportUnexpected() }
  return expression
}

func parseExpression(_ state: inout SqlParserState) -> SqlExpression { parseExpression(&state, .assignment) }

/// An expression without `AND`, comparisons and tests, for places where such a word goes on with something else:
/// `DEFAULT 1 NOT NULL`, `BETWEEN 1 PRECEDING AND CURRENT ROW`.
func parseValue(_ state: inout SqlParserState) -> SqlExpression { parseExpression(&state, .bitOr) }

/// - Parameter lowest: An operator that binds less than this one is not a part of the expression.
func parseExpression(_ state: inout SqlParserState, _ lowest: SqlOperatorLevel) -> SqlExpression {
  let height = state.height
  state.depth += 1
  state.height = 0
  let left = parseOperand(&state)
  state.height += 1
  let expression = parseOperators(&state, behind: left, lowest)
  state.depth -= 1
  state.height = max(height, state.height)
  return expression
}

/// Reads the operators behind `left` with their other operands.
func parseOperators(_ state: inout SqlParserState, behind left: SqlExpression, _ lowest: SqlOperatorLevel) -> SqlExpression {
  var left = left
  while let next = state.infixOperator, next.level.rawValue >= lowest.rawValue {
    left = (operatorParsers[next.positiveName] ?? parseChain)(&state, next, left)
    state.height += 1
    left = state.skipOverlyDeepTree(left)
  }
  return left
}

/// What reads an operator with its other operands. All that are not here have one more operand and nothing else. A table and
/// no `switch`: in a debug build, each case would take stack once per nesting level.
private let operatorParsers: [String: @Sendable (inout SqlParserState, SqlInfixOperator, SqlExpression) -> SqlExpression] = [
  "IS NULL": parseIsNull, "ISNULL": parseIsNull, "IS NOT NULL": parseIsNull, "NOTNULL": parseIsNull, "NULL": parseIsNull,
  "IN": parseIn, "BETWEEN": parseBetween, "LIKE": parsePattern, "ILIKE": parsePattern, "SIMILAR TO": parsePattern, "GLOB": parsePattern,
  "MATCH": parsePattern, "REGEXP": parsePattern, "RLIKE": parsePattern, "AGAINST": parseAgainst, "COLLATE": parseCollation,
  "::": parseCastSign, "[": parseElement, ".": parsePart, "OPERATOR": parseOperatorOfSchema,
]

// MARK: - Operators between two operands

/// Reads `a + b`, or `a OR b OR c …` up to the last operand of this operator. The tree goes from left to right. Only a long
/// chain of an operator that takes any order becomes a balanced tree, so its length does not matter.
private func parseChain(_ state: inout SqlParserState, _ next: SqlInfixOperator, _ first: SqlExpression) -> SqlExpression {
  let name = next.name, level = state.operandLevel(behind: next)
  let isAnyOrder = name == "AND" || name == "OR" || name == "||", position = state.position
  var operands = [first]
  repeat {
    state.advance(by: next.length)
    operands.append(parseExpression(&state, level))
  } while isAnyOrder && state.infixOperator?.name == name
  reportOldOrUseless(&state, name, at: position, first, operands[1])
  guard operands.count > 100 else {
    state.height += operands.count - 2
    return operands.dropFirst().reduce(first) { .binary($0, name, $1, SourceRange(start: first.range.start, end: $1.range.end)) }
  }
  state.height += Int.bitWidth - operands.count.leadingZeroBitCount
  return balancedTree(operands[...], name)
}

private func balancedTree(_ operands: ArraySlice<SqlExpression>, _ name: String) -> SqlExpression {
  guard let first = operands.first, let last = operands.last, operands.count > 1 else { return operands[operands.startIndex] }
  let middle = operands.startIndex + operands.count / 2
  let range = SourceRange(start: first.range.start, end: last.range.end)
  return .binary(balancedTree(operands[..<middle], name), name, balancedTree(operands[middle...], name), range)
}

/// Reads `a OPERATOR(public.=) b`, the `=` of a schema in PostgreSQL.
private func parseOperatorOfSchema(_ state: inout SqlParserState, _ next: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  let first = state.position
  state.advance(by: next.length)
  let name = "OPERATOR" + state.tokens(from: first + 1).map(\.text).joined()
  let right = parseExpression(&state, state.operandLevel(behind: next))
  return .binary(left, name, right, state.range(with: left))
}

/// Warns of `a = NULL`, unless it sets a variable, and of the comparisons that only SQL Server has.
private func reportOldOrUseless(
  _ state: inout SqlParserState, _ name: String, at position: Int, _ left: SqlExpression, _ right: SqlExpression
) {
  switch (name, left, right) {
  case ("=", .placeholder, _), ("!=", .placeholder, _): break
  case ("=", .nullLiteral, _), ("=", _, .nullLiteral): state.warn(.nullComparisonWarning, at: position) { "'\($0) NULL' is never true; use 'IS NULL'" }
  case ("!=", .nullLiteral, _), ("!=", _, .nullLiteral): state.warn(.nullComparisonWarning, at: position) { "'\($0) NULL' is never true; use 'IS NOT NULL'" }
  case ("!<", _, _): state.warn(.deprecatedSyntax, at: position) { "'\($0)' is deprecated; use '>='" }
  case ("!>", _, _): state.warn(.deprecatedSyntax, at: position) { "'\($0)' is deprecated; use '<='" }
  default: break
  }
}

private func parseCollation(_ state: inout SqlParserState, _: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  state.advance()
  let first = state.position, name = state.readName() ?? ""
  return .binary(left, "COLLATE", .identifier(name, state.range(from: first)), state.range(with: left))
}

// MARK: - Tests

private func parseIsNull(_ state: inout SqlParserState, _ next: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  state.advance(by: next.length)
  return .isNull(left, next.name.contains("NOT"), state.range(with: left))
}

private func parseIn(_ state: inout SqlParserState, _ next: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  switch state.kind(at: next.length) {
  case .identifier, .keyword, .quotedIdentifier, .stringLiteral, .questionMark, .numberedParam, .namedParam:
    if state.isOperand(at: next.length) { return parseChain(&state, next, left) } // `a IN t` in SQLite, `POSITION(a IN b)`
  default: break
  }
  state.advance(by: next.length)
  let group = state.openGroup()
  if state.isQuery() {
    let query = parseQuery(&state)
    state.closeGroup(group)
    return .inSubquery(left, query, next.isNegated, state.range(with: left))
  }
  let items = state.currentKind == .rightParen ? [] : parseExpressionList(&state)
  state.closeGroup(group)
  return .inList(left, items, next.isNegated, state.range(with: left))
}

private func parseBetween(_ state: inout SqlParserState, _ next: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  state.advance(by: next.length)
  let low = parseExpression(&state, next.level.next)
  state.expectWord("AND")
  let high = parseExpression(&state, next.level.next)
  return .between(left, low, high, next.isNegated, state.range(with: left))
}

private func parsePattern(_ state: inout SqlParserState, _ next: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  state.advance(by: next.length)
  let pattern = parseExpression(&state, next.level.next)
  let escape = state.skipWord("ESCAPE") ? parseExpression(&state, next.level.next) : nil
  let name = next.positiveName, range = state.range(with: left)
  return name == "LIKE"
    ? .like(left, pattern, escape, next.isNegated, range) : .pattern(left, name, pattern, escape, next.isNegated, range)
}

/// Reads `AGAINST ('words' IN BOOLEAN MODE)` behind `MATCH (a, b)`. The mode becomes a part of the operator.
private func parseAgainst(_ state: inout SqlParserState, _: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  state.advance()
  let group = state.openGroup(), pattern = parseValue(&state)
  var name = "AGAINST"
  while !state.word.isEmpty { name += " " + state.advance().text.uppercased() }
  state.closeGroup(group)
  return .pattern(left, name, pattern, nil, false, state.range(with: left))
}

// MARK: - Parts of a value

/// Reads `::int`.
private func parseCastSign(_ state: inout SqlParserState, _: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  state.advance()
  return .cast(left, state.readType(length: state.typeLength), state.range(with: left))
}

/// Reads `[1]`, or a slice such as `[1:2]`.
private func parseElement(_ state: inout SqlParserState, _: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  let group = state.position, colon = SqlTokenKind.otherOperator(":")
  state.advance()
  let first = state.currentKind == colon ? nil : parseExpression(&state), isSlice = state.skip(colon)
  let last = isSlice && state.currentKind != .rightBracket ? parseExpression(&state) : nil
  state.closeGroup(group)
  guard let first, !isSlice else { return .slice(left, first, last, state.range(with: left)) }
  return .element(left, first, state.range(with: left))
}

/// Reads `.b`, `.*` or `.f(c)` behind something that is no name.
private func parsePart(_ state: inout SqlParserState, _: SqlInfixOperator, _ left: SqlExpression) -> SqlExpression {
  state.advance()
  let first = state.position, right: SqlExpression
  if state.skip(.asterisk) {
    right = .star(state.range(from: first))
  } else {
    let name = state.readNameBehindDot(of: "")
    right = state.currentKind == .leftParen ? parseCall(&state, first) : .identifier(name, state.range(from: first))
  }
  return .binary(left, ".", right, state.range(with: left))
}
