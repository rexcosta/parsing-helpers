import ParserCore

public struct YamlASTNode: ASTNodeProtocol, Sendable, Equatable, Codable {
  public let kind: YamlASTNodeKind
  public let range: SourceRange
  public let children: [YamlASTNode]

  public init(kind: YamlASTNodeKind, range: SourceRange, children: [YamlASTNode] = []) {
    self.kind = kind
    self.range = range
    self.children = children
  }
}

public enum YamlASTNodeKind: String, Sendable, Equatable, Hashable, Codable {
  case document
  case stream
  case mapping
  case sequence
  case scalar
  case anchor
  case alias
  case key
  case value
  case error
}
