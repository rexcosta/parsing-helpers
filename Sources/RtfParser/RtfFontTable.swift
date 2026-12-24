public struct RtfFontTableEntry: Sendable, Equatable, Codable {
    public let index: Int
    public let name: String
    public let family: String?
    public let charset: Int?
    public init(index: Int, name: String, family: String? = nil, charset: Int? = nil) {
        self.index = index; self.name = name; self.family = family; self.charset = charset
    }
}

public struct RtfFontTable: Sendable, Equatable, Codable {
    public let entries: [RtfFontTableEntry]
    public init(entries: [RtfFontTableEntry]) { self.entries = entries }
    public func fontName(at index: Int) -> String? { entries.first { $0.index == index }?.name }
}
