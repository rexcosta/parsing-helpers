import ParserCore

public struct RtfEmbeddedContent: Sendable, Equatable, Codable {
    public let kind: RtfEmbeddedKind
    public let pictureType: RtfPictureType?
    public let hexPayload: String
    public let width: Int?
    public let height: Int?
    public let range: SourceRange

    public init(kind: RtfEmbeddedKind, pictureType: RtfPictureType?, hexPayload: String, width: Int?, height: Int?, range: SourceRange) {
        self.kind = kind
        self.pictureType = pictureType
        self.hexPayload = hexPayload
        self.width = width
        self.height = height
        self.range = range
    }
}
