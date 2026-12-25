import ParserCore

// MARK: - Operators

/// How tightly an operator binds, from the loosest to the tightest.
private enum Precedence: Int {
  case or = 1
  case and
  case not
  case isInLikeBetween
  case comparison
  case addition
  case multiplication
  case concatenation
  case sign
}

/// The operator between two operands that stands here.
private func infixOperator(_ state: SqlParserState) -> (String, Precedence)? {
  switch state.currentKind {
  case .keyword, .identifier: state.isWord("OR") ? ("OR", .or) : state.isWord("AND") ? ("AND", .and) : nil
  case .equals: ("=", .comparison)
  case .notEquals: ("!=", .comparison)
  case .lessThan: ("<", .comparison)
  case .greaterThan: (">", .comparison)
  case .lessOrEqual: ("<=", .comparison)
  case .greaterOrEqual: (">=", .comparison)
  case .plus: ("+", .addition)
  case .minus: ("-", .addition)
  case .asterisk: ("*", .multiplication)
  case .slash: ("/", .multiplication)
  case .percent: ("%", .multiplication)
  case .doublePipe: ("||", .concatenation)
  case .bitwiseAnd: ("&", .addition)
  case .bitwiseOr: ("|", .addition)
  case .bitwiseXor: ("^", .addition)
  case .nullSafeEquals: ("<=>", .comparison)
  case .tildeAsterisk: ("~*", .comparison)
  case .exclamationTilde: ("!~", .comparison)
  case .exclamationTildeAsterisk: ("!~*", .comparison)
  case .atGreaterThan: ("@>", .comparison)
  case .lessThanAt: ("<@", .comparison)
  case .questionPipe: ("?|", .comparison)
  case .questionAmpersand: ("?&", .comparison)
  default: nil
  }
}

// MARK: - Expressions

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

func parseExpression(_ state: inout SqlParserState) -> SqlExpression { parseExpression(&state, .or) }

/// - Parameter lowest: An operator that binds less than this one is not a part of the expression.
private func parseExpression(_ state: inout SqlParserState, _ lowest: Precedence) -> SqlExpression {
  let height = state.height
  state.depth += 1
  state.height = 0
  let left = parsePrimaryExpression(&state)
  state.height += 1
  let expression = parseOperators(&state, behind: left, lowest)
  state.depth -= 1
  state.height = max(height, state.height)
  return expression
}

/// Reads the operators behind `left` with their other operands.
private func parseOperators(_ state: inout SqlParserState, behind left: SqlExpression, _ lowest: Precedence) -> SqlExpression {
  var left = left
  while true {
    if let (name, precedence) = infixOperator(state) {
      guard precedence.rawValue >= lowest.rawValue else { return left }
      left = parseChain(&state, left, name, precedence)
    } else if let test = lowest.rawValue <= Precedence.isInLikeBetween.rawValue ? parseTest(&state, of: left) : nil {
      left = test
      state.height += 1
    } else {
      return left
    }
    left = state.skipOverlyDeepTree(left)
  }
}

/// Reads `a + b`, or `a OR b OR c …` up to the last operand of this operator. The tree goes from left to right. Only a long
/// chain of an operator that takes any order becomes a balanced tree, so its length does not matter.
private func parseChain(_ state: inout SqlParserState, _ first: SqlExpression, _ name: String, _ precedence: Precedence) -> SqlExpression {
  var operands = [first]
  let next = Precedence(rawValue: precedence.rawValue + 1) ?? .sign, isAnyOrder = name == "AND" || name == "OR" || name == "||"
  repeat {
    state.advance()
    operands.append(parseExpression(&state, next))
  } while isAnyOrder && infixOperator(state)?.0 == name
  guard operands.count > 100 else {
    state.height += operands.count - 1
    return operands.dropFirst().reduce(first) { .binary($0, name, $1, SourceRange(start: first.range.start, end: $1.range.end)) }
  }
  state.height += Int.bitWidth - operands.count.leadingZeroBitCount
  return balancedTree(operands[...], name)
}

private func balancedTree(_ operands: ArraySlice<SqlExpression>, _ name: String) -> SqlExpression {
  guard let first = operands.first, let last = operands.last, operands.count > 1 else { return operands[operands.startIndex] }
  let middle = operands.startIndex + (operands.count + 1) / 2
  let range = SourceRange(start: first.range.start, end: last.range.end)
  return .binary(balancedTree(operands[..<middle], name), name, balancedTree(operands[middle...], name), range)
}

/// Reads `IS …`, `[NOT] IN …`, `[NOT] BETWEEN …` or `[NOT] LIKE …`. Nil if none of them stands here.
private func parseTest(_ state: inout SqlParserState, of left: SqlExpression) -> SqlExpression? {
  if state.skipWord("IS") { return parseIs(&state, left) }
  let isNegated = state.isWord("NOT")
  let word = isNegated ? state.word(at: 1) : state.word
  guard word == "IN" || word == "BETWEEN" || word == "LIKE" else { return nil }
  if isNegated { state.advance() }
  state.advance()
  return switch word {
  case "IN": parseIn(&state, left, isNegated)
  case "BETWEEN": parseBetween(&state, left, isNegated)
  default: parseLike(&state, left, isNegated)
  }
}

private func parseIs(_ state: inout SqlParserState, _ left: SqlExpression) -> SqlExpression {
  let isNegated = state.skipWord("NOT")
  if state.skipWord("NULL") { return .isNull(left, isNegated, SourceRange(start: left.range.start, end: state.lastEnd)) }
  let right = parsePrimaryExpression(&state)
  return .binary(left, isNegated ? "IS NOT" : "IS", right, SourceRange(start: left.range.start, end: state.lastEnd))
}

private func parseIn(_ state: inout SqlParserState, _ left: SqlExpression, _ isNegated: Bool) -> SqlExpression {
  let group = state.openGroup()
  if state.isWord("SELECT") {
    let query = parseQuery(&state)
    state.closeGroup(group)
    return .inSubquery(left, query, isNegated, SourceRange(start: left.range.start, end: state.lastEnd))
  }
  let items = parseExpressionList(&state)
  state.closeGroup(group)
  return .inList(left, items, isNegated, SourceRange(start: left.range.start, end: state.lastEnd))
}

private func parseBetween(_ state: inout SqlParserState, _ left: SqlExpression, _ isNegated: Bool) -> SqlExpression {
  let low = parseExpression(&state, .comparison)
  state.expectWord("AND")
  let high = parseExpression(&state, .comparison)
  return .between(left, low, high, isNegated, SourceRange(start: left.range.start, end: state.lastEnd))
}

private func parseLike(_ state: inout SqlParserState, _ left: SqlExpression, _ isNegated: Bool) -> SqlExpression {
  let pattern = parseExpression(&state, .comparison)
  let escape = state.skipWord("ESCAPE") ? parseExpression(&state, .comparison) : nil
  return .like(left, pattern, escape, isNegated, SourceRange(start: left.range.start, end: state.lastEnd))
}

// MARK: - Operands

/// Only picks the function for the case at hand. It is on the stack once per nesting level, so anything
/// that needs locals belongs in one of the functions it calls.
private func parsePrimaryExpression(_ state: inout SqlParserState) -> SqlExpression {
  guard !state.isTooDeep() else { return .identifier("", state.skipOverlyDeepNesting()) }
  switch state.currentKind {
  case .identifier, .keyword, .quotedIdentifier: return parseWord(&state)
  case .minus: return parseSign(&state, "-", .sign)
  case .plus: return parseSign(&state, "+", .sign)
  case .tilde: return parseSign(&state, "~", .sign)
  case .leftParen: return state.isWord("SELECT", at: 1) ? parseSubquery(&state) : parseParentheses(&state)
  default: return parseLiteral(&state)
  }
}

/// What begins with a word: a name, a call, or one of the few words with a meaning of their own.
private func parseWord(_ state: inout SqlParserState) -> SqlExpression {
  switch state.word {
  case "NOT": parseSign(&state, "NOT", .not)
  case "CASE": parseCase(&state)
  case "CAST" where state.kind(at: 1) == .leftParen: parseCast(&state)
  case "EXISTS" where state.kind(at: 1) == .leftParen: parseExists(&state)
  case "NULL", "TRUE", "FALSE": parseLiteral(&state)
  case "INSERT", "UPDATE": state.kind(at: 1) == .leftParen ? parseNameOrCall(&state) : missingExpression(&state) // functions of MySQL and T-SQL
  default: state.isName ? parseNameOrCall(&state) : missingExpression(&state)
  }
}

/// Consumes nothing, because the token here goes on with the statement: `SELECT a, FROM t`.
private func missingExpression(_ state: inout SqlParserState) -> SqlExpression {
  state.reportMissing("an expression")
  return .identifier("", state.range(from: state.position))
}

/// Reads an operator that stands before its operand.
private func parseSign(_ state: inout SqlParserState, _ name: String, _ precedence: Precedence) -> SqlExpression {
  let first = state.position
  state.advance()
  let operand = parseExpression(&state, precedence)
  return .unary(name, operand, state.range(from: first))
}

/// Reads an expression of one token.
private func parseLiteral(_ state: inout SqlParserState) -> SqlExpression {
  let token = state.currentToken
  let literal: SqlExpression? = switch token.kind {
  case .stringLiteral(let text): .stringLiteral(text, token.range)
  case .integerLiteral(let text): .integerLiteral(text, token.range)
  case .decimalLiteral(let text): .decimalLiteral(text, token.range)
  case .asterisk: .star(token.range)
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

/// Reads `a`, `a.b`, `a.b.c`, `a.*`, or a call such as `a.f(b)`.
private func parseNameOrCall(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position
  var table = "", name = state.readColumnName() ?? ""
  while state.skip(.dot) {
    table += (table.isEmpty ? "" : ".") + quotedPart(name)
    if state.skip(.asterisk) { return .qualifiedStar(table, state.range(from: first)) }
    name = state.readNameBehindDot(of: table)
  }
  if state.currentKind == .leftParen { return parseCall(&state, first) }
  return table.isEmpty ? .identifier(name, state.range(from: first)) : .qualifiedIdentifier(table, name, state.range(from: first))
}

private let aggregates: Set = ["COUNT", "SUM", "AVG", "MIN", "MAX"]

/// Reads the arguments of the function whose name begins at `first`.
private func parseCall(_ state: inout SqlParserState, _ first: Int) -> SqlExpression {
  let name = state.functionName(from: first), group = state.openGroup()
  let isAggregate = aggregates.contains(name)
  if isAggregate && state.kind(at: 1) == .rightParen && state.skip(.asterisk) {
    state.closeGroup(group)
    return .aggregate(name, nil, false, state.range(from: first))
  }
  let isDistinct = state.skipWord("DISTINCT")
  let arguments = state.currentKind == .rightParen ? [] : parseExpressionList(&state)
  state.closeGroup(group)
  return isAggregate && arguments.count < 2
    ? .aggregate(name, arguments.first, isDistinct, state.range(from: first))
    : .functionCall(name, arguments, isDistinct, state.range(from: first))
}

private func parseExists(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position
  state.advance()
  let group = state.openGroup(), query = parseQuery(&state)
  state.closeGroup(group)
  return .exists(query, state.range(from: first))
}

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

private func parseCast(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position
  state.advance()
  let group = state.openGroup(), value = parseExpression(&state)
  state.expectWord("AS")
  let type = parseTypeName(&state)
  state.closeGroup(group)
  return .cast(value, type, state.range(from: first))
}

private func parseSubquery(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position, group = state.openGroup(), query = parseQuery(&state)
  state.closeGroup(group)
  return .subquery(query, state.range(from: first))
}

/// Counts directly nested parentheses in a loop, so their depth costs no stack.
private func parseParentheses(_ state: inout SqlParserState) -> SqlExpression {
  var groups: [Int] = []
  while state.currentKind == .leftParen, !state.isWord("SELECT", at: 1), !state.isTooDeep() {
    groups.append(state.position)
    state.depth += 1
    state.advance()
  }
  var expression = parseExpression(&state)
  while let first = groups.popLast() {
    state.closeGroup(first)
    expression = .parenthesized(expression, state.range(from: first))
    state.depth -= 1
    state.height += 1
    if !groups.isEmpty { expression = parseOperators(&state, behind: expression, .or) } // the first operand in the group around it
  }
  return expression
}
