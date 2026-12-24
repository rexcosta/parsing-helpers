public struct RtfHeaderFooter: Sendable, Equatable, Codable {
    public let kind: RtfHeaderFooterKind
    public let paragraphs: [RtfParagraph]
    public init(kind: RtfHeaderFooterKind, paragraphs: [RtfParagraph]) { self.kind = kind; self.paragraphs = paragraphs }
}

public struct RtfAnnotation: Sendable, Equatable, Codable {
    public let author: String?
    public let content: [RtfParagraph]
    public init(author: String? = nil, content: [RtfParagraph]) { self.author = author; self.content = content }
}
