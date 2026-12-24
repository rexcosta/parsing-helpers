public struct RtfColorTable: Sendable, Equatable, Codable {
    public let colors: [RtfColor?]
    public init(colors: [RtfColor?]) { self.colors = colors }
    public func color(at index: Int) -> RtfColor? {
        guard index >= 0 && index < colors.count else { return nil }
        return colors[index]
    }
}
