public struct RtfParagraph: Sendable, Equatable, Codable {
    public let runs: [RtfTextRun]
    public let format: RtfParagraphFormat
    public let embeddedContent: [RtfEmbeddedContent]

    public init(runs: [RtfTextRun], format: RtfParagraphFormat, embeddedContent: [RtfEmbeddedContent] = []) {
        self.runs = runs
        self.format = format
        self.embeddedContent = embeddedContent
    }
}
