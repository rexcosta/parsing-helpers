import ParserCore

public struct YamlParseResult: ParseResultProtocol, Sendable, Equatable, Codable {
  public typealias Value = [YamlDocument]
  public typealias Token = YamlToken
  public typealias ASTNode = YamlASTNode

  public let value: [YamlDocument]?
  public let ast: YamlASTNode?
  public let tokens: [YamlToken]
  public let diagnostics: DiagnosticCollection

  public init(
    value: [YamlDocument]?,
    ast: YamlASTNode?,
    tokens: [YamlToken],
    diagnostics: DiagnosticCollection
  ) {
    self.value = value
    self.ast = ast
    self.tokens = tokens
    self.diagnostics = diagnostics
  }
}
