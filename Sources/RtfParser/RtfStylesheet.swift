public struct RtfStyleDefinition: Sendable, Equatable, Codable {
    public let index: Int
    public let name: String
    public let basedOn: Int?
    public let characterFormat: RtfCharacterFormat
    public let paragraphFormat: RtfParagraphFormat
    public init(index: Int, name: String, basedOn: Int? = nil, characterFormat: RtfCharacterFormat = .default, paragraphFormat: RtfParagraphFormat = .default) {
        self.index = index; self.name = name; self.basedOn = basedOn; self.characterFormat = characterFormat; self.paragraphFormat = paragraphFormat
    }
}

public struct RtfStylesheet: Sendable, Equatable, Codable {
    public let styles: [RtfStyleDefinition]
    public init(styles: [RtfStyleDefinition]) { self.styles = styles }
}
