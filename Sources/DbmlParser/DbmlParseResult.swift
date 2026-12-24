import ParserCore

public struct DbmlParseResult: ParseResultProtocol, Sendable, Equatable, Codable {
  public typealias Value = DbmlSchema
  public typealias Token = DbmlToken
  public typealias ASTNode = DbmlASTNode

  public let value: DbmlSchema?
  public let ast: DbmlASTNode?
  public let tokens: [DbmlToken]
  public let diagnostics: DiagnosticCollection

  /// Convenience accessor for the schema (alias for `value`).
  public var schema: DbmlSchema? { value }

  public init(value: DbmlSchema?, ast: DbmlASTNode?, tokens: [DbmlToken], diagnostics: DiagnosticCollection) {
    self.value = value
    self.ast = ast
    self.tokens = tokens
    self.diagnostics = diagnostics
  }
}
