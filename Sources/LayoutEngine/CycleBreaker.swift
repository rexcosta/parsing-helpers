/// Phase 1 of the layered algorithm: break cycles by reversing edges.
enum CycleBreaker {

  @discardableResult
  static func breakCycles(
    nodes: [String],
    edges: inout [InternalEdge],
    strategy: LayeredOptions.CycleBreakingStrategy
  ) -> Set<String> {
    switch strategy {
    case .depthFirst, .modelOrder:
      return breakCyclesDFS(nodes: nodes, edges: &edges)
    case .greedy:
      return breakCyclesGreedy(nodes: nodes, edges: &edges)
    }
  }

  private static func breakCyclesDFS(nodes: [String], edges: inout [InternalEdge]) -> Set<String> {
    let outgoing = Dictionary(grouping: edges.indices) { edges[$0].source }
    /// Whether the walk is still below a node. `nil` if it has not been there.
    var isOpen: [String: Bool] = [:]
    var reversed: Set<String> = []

    for start in nodes where isOpen[start] == nil {
      isOpen[start] = true
      var path = [(node: start, next: 0)]
      while let (node, next) = path.last {
        guard let own = outgoing[node], next < own.count else {
          isOpen[node] = false
          path.removeLast()
          continue
        }
        path[path.count - 1].next += 1
        let target = edges[own[next]].target
        if isOpen[target] == nil {
          isOpen[target] = true
          path.append((target, 0))
        } else if isOpen[target] == true {
          edges[own[next]].reverse()
          reversed.insert(edges[own[next]].id)
        }
      }
    }
    return reversed
  }

  private static func breakCyclesGreedy(nodes: [String], edges: inout [InternalEdge]) -> Set<String> {
    var inDegree: [String: Int] = [:]
    var outDegree: [String: Int] = [:]
    for node in nodes { inDegree[node] = 0; outDegree[node] = 0 }
    for edge in edges {
      outDegree[edge.source, default: 0] += 1
      inDegree[edge.target, default: 0] += 1
    }

    let ordered = nodes.sorted { a, b in
      let diffA = (outDegree[a] ?? 0) - (inDegree[a] ?? 0)
      let diffB = (outDegree[b] ?? 0) - (inDegree[b] ?? 0)
      return diffA > diffB
    }

    let orderIndex = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($1, $0) })

    var reversed: Set<String> = []
    for i in 0..<edges.count {
      let srcOrder = orderIndex[edges[i].source] ?? 0
      let tgtOrder = orderIndex[edges[i].target] ?? 0
      if srcOrder > tgtOrder {
        edges[i].reverse()
        reversed.insert(edges[i].id)
      }
    }
    return reversed
  }
}
