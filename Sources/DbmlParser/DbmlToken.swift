import ParserCore

public struct DbmlToken: TokenProtocol, Sendable, Equatable, Hashable, Codable {
  public let kind: DbmlTokenKind
  public let literal: String
  public let range: SourceRange
  public let stringValue: String?

  public var isEOF: Bool { kind == .eof }

  public init(kind: DbmlTokenKind, literal: String, range: SourceRange, stringValue: String? = nil) {
    self.kind = kind
    self.literal = literal
    self.range = range
    self.stringValue = stringValue
  }
}
