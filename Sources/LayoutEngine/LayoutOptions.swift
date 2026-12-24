/// Global layout configuration.
public struct LayoutOptions: Sendable, Equatable, Hashable, Codable {
  public var algorithm: LayoutAlgorithm
  public var direction: LayoutFlowDirection
  public var spacing: SpacingOptions
  public var edgeRouting: EdgeRouting
  public var postProcessors: [PostProcessor]

  public var layeredOptions: LayeredOptions?
  public var stressOptions: StressOptions?
  public var forceOptions: ForceOptions?
  public var mrtreeOptions: MRTreeOptions?
  public var sporeOverlapOptions: SporeOverlapOptions?

  public init(
    algorithm: LayoutAlgorithm = .layered,
    direction: LayoutFlowDirection = .topToBottom,
    spacing: SpacingOptions = .default,
    edgeRouting: EdgeRouting = .orthogonal,
    postProcessors: [PostProcessor] = [],
    layeredOptions: LayeredOptions? = nil,
    stressOptions: StressOptions? = nil,
    forceOptions: ForceOptions? = nil,
    mrtreeOptions: MRTreeOptions? = nil,
    sporeOverlapOptions: SporeOverlapOptions? = nil
  ) {
    self.algorithm = algorithm
    self.direction = direction
    self.spacing = spacing
    self.edgeRouting = edgeRouting
    self.postProcessors = postProcessors
    self.layeredOptions = layeredOptions
    self.stressOptions = stressOptions
    self.forceOptions = forceOptions
    self.mrtreeOptions = mrtreeOptions
    self.sporeOverlapOptions = sporeOverlapOptions
  }

  public static let `default` = LayoutOptions()
}

public enum LayoutAlgorithm: String, Sendable, Equatable, Hashable, Codable {
  case layered
  case stress
  case force
  case mrtree
}

public enum LayoutFlowDirection: String, Sendable, Equatable, Hashable, Codable {
  case topToBottom
  case bottomToTop
  case leftToRight
  case rightToLeft

  var isVertical: Bool { self == .topToBottom || self == .bottomToTop }
}

public enum EdgeRouting: String, Sendable, Equatable, Hashable, Codable {
  case orthogonal
  case polyline
}

public enum PostProcessor: String, Sendable, Equatable, Hashable, Codable {
  case sporeOverlap
}

/// Spacing configuration for node, rank, edge, and group padding.
public struct SpacingOptions: Sendable, Equatable, Hashable, Codable {
  public var nodeSpacing: Double
  public var rankSpacing: Double
  public var edgeSpacing: Double
  public var groupPadding: Double

  public init(nodeSpacing: Double, rankSpacing: Double, edgeSpacing: Double, groupPadding: Double) {
    self.nodeSpacing = nodeSpacing
    self.rankSpacing = rankSpacing
    self.edgeSpacing = edgeSpacing
    self.groupPadding = groupPadding
  }

  public static let `default` = SpacingOptions(nodeSpacing: 50, rankSpacing: 50, edgeSpacing: 10, groupPadding: 20)
}

/// Per-node layout overrides for subgraphs.
public struct NodeOptions: Sendable, Equatable, Hashable, Codable {
  public var direction: LayoutFlowDirection?
  public var spacing: SpacingOptions?

  public init(direction: LayoutFlowDirection? = nil, spacing: SpacingOptions? = nil) {
    self.direction = direction
    self.spacing = spacing
  }
}
