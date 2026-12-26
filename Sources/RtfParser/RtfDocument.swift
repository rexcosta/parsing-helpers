public indirect enum RtfBlock: Sendable, Equatable, Codable {
    case section(RtfSection)
    case paragraph(RtfParagraph)
    case table(RtfTable)
    case pageBreak
    case footnote(RtfParagraph)
    case annotation(RtfAnnotation)
}

public struct RtfDocumentMetadata: Sendable, Equatable, Codable {
    public let title: String?
    public let author: String?
    public let subject: String?
    public let keywords: String?
    /// In the form of ISO 8601, without a time zone: `2026-12-26T13:05:00`. If the text has no time, only `2026-12-26`.
    public let creationDate: String?
    /// In the same form as `creationDate`.
    public let revisionDate: String?
    public init(title: String? = nil, author: String? = nil, subject: String? = nil, keywords: String? = nil, creationDate: String? = nil, revisionDate: String? = nil) {
        self.title = title; self.author = author; self.subject = subject; self.keywords = keywords; self.creationDate = creationDate; self.revisionDate = revisionDate
    }
}

public struct RtfDocument: Sendable, Equatable, Codable {
    public let metadata: RtfDocumentMetadata?
    public let fontTable: RtfFontTable
    public let colorTable: RtfColorTable
    public let stylesheet: RtfStylesheet
    public let defaultFontIndex: Int?
    public let body: [RtfBlock]
    public let headers: [RtfHeaderFooter]
    public let footers: [RtfHeaderFooter]

    public init(metadata: RtfDocumentMetadata? = nil, fontTable: RtfFontTable, colorTable: RtfColorTable,
                stylesheet: RtfStylesheet, defaultFontIndex: Int? = nil, body: [RtfBlock],
                headers: [RtfHeaderFooter] = [], footers: [RtfHeaderFooter] = []) {
        self.metadata = metadata; self.fontTable = fontTable; self.colorTable = colorTable
        self.stylesheet = stylesheet; self.defaultFontIndex = defaultFontIndex; self.body = body
        self.headers = headers; self.footers = footers
    }
}
