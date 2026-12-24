/// Options specific to the stress minimization algorithm.
public struct StressOptions: Sendable, Equatable, Hashable, Codable {
  public var desiredEdgeLength: Double
  public var iterationLimit: Int
  public var convergenceTolerance: Double

  public init(desiredEdgeLength: Double = 100, iterationLimit: Int = 300, convergenceTolerance: Double = 0.001) {
    self.desiredEdgeLength = desiredEdgeLength
    self.iterationLimit = iterationLimit
    self.convergenceTolerance = convergenceTolerance
  }

  public static let `default` = StressOptions()
}
