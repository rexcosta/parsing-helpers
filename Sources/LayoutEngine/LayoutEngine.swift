/// Protocol for layout engines.
public protocol LayoutEngineProtocol: Sendable {
  func layout(
    _ graph: LayoutGraph,
    customGeometries: [String: any ShapeGeometry]
  ) -> LayoutResult
}

extension LayoutEngineProtocol {
  public func layout(_ graph: LayoutGraph) -> LayoutResult {
    layout(graph, customGeometries: [:])
  }
}

/// Concrete layout engine that dispatches to the selected algorithm,
/// applies post-processors, and trims edges to node boundaries.
public struct LayoutEngine: LayoutEngineProtocol, Sendable {
  public init() {}

  public func layout(
    _ graph: LayoutGraph,
    customGeometries: [String: any ShapeGeometry] = [:]
  ) -> LayoutResult {
    let graph = graph.withUniqueIDs()

    // 1. Run primary algorithm
    var result = switch graph.options.algorithm {
    case .layered: LayeredAlgorithm.layout(graph, customGeometries: customGeometries)
    case .stress:  StressAlgorithm.layout(graph)
    case .force:   ForceAlgorithm.layout(graph)
    case .mrtree:  MRTreeAlgorithm.layout(graph)
    }

    // 2. Run post-processors in order
    for postProcessor in graph.options.postProcessors {
      switch postProcessor {
      case .sporeOverlap:
        result = SporeOverlapAlgorithm.process(result, options: graph.options.sporeOverlapOptions)
      }
    }

    // 3. Trim edges to node boundaries
    result = EdgeTrimmer.trim(result, customGeometries: customGeometries)

    // 4. Only the layered layout makes room for the texts at the ends of edges. In the others they just stand there.
    if graph.options.algorithm != .layered {
      // Without a node they return no edges.
      for (number, edge) in zip(result.edges.indices, graph.allEdges) {
        let points = result.edges[number].points
        result.edges[number].sourceLabel = edge.sourceLabel.flatMap { EdgeRouter.positionLabel(atStartOf: points, labelSize: $0) }
        result.edges[number].targetLabel = edge.targetLabel.flatMap { EdgeRouter.positionLabel(atStartOf: points.reversed(), labelSize: $0) }
      }
      // A graph without groups has a picture as large as its boxes, and a wide text stands out of it.
      if graph.nodes.contains(where: { !$0.children.isEmpty }) { result.makeRoomForTexts() }
    }
    return result
  }
}
