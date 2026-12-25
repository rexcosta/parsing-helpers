import ParserCore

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
func parseExpressionPublic(_ state: inout SqlParserState) -> SqlExpression {
  return parseExpression(&state, minPrecedence: 0)
}

func parseExpression(_ state: inout SqlParserState, minPrecedence: Int = 0) -> SqlExpression {
  let left = parsePrimaryExpression(&state)
  return parseExpressionContinuation(&state, left: left, minPrecedence: minPrecedence)
}

func parseExpressionContinuation(_ state: inout SqlParserState, left: SqlExpression, minPrecedence: Int) -> SqlExpression {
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

private func isKeywordAt(_ state: SqlParserState, offset: Int, keyword: String) -> Bool {
  let token = state.peek(offset: offset)
  if case .keyword(let kw) = token.kind, kw == keyword {
    return true
  }
  return false
}

private func infixOperator(_ state: SqlParserState) -> (String, Precedence)? {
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
private func parsePrimaryExpression(_ state: inout SqlParserState) -> SqlExpression {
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

private func parseUnaryExpression(_ state: inout SqlParserState, _ op: String, _ precedence: Precedence) -> SqlExpression {
  let start = state.advance().range.start
  let expr = parseExpression(&state, minPrecedence: precedence.rawValue)
  return .unary(op, expr, SourceRange(start: start, end: expressionRange(expr).end))
}

private func parseExistsExpression(_ state: inout SqlParserState) -> SqlExpression {
  let start = state.advance().range.start
  state.expectKind(.leftParen)
  let selectNode = parseSelectNode(&state)
  state.expectKind(.rightParen)
  return .exists(Box(.select(selectNode)), SourceRange(start: start, end: state.tokens[state.position - 1].range.end))
}

/// An expression without parts of its own, or the error for a token that starts none.
private func parseLeafExpression(_ state: inout SqlParserState) -> SqlExpression {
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

private func parseIdentifierOrFunctionCall(_ state: inout SqlParserState, name: String) -> SqlExpression {
  let tok = state.advance()

  // Check for function call: name(
  if case .leftParen = state.currentKind {
    return parseFunctionCall(&state, name: name, startRange: tok.range)
  }

  return parseIdentifierDotContinuation(&state, name: name, startRange: tok.range)
}

private func parseIdentifierDotContinuation(_ state: inout SqlParserState, name: String, startRange: SourceRange) -> SqlExpression {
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

private func parseFunctionCall(_ state: inout SqlParserState, name: String, startRange: SourceRange) -> SqlExpression {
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

private func parseCaseExpression(_ state: inout SqlParserState) -> SqlExpression {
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

private func parseCastExpression(_ state: inout SqlParserState) -> SqlExpression {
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

private func parseParenthesizedOrSubquery(_ state: inout SqlParserState) -> SqlExpression {
  isKeywordAt(state, offset: 1, keyword: "SELECT") ? parseSubqueryExpression(&state) : parseParentheses(&state)
}

private func parseSubqueryExpression(_ state: inout SqlParserState) -> SqlExpression {
  let start = state.advance().range.start // consume (
  let selectNode = parseSelectNode(&state)
  state.expectKind(.rightParen)
  return .subquery(Box(.select(selectNode)), SourceRange(start: start, end: state.tokens[state.position - 1].range.end))
}

/// Counts directly nested parentheses in a loop, so their depth costs no stack.
private func parseParentheses(_ state: inout SqlParserState) -> SqlExpression {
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
