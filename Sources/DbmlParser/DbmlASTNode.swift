import ParserCore

public struct DbmlASTNode: ASTNodeProtocol, Sendable, Equatable, Hashable, Codable {
  public let kind: DbmlASTNodeKind
  public let range: SourceRange
  public let children: [DbmlASTNode]

  public init(kind: DbmlASTNodeKind, range: SourceRange, children: [DbmlASTNode] = []) {
    self.kind = kind
    self.range = range
    self.children = children
  }
}

public enum DbmlASTNodeKind: String, Sendable, Equatable, Hashable, Codable {
  case document
  case project
  case table
  case column
  case enumDefinition
  case enumValue
  case ref
  case index
  case tableGroup
  case note
  case settings
  case setting
  case indexes
  case tablePartial
  case partialInjection
  case checkConstraint
  case record
  case error
}
