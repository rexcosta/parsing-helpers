import ParserCore

public struct SqlParseResult: ParseResultProtocol, Sendable, Equatable, Codable {
  public typealias Value = StatementListNode
  public typealias Token = SqlToken
  public typealias ASTNode = SqlCSTRootNode

  public let value: StatementListNode?
  public let ast: SqlCSTRootNode?
  public let tokens: [SqlToken]
  public let diagnostics: DiagnosticCollection

  /// Convenience accessor for the list of statements.
  public var statements: [SqlStatement] { value?.statements ?? [] }

  /// The statements between the lines with `GO` (SQL Server) or `/` (Oracle), without the batches that have none.
  public var batches: [StatementListNode] {
    let ends = tokens.filter { $0.kind == .batchSeparator }.map(\.range.start)
    var batches: [[SqlStatement]] = [[]], next = 0
    for statement in statements {
      let first = next
      while next < ends.count && ends[next] < statement.range.start { next += 1 }
      if next > first { batches.append([]) }
      batches[batches.count - 1].append(statement)
    }
    return batches.compactMap { batch in
      batch.last.map { StatementListNode(statements: batch, range: SourceRange(start: batch[0].range.start, end: $0.range.end)) }
    }
  }

  public var hasErrors: Bool { diagnostics.hasErrors }

  public init(
    value: StatementListNode? = nil,
    ast: SqlCSTRootNode? = nil,
    tokens: [SqlToken],
    diagnostics: DiagnosticCollection
  ) {
    self.value = value
    self.ast = ast
    self.tokens = tokens
    self.diagnostics = diagnostics
  }
}

public struct ExpressionResult: Sendable, Equatable, Codable {
  public let expression: SqlExpression?
  public let diagnostics: DiagnosticCollection
}
