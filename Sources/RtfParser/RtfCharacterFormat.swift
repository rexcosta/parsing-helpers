import ParserCore

public struct RtfCharacterFormat: Sendable, Equatable, Codable {
    public var bold: Bool
    public var italic: Bool
    public var underline: RtfUnderlineStyle
    public var strikethrough: Bool
    public var fontSize: Double
    public var fontName: String?
    public var foregroundColor: RtfColor?
    public var backgroundColor: RtfColor?
    public var superscript: Bool
    public var `subscript`: Bool
    public var smallCaps: Bool
    public var allCaps: Bool

    public static let `default` = RtfCharacterFormat(
        bold: false, italic: false, underline: .none, strikethrough: false,
        fontSize: 24.0, fontName: nil, foregroundColor: nil, backgroundColor: nil,
        superscript: false, subscript: false, smallCaps: false, allCaps: false
    )
}

public struct RtfCharacterFormatIndices: Sendable, Equatable, Codable {
    public var fontIndex: Int?
    public var foregroundColorIndex: Int?
    public var backgroundColorIndex: Int?
    public var fontIndexRange: SourceRange?
    public var foregroundColorIndexRange: SourceRange?
    public var backgroundColorIndexRange: SourceRange?

    public static let `default` = RtfCharacterFormatIndices(
        fontIndex: nil, foregroundColorIndex: nil, backgroundColorIndex: nil,
        fontIndexRange: nil, foregroundColorIndexRange: nil, backgroundColorIndexRange: nil
    )
}
