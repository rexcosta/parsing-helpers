/// Options specific to the spore overlap removal post-processor.
public struct SporeOverlapOptions: Sendable, Equatable, Hashable, Codable {
  public var overlapRemovalSpeed: Double

  public init(overlapRemovalSpeed: Double = 0.5) {
    self.overlapRemovalSpeed = overlapRemovalSpeed
  }

  public static let `default` = SporeOverlapOptions()
}
