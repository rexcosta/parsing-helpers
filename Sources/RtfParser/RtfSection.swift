public struct RtfSection: Sendable, Equatable, Codable {
    public let blocks: [RtfBlock]
    public let columns: Int
    public let pageWidth: Double?
    public let pageHeight: Double?
    public let marginLeft: Double?
    public let marginRight: Double?
    public let marginTop: Double?
    public let marginBottom: Double?

    public init(blocks: [RtfBlock], columns: Int = 1, pageWidth: Double? = nil, pageHeight: Double? = nil,
                marginLeft: Double? = nil, marginRight: Double? = nil, marginTop: Double? = nil, marginBottom: Double? = nil) {
        self.blocks = blocks; self.columns = columns; self.pageWidth = pageWidth; self.pageHeight = pageHeight
        self.marginLeft = marginLeft; self.marginRight = marginRight; self.marginTop = marginTop; self.marginBottom = marginBottom
    }
}
