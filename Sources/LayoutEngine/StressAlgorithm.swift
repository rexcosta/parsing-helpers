import Foundation

/// Stress minimization layout algorithm.
enum StressAlgorithm {

  static func layout(_ graph: LayoutGraph) -> LayoutResult {
    guard !graph.nodes.isEmpty else {
      return LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
    }

    let opts = graph.options.stressOptions ?? .default
    let nodeIDs = graph.nodes.map(\.id)
    let n = nodeIDs.count
    let idIndex = Dictionary(uniqueKeysWithValues: nodeIDs.enumerated().map { ($1, $0) })

    var adj: [[Int]] = Array(repeating: [], count: n)
    for edge in graph.edges {
      if let i = idIndex[edge.source], let j = idIndex[edge.target] {
        adj[i].append(j)
        adj[j].append(i)
      }
    }

    let dist = allPairsShortestPaths(adj: adj, n: n)

    var positions: [(Double, Double)] = (0..<n).map { i in
      let angle = 2.0 * Double.pi * Double(i) / Double(n)
      return (cos(angle) * opts.desiredEdgeLength, sin(angle) * opts.desiredEdgeLength)
    }

    // Gauss-Seidel stress majorization (sequential updates)
    for _ in 0..<opts.iterationLimit {
      var totalStress: Double = 0

      for i in 0..<n {
        var wx: Double = 0, wy: Double = 0, wSum: Double = 0

        for j in 0..<n where i != j {
          let d = Double(dist[i][j]) * opts.desiredEdgeLength
          guard d > 0 else { continue }

          let dx = positions[i].0 - positions[j].0
          let dy = positions[i].1 - positions[j].1
          let actualDist = (dx * dx + dy * dy).squareRoot()

          let w = 1.0 / (d * d)
          wSum += w

          if actualDist > 1e-10 {
            wx += w * (positions[j].0 + d * dx / actualDist)
            wy += w * (positions[j].1 + d * dy / actualDist)
            totalStress += w * (actualDist - d) * (actualDist - d)
          } else {
            wx += w * (positions[j].0 + d)
            wy += w * positions[j].1
          }
        }

        if wSum > 0 {
          // Update position immediately (Gauss-Seidel)
          positions[i] = (wx / wSum, wy / wSum)
        }
      }

      if totalStress < opts.convergenceTolerance { break }
    }

    return buildResult(graph: graph, nodeIDs: nodeIDs, positions: positions)
  }

  private static func allPairsShortestPaths(adj: [[Int]], n: Int) -> [[Int]] {
    var dist = Array(repeating: Array(repeating: Int.max / 2, count: n), count: n)

    for source in 0..<n {
      dist[source][source] = 0
      var queue = [source]
      var head = 0
      while head < queue.count {
        let u = queue[head]
        head += 1
        for v in adj[u] {
          if dist[source][v] > dist[source][u] + 1 {
            dist[source][v] = dist[source][u] + 1
            queue.append(v)
          }
        }
      }
    }

    for i in 0..<n {
      for j in 0..<n {
        if dist[i][j] >= Int.max / 2 { dist[i][j] = n }
      }
    }

    return dist
  }

  static func buildResult(
    graph: LayoutGraph, nodeIDs: [String], positions: [(Double, Double)]
  ) -> LayoutResult {
    let minX = positions.map(\.0).min() ?? 0
    let minY = positions.map(\.1).min() ?? 0

    let nodeMap = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
    let positionedNodes = nodeIDs.enumerated().map { (i, id) -> PositionedNode in
      let node = nodeMap[id]!
      return PositionedNode(
        id: id, x: positions[i].0 - minX, y: positions[i].1 - minY,
        width: node.width, height: node.height, shape: node.shape, children: []
      )
    }

    let posMap = Dictionary(uniqueKeysWithValues: positionedNodes.map { ($0.id, $0) })
    let positionedEdges = graph.edges.map { edge -> PositionedEdge in
      let src = posMap[edge.source]
      let tgt = posMap[edge.target]
      guard let src, let tgt else {
        return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: [], label: nil)
      }
      let srcCenter = Point(x: src.x + src.width / 2, y: src.y + src.height / 2)
      let tgtCenter = Point(x: tgt.x + tgt.width / 2, y: tgt.y + tgt.height / 2)
      let points = EdgeRouter.routePolyline(source: srcCenter, target: tgtCenter)
      let label = edge.label.map { EdgeRouter.positionLabel(along: points, labelSize: $0) }
      return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: points, label: label)
    }

    let maxX = positionedNodes.map { $0.x + $0.width }.max() ?? 0
    let maxY = positionedNodes.map { $0.y + $0.height }.max() ?? 0

    return LayoutResult(nodes: positionedNodes, edges: positionedEdges, size: Size(width: maxX, height: maxY))
  }
}
