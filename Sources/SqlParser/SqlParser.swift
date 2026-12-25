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
    var state = SqlParserState(tokens: tokens, diagnostics: lexer.diagnostics)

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
    var state = SqlParserState(tokens: tokens, diagnostics: lexer.diagnostics)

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

// MARK: - Statement Keywords (for error recovery)

let statementKeywords: Set<String> = [
  "SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "ALTER", "DROP",
  "TRUNCATE", "GRANT", "REVOKE", "DENY", "BEGIN", "START", "COMMIT", "ROLLBACK",
  "SAVEPOINT", "RELEASE", "WITH", "MERGE", "EXPLAIN", "USE", "SET", "SHOW",
  "DESCRIBE", "DESC", "CALL", "EXECUTE", "EXEC", "VACUUM", "PRAGMA"
]

// MARK: - Statement List Parsing

func parseStatementList(_ state: inout SqlParserState) -> [SqlStatement] {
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

func parseStatement(_ state: inout SqlParserState) -> SqlStatement {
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

func recoverToNextStatement(_ state: inout SqlParserState, message: String, expectedKinds: [String] = ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP"]) -> SqlStatement {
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
