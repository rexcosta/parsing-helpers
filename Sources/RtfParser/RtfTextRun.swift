public struct RtfTextRun: Sendable, Equatable, Codable {
    public let text: String
    public let format: RtfCharacterFormat
    public let formatIndices: RtfCharacterFormatIndices

    public init(text: String, format: RtfCharacterFormat, formatIndices: RtfCharacterFormatIndices) {
        self.text = text
        self.format = format
        self.formatIndices = formatIndices
    }
}
