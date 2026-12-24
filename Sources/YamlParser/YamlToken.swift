import ParserCore

public struct YamlToken: TokenProtocol, Sendable, Equatable, Hashable, Codable {
  public let kind: YamlTokenKind
  public let literal: String
  public let range: SourceRange
  public let stringValue: String?

  public var isEOF: Bool { kind == .eof }

  public init(kind: YamlTokenKind, literal: String, range: SourceRange, stringValue: String? = nil) {
    self.kind = kind
    self.literal = literal
    self.range = range
    self.stringValue = stringValue
  }
}
