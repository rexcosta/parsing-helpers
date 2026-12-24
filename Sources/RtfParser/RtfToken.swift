import ParserCore

public struct RtfToken: TokenProtocol, Sendable, Equatable, Codable {
    public let kind: RtfTokenKind
    public let literal: String
    public let range: SourceRange

    public var isEOF: Bool { kind == .eof }

    public init(kind: RtfTokenKind, literal: String, range: SourceRange) {
        self.kind = kind
        self.literal = literal
        self.range = range
    }
}
