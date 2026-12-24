import ParserCore

public struct XmlParseResult: ParseResultProtocol, Sendable, Equatable, Codable {
  public typealias Value = XmlValue
  public typealias Token = XmlToken
  public typealias ASTNode = XmlASTNode

  public let value: XmlValue?
  public let ast: XmlASTNode?
  public let tokens: [XmlToken]
  public let diagnostics: DiagnosticCollection

  public init(value: XmlValue?, ast: XmlASTNode?, tokens: [XmlToken], diagnostics: DiagnosticCollection) {
    self.value = value
    self.ast = ast
    self.tokens = tokens
    self.diagnostics = diagnostics
  }
}
