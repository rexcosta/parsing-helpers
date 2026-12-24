public struct RtfParagraphFormat: Sendable, Equatable, Codable {
    public var alignment: RtfAlignment
    public var firstLineIndent: Double
    public var leftIndent: Double
    public var rightIndent: Double
    public var spaceBefore: Double
    public var spaceAfter: Double
    public var lineSpacing: RtfLineSpacing?
    public var styleIndex: Int?

    public static let `default` = RtfParagraphFormat(
        alignment: .left, firstLineIndent: 0, leftIndent: 0, rightIndent: 0,
        spaceBefore: 0, spaceAfter: 0, lineSpacing: nil, styleIndex: nil
    )
}
