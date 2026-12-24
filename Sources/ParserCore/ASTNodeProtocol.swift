public protocol ASTNodeProtocol: Sendable, Equatable {
  var range: SourceRange { get }
}
