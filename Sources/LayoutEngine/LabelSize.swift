/// Pre-measured label dimensions. Shared by node and edge labels.
public struct LabelSize: Sendable, Equatable, Hashable, Codable {
  public var width: Double
  public var height: Double

  public init(width: Double, height: Double) {
    self.width = width
    self.height = height
  }
}
