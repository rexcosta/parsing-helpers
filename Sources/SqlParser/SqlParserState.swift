import ParserCore

// MARK: - Parser State

/// How deep parentheses and set operations may nest. They are read in loops, so they cost no stack to
/// parse, but freeing the resulting tree does: about 400 KB for 1,000 set operations.
let maxLoopedDepth = 1_000

/// The stack that each of these levels takes away from all other nesting, in bytes, so that a result with
/// both can still be freed on a `Task` thread.
private let stackPerLoopedLevel = 256

/// Keep this small. Helpers take it by value, so it is on the stack several times per nesting level: one more
/// `Bool` took up to a third of the nesting depth away in a release build.
struct SqlParserState {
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

func overlyDeepExpression(_ state: inout SqlParserState) -> SqlExpression {
  .identifier("", state.skipOverlyDeepNesting())
}

func overlyDeepSelect(_ state: inout SqlParserState) -> SelectNode {
  SelectNode(columns: [], range: state.skipOverlyDeepNesting())
}

func overlyDeepStatement(_ state: inout SqlParserState) -> SqlStatement {
  let first = state.position
  let range = state.skipOverlyDeepNesting()
  if state.position == first { state.advance() } // or `parseStatementList` would never end
  let skipped = Array(state.tokens[first..<state.position])
  return .error(ErrorNode(rawTokens: skipped, range: range, expectedKinds: [], diagnostic: overlyDeepDiagnostic(at: range)))
}

// MARK: - Helper: Read Identifier

func readIdentifier(_ state: inout SqlParserState) -> String {
  if let text = state.identifierText() {
    state.advance()
    return text
  }
  // If not an identifier, return empty and let the caller handle it
  return ""
}

// MARK: - Utility

func parseExpressionList(_ state: inout SqlParserState) -> [SqlExpression] {
  var exprs: [SqlExpression] = []
  exprs.append(parseExpression(&state))
  while consumeComma(&state) {
    exprs.append(parseExpression(&state))
  }
  return exprs
}

func consumeComma(_ state: inout SqlParserState) -> Bool {
  if case .comma = state.currentKind {
    state.advance()
    return true
  }
  return false
}

func parseOptionalAlias(_ state: inout SqlParserState) -> String? {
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

func isClauseKeyword(_ state: SqlParserState) -> Bool {
  switch state.currentKind {
  case .keyword(let kw):
    return clauseKeywordSet.contains(kw)
  case .identifier(let name):
    return softClauseKeywords.contains(name.uppercased())
  default:
    return false
  }
}

func expressionRange(_ expr: SqlExpression) -> SourceRange {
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
