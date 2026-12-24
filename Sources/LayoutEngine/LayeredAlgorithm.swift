/// Layered (Sugiyama) layout algorithm.
enum LayeredAlgorithm {

  static func layout(_ graph: LayoutGraph) -> LayoutResult {
    HierarchyHandler.layout(graph, algorithm: layoutFlat)
  }

  static func layoutFlat(_ graph: LayoutGraph) -> LayoutResult {
    guard !graph.nodes.isEmpty else {
      return LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
    }

    let options = graph.options
    let layeredOpts = options.layeredOptions ?? .default

    let nodeIDs = graph.nodes.map(\.id)
    var internalEdges = graph.edges.map { InternalEdge(id: $0.id, source: $0.source, target: $0.target) }

    let reversedEdgeIDs = CycleBreaker.breakCycles(
      nodes: nodeIDs, edges: &internalEdges, strategy: layeredOpts.cycleBreaking
    )

    let layerMap = LayerAssigner.assign(nodes: nodeIDs, edges: internalEdges)
    let maxLayer = layerMap.values.max() ?? 0
    var layers: [[String]] = Array(repeating: [], count: maxLayer + 1)
    for (nodeID, layer) in layerMap {
      layers[layer].append(nodeID)
    }

    CrossingMinimizer.minimize(
      layers: &layers, edges: internalEdges, strategy: layeredOpts.crossingMinimization
    )

    let sizes = Dictionary(uniqueKeysWithValues: graph.nodes.map {
      ($0.id, Size(width: $0.width, height: $0.height))
    })
    let positions = NodePlacer.place(
      layers: layers, sizes: sizes, edges: internalEdges,
      direction: options.direction, spacing: options.spacing,
      strategy: layeredOpts.nodePlacement
    )

    let positionedNodes = graph.nodes.map { node -> PositionedNode in
      let pos = positions[node.id] ?? Point(x: 0, y: 0)
      return PositionedNode(
        id: node.id, x: pos.x, y: pos.y,
        width: node.width, height: node.height,
        shape: node.shape, children: []
      )
    }

    let posMap = Dictionary(uniqueKeysWithValues: positionedNodes.map { ($0.id, $0) })
    let positionedEdges = routeEdges(
      edges: graph.edges, posMap: posMap, sizes: sizes,
      direction: options.direction, routing: options.edgeRouting,
      edgeSpacing: options.spacing.edgeSpacing
    )

    let maxX = positionedNodes.map { $0.x + $0.width }.max() ?? 0
    let maxY = positionedNodes.map { $0.y + $0.height }.max() ?? 0

    return LayoutResult(nodes: positionedNodes, edges: positionedEdges, size: Size(width: maxX, height: maxY))
  }

  private static func routeEdges(
    edges: [LayoutEdge],
    posMap: [String: PositionedNode],
    sizes: [String: Size],
    direction: LayoutFlowDirection,
    routing: EdgeRouting,
    edgeSpacing: Double
  ) -> [PositionedEdge] {
    var pairCounts: [String: Int] = [:]
    for edge in edges {
      let key = "\(edge.source)->\(edge.target)"
      let reverseKey = "\(edge.target)->\(edge.source)"
      let pairKey = key < reverseKey ? key : reverseKey
      pairCounts[pairKey, default: 0] += 1
    }

    var pairIndices: [String: Int] = [:]

    return edges.map { edge -> PositionedEdge in
      let src = posMap[edge.source]
      let tgt = posMap[edge.target]

      guard let src, let tgt else {
        return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: [], label: nil)
      }

      let srcCenter = Point(x: src.x + src.width / 2, y: src.y + src.height / 2)
      let tgtCenter = Point(x: tgt.x + tgt.width / 2, y: tgt.y + tgt.height / 2)

      let points: [Point]

      if edge.source == edge.target {
        let loopKey = "self:\(edge.source)"
        let index = pairIndices[loopKey, default: 0]
        pairIndices[loopKey] = index + 1
        let size = sizes[edge.source] ?? Size(width: 80, height: 40)
        points = EdgeRouter.routeSelfLoop(
          nodeCenter: srcCenter, nodeSize: size,
          edgeSpacing: edgeSpacing, loopIndex: index
        )
      } else {
        let key = "\(edge.source)->\(edge.target)"
        let reverseKey = "\(edge.target)->\(edge.source)"
        let pairKey = key < reverseKey ? key : reverseKey
        let totalParallel = pairCounts[pairKey] ?? 1
        let index = pairIndices[pairKey, default: 0]
        pairIndices[pairKey] = index + 1

        if totalParallel > 1 {
          points = EdgeRouter.routeParallelPolyline(
            source: srcCenter, target: tgtCenter,
            edgeSpacing: edgeSpacing, edgeIndex: index, totalParallel: totalParallel
          )
        } else {
          switch routing {
          case .orthogonal:
            points = EdgeRouter.routeOrthogonal(source: srcCenter, target: tgtCenter, direction: direction)
          case .polyline:
            points = EdgeRouter.routePolyline(source: srcCenter, target: tgtCenter)
          }
        }
      }

      let label: PositionedLabel?
      if let labelSize = edge.label {
        label = EdgeRouter.positionLabel(along: points, labelSize: labelSize)
      } else {
        label = nil
      }

      return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: points, label: label)
    }
  }
}
