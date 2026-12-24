/// Trims edge endpoints to node shape boundaries.
enum EdgeTrimmer {
  static func trim(
    _ result: LayoutResult,
    graph: LayoutGraph,
    customGeometries: [String: any ShapeGeometry]
  ) -> LayoutResult {
    var nodeLookup: [String: (center: Point, size: Size, node: LayoutNode)] = [:]

    func buildLookup(positioned: [PositionedNode], input: [LayoutNode]) {
      let inputMap = Dictionary(input.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      for pNode in positioned {
        if let iNode = inputMap[pNode.id] {
          let center = Point(x: pNode.x + pNode.width / 2, y: pNode.y + pNode.height / 2)
          let size = Size(width: pNode.width, height: pNode.height)
          nodeLookup[pNode.id] = (center, size, iNode)
        }
        if !pNode.children.isEmpty {
          let childInput = inputMap[pNode.id]?.children ?? []
          buildLookup(positioned: pNode.children, input: childInput)
        }
      }
    }

    buildLookup(positioned: result.nodes, input: graph.nodes)

    // Also flatten nested input nodes not yet in lookup
    func flattenInput(_ nodes: [LayoutNode]) {
      for node in nodes {
        if nodeLookup[node.id] == nil {
          // Node not in positioned output — skip
        }
        flattenInput(node.children)
      }
    }
    flattenInput(graph.nodes)

    let trimmedEdges = result.edges.map { edge -> PositionedEdge in
      guard edge.points.count >= 2,
            let srcInfo = nodeLookup[edge.source],
            let tgtInfo = nodeLookup[edge.target] else {
        return edge
      }

      let originalPoints = edge.points
      var points = originalPoints

      // Compute both trims from original points so they don't affect each other
      let srcGeometry = customGeometries[edge.source] ?? srcInfo.node.shape.geometry
      if originalPoints.count >= 2 {
        let nextPoint = originalPoints[1]
        points[0] = srcGeometry.intersect(center: srcInfo.center, size: srcInfo.size, outsidePoint: nextPoint)
      }

      let tgtGeometry = customGeometries[edge.target] ?? tgtInfo.node.shape.geometry
      if originalPoints.count >= 2 {
        let prevPoint = originalPoints[originalPoints.count - 2]
        points[points.count - 1] = tgtGeometry.intersect(center: tgtInfo.center, size: tgtInfo.size, outsidePoint: prevPoint)
      }

      points = removeZeroLengthSegments(points)

      return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: points, label: edge.label)
    }

    return LayoutResult(nodes: result.nodes, edges: trimmedEdges, size: result.size)
  }

  private static func removeZeroLengthSegments(_ points: [Point]) -> [Point] {
    guard points.count > 1 else { return points }
    var result = [points[0]]
    for i in 1..<points.count {
      let prev = result.last!
      if abs(points[i].x - prev.x) > 1e-6 || abs(points[i].y - prev.y) > 1e-6 {
        result.append(points[i])
      }
    }
    if result.count < 2 && points.count >= 2 {
      result = [points.first!, points.last!]
    }
    return result
  }
}
