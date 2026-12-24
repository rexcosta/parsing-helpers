/// Handles hierarchical layout: bottom-up sizing, then top-down positioning.
enum HierarchyHandler {

  typealias FlatLayoutFn = (LayoutGraph) -> LayoutResult

  static func layout(_ graph: LayoutGraph, algorithm: @escaping FlatLayoutFn) -> LayoutResult {
    if !hasGroups(graph.nodes) {
      return algorithm(graph)
    }

    let (sizedNodes, innerResults) = sizeGroups(
      nodes: graph.nodes, options: graph.options, algorithm: algorithm
    )

    let rootGraph = LayoutGraph(nodes: sizedNodes, edges: graph.edges, options: graph.options)
    let rootResult = algorithm(rootGraph)

    let finalNodes = absolutize(rootResult.nodes, innerResults: innerResults, options: graph.options)

    return LayoutResult(nodes: finalNodes, edges: rootResult.edges, size: rootResult.size)
  }

  private static func hasGroups(_ nodes: [LayoutNode]) -> Bool {
    nodes.contains { !$0.children.isEmpty }
  }

  private static func sizeGroups(
    nodes: [LayoutNode],
    options: LayoutOptions,
    algorithm: FlatLayoutFn
  ) -> ([LayoutNode], [String: LayoutResult]) {
    var sizedNodes: [LayoutNode] = []
    var innerResults: [String: LayoutResult] = [:]

    for node in nodes {
      if node.children.isEmpty {
        sizedNodes.append(node)
      } else {
        let (sizedChildren, childInnerResults) = sizeGroups(
          nodes: node.children, options: options, algorithm: algorithm
        )
        innerResults.merge(childInnerResults) { _, new in new }

        let groupOptions = resolveOptions(node: node, parent: options)
        let innerGraph = LayoutGraph(nodes: sizedChildren, edges: node.edges, options: groupOptions)
        let innerResult = algorithm(innerGraph)

        innerResults[node.id] = innerResult

        let padding = (node.options?.spacing?.groupPadding ?? options.spacing.groupPadding)
        let groupWidth = innerResult.size.width + padding * 2
        let groupHeight = innerResult.size.height + padding * 2

        var sizedNode = node
        sizedNode.width = groupWidth
        sizedNode.height = groupHeight
        sizedNode.children = []
        sizedNodes.append(sizedNode)
      }
    }

    return (sizedNodes, innerResults)
  }

  private static func resolveOptions(node: LayoutNode, parent: LayoutOptions) -> LayoutOptions {
    var opts = parent
    if let dir = node.options?.direction { opts.direction = dir }
    if let spacing = node.options?.spacing { opts.spacing = spacing }
    return opts
  }

  private static func absolutize(
    _ nodes: [PositionedNode],
    innerResults: [String: LayoutResult],
    options: LayoutOptions
  ) -> [PositionedNode] {
    nodes.map { node in
      guard let innerResult = innerResults[node.id] else { return node }

      let padding = options.spacing.groupPadding
      let children = innerResult.nodes.map { child in
        offsetNode(child, dx: node.x + padding, dy: node.y + padding)
      }
      let absoluteChildren = absolutize(children, innerResults: innerResults, options: options)

      return PositionedNode(
        id: node.id, x: node.x, y: node.y,
        width: node.width, height: node.height,
        shape: node.shape, children: absoluteChildren
      )
    }
  }

  private static func offsetNode(_ node: PositionedNode, dx: Double, dy: Double) -> PositionedNode {
    PositionedNode(
      id: node.id, x: node.x + dx, y: node.y + dy,
      width: node.width, height: node.height,
      shape: node.shape,
      children: node.children.map { offsetNode($0, dx: dx, dy: dy) }
    )
  }
}
