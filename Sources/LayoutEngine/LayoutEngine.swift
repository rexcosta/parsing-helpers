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
    case .stress:  StressAlgorithm.layout(graph, customGeometries: customGeometries)
    case .force:   ForceAlgorithm.layout(graph, customGeometries: customGeometries)
    case .mrtree:  MRTreeAlgorithm.layout(graph, customGeometries: customGeometries)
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
        let line = result.edges[number], points = line.points
        result.edges[number].sourceLabel = edge.sourceLabel.flatMap {
          EdgeRouter.positionLabel(atStartOf: points, labelSize: $0, near: line.sourceLabel)
        }
        result.edges[number].targetLabel = edge.targetLabel.flatMap {
          EdgeRouter.positionLabel(atStartOf: points.reversed(), labelSize: $0, near: line.targetLabel)
        }
      }
      // The texts of arrows side by side stand beside them, so they need room at the border of the picture. A graph without
      // such arrows and without groups has a picture as large as its boxes, and a wide text stands out of it.
      if result.hasEdgesSideBySide || graph.nodes.contains(where: { !$0.children.isEmpty }) { result.makeRoomForTexts() }
    }
    return result
  }
}
