/// Options specific to the force-directed algorithm.
public struct ForceOptions: Sendable, Equatable, Hashable, Codable {
  public var repulsion: Double
  public var attractionEdge: Double
  public var iterationLimit: Int
  public var temperature: Double
  public var useBarnesHut: Bool

  public init(
    repulsion: Double = 300,
    attractionEdge: Double = 0.01,
    iterationLimit: Int = 300,
    temperature: Double = 100,
    useBarnesHut: Bool = true
  ) {
    self.repulsion = repulsion
    self.attractionEdge = attractionEdge
    self.iterationLimit = iterationLimit
    self.temperature = temperature
    self.useBarnesHut = useBarnesHut
  }

  public static let `default` = ForceOptions()
}
