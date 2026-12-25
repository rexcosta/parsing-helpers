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
    var state = SqlParserState(tokens: tokens, dialect: dialect, diagnostics: lexer.diagnostics)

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
    var lexer = SqlLexer(source, config: dialect.makeConfiguration(), isScript: false)
    let tokens = lexer.tokenize()
    var state = SqlParserState(tokens: tokens, dialect: dialect, diagnostics: lexer.diagnostics)

    let expr = parseWholeExpression(&state)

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

// MARK: - Statements

/// What reads a statement, by the word it begins with. A table and no `switch`, because `EXPLAIN` nests statements:
/// in a debug build, each case of a `switch` takes stack for a statement of its own.
private let statementParsers = nodeParsers.merging(rawWords.map { ($0, parseRawStatement) }) { parser, _ in parser }

private let nodeParsers: [String: @Sendable (inout SqlParserState) -> SqlStatement?] = [
  "SELECT": parseSelectStatement, "WITH": parseWithStatement,
  "INSERT": parseInsertStatement, "REPLACE": parseInsertStatement, "UPDATE": parseUpdateStatement,
  "DELETE": parseDeleteStatement, "MERGE": parseMergeStatement,
  "TRUNCATE": parseTruncateStatement, "CALL": parseCallStatement, "EXEC": parseExecuteStatement, "EXECUTE": parseExecuteStatement,
  "CREATE": parseCreateStatement, "ALTER": parseAlterStatement, "DROP": parseDropStatement,
  "GRANT": parseGrantStatement, "REVOKE": parseRevokeStatement, "DENY": parseDenyStatement,
  "BEGIN": parseBeginStatement, "START": parseBeginStatement, "DECLARE": parseDeclareStatement,
  "COMMIT": parseCommitStatement, "END": parseEndStatement, "ROLLBACK": parseRollbackStatement, "ABORT": parseRollbackStatement,
  "SAVEPOINT": parseSavepointStatement, "SAVE": parseSavepointStatement, "RELEASE": parseReleaseSavepointStatement,
  "EXPLAIN": parseExplainStatement, "USE": parseUseStatement, "SET": parseSetStatement, "SHOW": parseShowStatement,
  "DESCRIBE": parseDescribeStatement, "DESC": parseDescribeStatement, "VACUUM": parseVacuumStatement, "PRAGMA": parsePragmaStatement,
]

/// The words that a statement can begin with.
let statementWords = Set(statementParsers.keys)

/// Nil if this is no statement, or if a part is missing without which it means nothing. The mistake can be reported already.
func parseStatement(_ state: inout SqlParserState) -> SqlStatement? {
  guard !state.isTooDeep() else {
    _ = state.skipOverlyDeepNesting()
    return nil
  }
  if let parse = statementParsers[state.word] { return parse(&state) }
  if state.isNestedQuery() { return parseSelectStatement(&state) } // `(SELECT 1) UNION …`, `VALUES (1)`
  return state.isSystemProcedure ? parseProcedure(&state, from: state.position) : parseLabel(&state)
}

func parseStatementList(_ state: inout SqlParserState) -> [SqlStatement] {
  var statements: [SqlStatement] = []
  while !state.isAtEnd {
    if state.skip(.batchSeparator) { continue }
    if state.currentKind == .semicolon {
      statements.append(.empty(state.advance().range))
      continue
    }
    state.forgetMistake()
    let first = state.position, messages = state.diagnostics.count
    if let statement = parseStatement(&state) {
      statements.append(statement)
      let isNextQuery = state.isTransact && state.currentKind == .leftParen && state.isNestedQuery()
      if !state.isAtStatementEnd && !state.isNextStatement && !state.isNextLine(from: first) && !isNextQuery {
        statements.append(skipRest(&state, of: first, from: state.position, messages))
      }
    } else {
      statements.append(skipRest(&state, of: first, from: first, messages))
    }
    _ = state.skip(.semicolon)
  }
  return statements
}

/// The tokens from `position` to the end of the statement at `first`, which cannot be read.
///
/// - Parameter messages: How many there were before this statement. If it has reported a mistake, that is why the rest does
///   not fit, so there is no message for the rest.
private func skipRest(_ state: inout SqlParserState, of first: Int, from position: Int, _ messages: Int) -> SqlStatement {
  let isUnknown = state.position == first
  if !state.diagnostics.all[messages...].contains(where: { $0.severity == .error }) { state.reportUnexpected() }
  let diagnostic = state.diagnostics.all.last { $0.severity == .error }!
  state.skipStatement(from: first)
  return .error(ErrorNode(
    rawTokens: state.tokens(from: position), range: state.range(from: position),
    expectedKinds: isUnknown ? ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP"] : [], diagnostic: diagnostic))
}
