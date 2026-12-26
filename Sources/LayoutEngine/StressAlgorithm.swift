import Foundation

/// Stress minimization layout algorithm.
enum StressAlgorithm {

  static func layout(_ graph: LayoutGraph, customGeometries: [String: any ShapeGeometry] = [:]) -> LayoutResult {
    GroupedLayout.layout(graph, customGeometries: customGeometries, places: places)
  }

  private static func places(of graph: LayoutGraph) -> [Point] {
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

    return positions.map { Point(x: $0.0, y: $0.1) }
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
}
