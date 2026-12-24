/// Multi-root tree layout. Every node stands in the middle above the nodes below it.
///
/// The graph does not have to be a forest: a node hangs below the first node that reaches it, on the shortest way from a
/// root. All other edges are drawn, but they do not move a node.
enum MRTreeAlgorithm {

  static func layout(_ graph: LayoutGraph) -> LayoutResult {
    guard !graph.nodes.isEmpty else {
      return LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
    }
    let nodes = place(graph)
    let places = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let edges = graph.edges.map { edge -> PositionedEdge in
      guard let source = places[edge.source], let target = places[edge.target] else {
        return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: [], label: nil)
      }
      let points = EdgeRouter.routeOrthogonal(
        source: Point(x: source.x + source.width / 2, y: source.y + source.height / 2),
        target: Point(x: target.x + target.width / 2, y: target.y + target.height / 2),
        direction: graph.options.direction
      )
      let label = edge.label.map { EdgeRouter.positionLabel(along: points, labelSize: $0) }
      return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: points, label: label)
    }
    let size = Size(width: nodes.map { $0.x + $0.width }.max()!, height: nodes.map { $0.y + $0.height }.max()!)
    return LayoutResult(nodes: nodes, edges: edges, size: size)
  }

  private static func place(_ graph: LayoutGraph) -> [PositionedNode] {
    let nodes = graph.nodes, spacing = graph.options.spacing, direction = graph.options.direction
    let forest = Forest(graph)
    let breadths = nodes.map { direction.isVertical ? $0.width : $0.height }
    let depths = nodes.map { direction.isVertical ? $0.height : $0.width }

    // From the leaves to the roots: how much room the nodes below a node need, and the node with them.
    var roomsBelow = [Double](repeating: 0, count: nodes.count), rooms = breadths
    for node in forest.order.reversed() {
      let children = forest.children[node]
      roomsBelow[node] = children.reduce(0) { $0 + rooms[$1] } + Double(max(children.count - 1, 0)) * spacing.nodeSpacing
      rooms[node] = max(breadths[node], roomsBelow[node])
    }

    // From the roots to the leaves: where the room of each node starts.
    var across = [Double](repeating: 0, count: nodes.count), along = across
    var next = 0.0
    for root in forest.roots {
      across[root] = next
      next += rooms[root] + 2 * spacing.nodeSpacing
    }
    for node in forest.order {
      var next = across[node] + (rooms[node] - roomsBelow[node]) / 2
      for child in forest.children[node] {
        across[child] = next
        along[child] = along[node] + depths[node] + spacing.rankSpacing
        next += rooms[child] + spacing.nodeSpacing
      }
    }

    let isReversed = direction == .bottomToTop || direction == .rightToLeft
    let corners = nodes.indices.map { node in
      let across = across[node] + (rooms[node] - breadths[node]) / 2
      let along = isReversed ? -along[node] - depths[node] : along[node]
      return direction.isVertical ? Point(x: across, y: along) : Point(x: along, y: across)
    }
    let left = corners.map(\.x).min()!, top = corners.map(\.y).min()!
    return zip(nodes, corners).map { node, corner in
      PositionedNode(
        id: node.id, x: corner.x - left, y: corner.y - top, width: node.width, height: node.height, shape: node.shape, children: []
      )
    }
  }

  /// The nodes of a graph as trees. All numbers are places in the list of nodes.
  private struct Forest {
    /// In the order of the graph.
    private(set) var roots: [Int] = []
    private(set) var children: [[Int]]
    /// Every node comes after the one that it hangs below.
    private(set) var order: [Int] = []

    init(_ graph: LayoutGraph) {
      let numbers = Dictionary(graph.nodes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
      children = Array(repeating: [], count: graph.nodes.count)
      var targets = children, isTarget = [Bool](repeating: false, count: graph.nodes.count)
      for edge in graph.edges {
        guard let source = numbers[edge.source], let target = numbers[edge.target], source != target else { continue }
        targets[source].append(target)
        isTarget[target] = true
      }

      let lastLevel = graph.options.mrtreeOptions?.treeLevel ?? .max
      var levels = [Int?](repeating: nil, count: graph.nodes.count)
      // Nodes that no root reaches are part of a circle. The first one of them is its root.
      for root in graph.nodes.indices.filter({ !isTarget[$0] }) + graph.nodes.indices where levels[root] == nil {
        roots.append(root)
        levels[root] = 0
        var next = order.count
        order.append(root)
        while next < order.count {
          let node = order[next], level = levels[node]!
          next += 1
          for target in targets[node] where levels[target] == nil && level < lastLevel {
            levels[target] = level + 1
            children[node].append(target)
            order.append(target)
          }
        }
      }
      roots.sort()
    }
  }
}
