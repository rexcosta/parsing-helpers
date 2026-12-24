/// Options specific to the layered (Sugiyama) algorithm.
public struct LayeredOptions: Sendable, Equatable, Hashable, Codable {
  public var nodePlacement: NodePlacementStrategy
  public var crossingMinimization: CrossingMinimizationStrategy
  public var cycleBreaking: CycleBreakingStrategy
  public var mergeEdges: Bool
  public var considerModelOrder: ModelOrderStrategy

  public init(
    nodePlacement: NodePlacementStrategy = .brandesKoepf,
    crossingMinimization: CrossingMinimizationStrategy = .barycenter,
    cycleBreaking: CycleBreakingStrategy = .depthFirst,
    mergeEdges: Bool = false,
    considerModelOrder: ModelOrderStrategy = .nodesAndEdges
  ) {
    self.nodePlacement = nodePlacement
    self.crossingMinimization = crossingMinimization
    self.cycleBreaking = cycleBreaking
    self.mergeEdges = mergeEdges
    self.considerModelOrder = considerModelOrder
  }

  public static let `default` = LayeredOptions()

  public enum NodePlacementStrategy: String, Sendable, Equatable, Hashable, Codable {
    case brandesKoepf
    case linearSegments
    case networkSimplex
    case simple
  }

  public enum CrossingMinimizationStrategy: String, Sendable, Equatable, Hashable, Codable {
    case barycenter
    case median
  }

  public enum CycleBreakingStrategy: String, Sendable, Equatable, Hashable, Codable {
    case depthFirst
    case greedy
    case modelOrder
  }

  public enum ModelOrderStrategy: String, Sendable, Equatable, Hashable, Codable {
    case none
    case nodesAndEdges
    case prefer
  }
}
