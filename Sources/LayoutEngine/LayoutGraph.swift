/// A graph to be laid out. Contains nodes (with optional hierarchy), edges, and layout options.
public struct LayoutGraph: Sendable, Equatable, Hashable, Codable {
  public var nodes: [LayoutNode]
  public var edges: [LayoutEdge]
  public var options: LayoutOptions

  public init(nodes: [LayoutNode], edges: [LayoutEdge], options: LayoutOptions) {
    self.nodes = nodes
    self.edges = edges
    self.options = options
  }

  /// The graph without nodes whose id is taken already. The first one with an id counts, with its content.
  func withUniqueIDs() -> LayoutGraph {
    var taken: Set<String> = []
    func unique(_ nodes: [LayoutNode]) -> [LayoutNode] {
      nodes.compactMap { node in
        guard taken.insert(node.id).inserted else { return nil }
        guard !node.children.isEmpty else { return node }
        var node = node
        node.children = unique(node.children)
        return node
      }
    }
    var graph = self
    graph.nodes = unique(nodes)
    return graph
  }
}

/// A node with caller-provided size. Nodes with non-empty `children` are groups (subgraphs).
public struct LayoutNode: Sendable, Equatable, Hashable, Codable {
  public var id: String
  public var width: Double
  public var height: Double
  public var shape: NodeShape
  public var label: LabelSize?
  public var children: [LayoutNode]
  public var edges: [LayoutEdge]
  public var options: NodeOptions?

  public init(
    id: String,
    width: Double,
    height: Double,
    shape: NodeShape,
    label: LabelSize? = nil,
    children: [LayoutNode] = [],
    edges: [LayoutEdge] = [],
    options: NodeOptions? = nil
  ) {
    self.id = id
    self.width = width
    self.height = height
    self.shape = shape
    self.label = label
    self.children = children
    self.edges = edges
    self.options = options
  }
}

/// An edge between two nodes, identified by source and target node IDs.
public struct LayoutEdge: Sendable, Equatable, Hashable, Codable {
  public var id: String
  public var source: String
  public var target: String
  public var label: LabelSize?

  public init(id: String, source: String, target: String, label: LabelSize? = nil) {
    self.id = id
    self.source = source
    self.target = target
    self.label = label
  }
}
