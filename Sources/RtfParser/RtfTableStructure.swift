public struct RtfTable: Sendable, Equatable, Codable {
    public let rows: [RtfTableRow]
    public init(rows: [RtfTableRow]) { self.rows = rows }
}

public struct RtfTableRow: Sendable, Equatable, Codable {
    public let cells: [RtfTableCell]
    public let height: Double?
    public init(cells: [RtfTableCell], height: Double? = nil) { self.cells = cells; self.height = height }
}

public struct RtfTableCell: Sendable, Equatable, Codable {
    public let paragraphs: [RtfParagraph]
    public let width: Double?
    public let borders: RtfBorders?
    public init(paragraphs: [RtfParagraph], width: Double? = nil, borders: RtfBorders? = nil) {
        self.paragraphs = paragraphs; self.width = width; self.borders = borders
    }
}

public struct RtfBorders: Sendable, Equatable, Codable {
    public let top: RtfBorder?
    public let bottom: RtfBorder?
    public let left: RtfBorder?
    public let right: RtfBorder?
    public init(top: RtfBorder? = nil, bottom: RtfBorder? = nil, left: RtfBorder? = nil, right: RtfBorder? = nil) {
        self.top = top; self.bottom = bottom; self.left = left; self.right = right
    }
}

public struct RtfBorder: Sendable, Equatable, Codable {
    public let style: RtfBorderStyle
    public let width: Double
    public let color: RtfColor?
    public init(style: RtfBorderStyle, width: Double, color: RtfColor? = nil) {
        self.style = style; self.width = width; self.color = color
    }
}
