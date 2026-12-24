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
