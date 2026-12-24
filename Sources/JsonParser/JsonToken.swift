import ParserCore

public struct JsonToken: TokenProtocol, Sendable, Equatable, Codable {
  public let kind: JsonTokenKind
  public let literal: String
  public let range: SourceRange
  public let stringValue: String?

  public var isEOF: Bool { kind == .eof }

  public init(kind: JsonTokenKind, literal: String, range: SourceRange, stringValue: String? = nil) {
    self.kind = kind
    self.literal = literal
    self.range = range
    self.stringValue = stringValue
  }
}
