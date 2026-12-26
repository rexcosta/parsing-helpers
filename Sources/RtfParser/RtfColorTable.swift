public struct RtfColorTable: Sendable, Equatable, Codable {
    public let colors: [RtfColor?]
    public init(colors: [RtfColor?]) { self.colors = colors }
    public func color(at index: Int) -> RtfColor? {
        guard index >= 0 && index < colors.count else { return nil }
        return colors[index]
    }

    /// Whether the index stands for the automatic color: an entry without a color, or 0, which is it also without a table.
    func isAutomatic(at index: Int) -> Bool {
        index == 0 && colors.isEmpty || colors.indices.contains(index) && colors[index] == nil
    }
}
