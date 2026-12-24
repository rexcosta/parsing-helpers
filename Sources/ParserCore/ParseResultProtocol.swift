public protocol ParseResultProtocol: Sendable {
  associatedtype Value: Sendable
  associatedtype Token: TokenProtocol
  associatedtype ASTNode: ASTNodeProtocol

  var value: Value? { get }
  var ast: ASTNode? { get }
  var tokens: [Token] { get }
  var diagnostics: DiagnosticCollection { get }
}

extension ParseResultProtocol {
  public var hasErrors: Bool {
    diagnostics.hasErrors
  }
}
