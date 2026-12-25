/// The result of running layout — positioned nodes and routed edges.
public struct LayoutResult: Sendable, Equatable, Hashable, Codable {
  public var nodes: [PositionedNode]
  public var edges: [PositionedEdge]
  public var size: Size

  public init(nodes: [PositionedNode], edges: [PositionedEdge], size: Size) {
    self.nodes = nodes
    self.edges = edges
    self.size = size
  }
}

/// A node with its computed position after layout.
public struct PositionedNode: Sendable, Equatable, Hashable, Codable {
  public var id: String
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double
  public var shape: NodeShape
  public var children: [PositionedNode]

  public init(id: String, x: Double, y: Double, width: Double, height: Double, shape: NodeShape, children: [PositionedNode]) {
    self.id = id
    self.x = x
    self.y = y
    self.width = width
    self.height = height
    self.shape = shape
    self.children = children
  }
}

/// An edge with its computed path after layout.
public struct PositionedEdge: Sendable, Equatable, Hashable, Codable {
  public var id: String
  public var source: String
  public var target: String
  public var points: [Point]
  public var label: PositionedLabel?
  /// The text beside the line at its source, if the graph has one.
  public var sourceLabel: PositionedLabel?
  /// The text beside the line at its target, if the graph has one.
  public var targetLabel: PositionedLabel?

  public init(
    id: String, source: String, target: String, points: [Point], label: PositionedLabel?, sourceLabel: PositionedLabel? = nil,
    targetLabel: PositionedLabel? = nil
  ) {
    self.id = id
    self.source = source
    self.target = target
    self.points = points
    self.label = label
    self.sourceLabel = sourceLabel
    self.targetLabel = targetLabel
  }
}

/// A positioned label with center coordinates.
public struct PositionedLabel: Sendable, Equatable, Hashable, Codable {
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double

  public init(x: Double, y: Double, width: Double, height: Double) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }
}
