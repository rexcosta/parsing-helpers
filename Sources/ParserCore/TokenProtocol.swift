public protocol TokenProtocol: Sendable, Equatable {
  var range: SourceRange { get }
  var literal: String { get }
  var isEOF: Bool { get }
}
