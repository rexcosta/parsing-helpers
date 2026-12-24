import ParserCore

public struct JsonParseResult: ParseResultProtocol, Sendable, Equatable, Codable {
  public typealias Value = JsonValue
  public typealias Token = JsonToken
  public typealias ASTNode = JsonASTNode

  public let value: JsonValue?
  public let ast: JsonASTNode?
  public let tokens: [JsonToken]
  public let diagnostics: DiagnosticCollection

  public init(value: JsonValue?, ast: JsonASTNode?, tokens: [JsonToken], diagnostics: DiagnosticCollection) {
    self.value = value
    self.ast = ast
    self.tokens = tokens
    self.diagnostics = diagnostics
  }
}
