/// A graph to be laid out. Contains nodes (with optional hierarchy), edges, and layout options.
///
/// Sizes often come from a measurement, and that can go wrong. The size of a node or a text that is negative, not a number or
/// larger than 1e100 counts as 0. Such a number in the options counts as its default.
public struct LayoutGraph: Sendable, Equatable, Hashable, Codable {
  public var nodes: [LayoutNode]
  public var edges: [LayoutEdge]
  public var options: LayoutOptions

  public init(nodes: [LayoutNode], edges: [LayoutEdge], options: LayoutOptions) {
    self.nodes = nodes
    self.edges = edges
    self.options = options
  }

  /// The graph as a layout can use it: with lengths only, and without nodes whose id is taken already. The first one with an
  /// id counts, with its content.
  func usable() -> LayoutGraph {
    var taken: Set<String> = []
    /// The groups around the current place, from the outside in. The first one is the graph.
    var open: [(group: LayoutNode?, rest: ArraySlice<LayoutNode>, kept: [LayoutNode])] = [(nil, nodes[...], [])]
    while true {
      let last = open.count - 1
      if var node = open[last].rest.popFirst() {
        guard taken.insert(node.id).inserted else { continue }
        node.makeNumbersUsable()
        if node.children.isEmpty {
          open[last].kept.append(node)
        } else {
          open.append((node, node.children[...], []))
        }
      } else if var group = open[last].group {
        group.children = open[last].kept
        open.removeLast()
        open[last - 1].kept.append(group)
      } else {
        var graph = self
        graph.nodes = open[last].kept
        graph.edges.makeNumbersUsable()
        graph.options.makeNumbersUsable()
        return graph
      }
    }
  }
}

extension LayoutGraph {
  /// The edges of the graph, and then those of its nodes, in the order of the picture. A result has its edges in this order.
  var allEdges: [LayoutEdge] {
    var found = edges, open = Array(nodes.reversed())
    while let node = open.popLast() {
      found += node.edges
      open += node.children.reversed()
    }
    return found
  }
}

/// A node with caller-provided size. Nodes with non-empty `children` are groups (subgraphs). Only texts at the ends of its
/// edges can make a node larger, see `LayoutEdge.sourceLabel`.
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

extension LayoutNode {
  /// The size of a group with this content, and where the content begins in it. The title stands above the content.
  func frame(around content: Size, padding: Double) -> (size: Size, inset: Point) {
    let title = label ?? LabelSize(width: 0, height: 0)
    let size = Size(width: max(content.width, title.width) + 2 * padding, height: content.height + 2 * padding + title.height)
    return (size, Point(x: (size.width - content.width) / 2, y: padding + title.height))
  }
}

/// An edge between two nodes, identified by source and target node IDs.
public struct LayoutEdge: Sendable, Equatable, Hashable, Codable {
  public var id: String
  public var source: String
  public var target: String
  public var label: LabelSize?
  /// What the edge looks like at its source, as any name. In the layered layout edges of one kind leave a node together,
  /// and edges of different kinds side by side. So no head lies on a head of another kind.
  public var sourceKind: String?
  /// What the edge looks like at its target, as `sourceKind`.
  public var targetKind: String?
  /// The size of a text beside the line at its source, such as "1". The layered layout makes room for such texts: the lines
  /// stand further apart, and a node gets larger if a side is too short for the texts of all its edges.
  public var sourceLabel: LabelSize?
  /// The size of a text beside the line at its target, as `sourceLabel`.
  public var targetLabel: LabelSize?

  public init(
    id: String,
    source: String,
    target: String,
    label: LabelSize? = nil,
    sourceKind: String? = nil,
    targetKind: String? = nil,
    sourceLabel: LabelSize? = nil,
    targetLabel: LabelSize? = nil
  ) {
    self.id = id
    self.source = source
    self.target = target
    self.label = label
    self.sourceKind = sourceKind
    self.targetKind = targetKind
    self.sourceLabel = sourceLabel
    self.targetLabel = targetLabel
  }
}
