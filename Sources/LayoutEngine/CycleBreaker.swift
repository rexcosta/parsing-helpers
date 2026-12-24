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
    var adj: [String: [(index: Int, target: String)]] = [:]
    for (i, edge) in edges.enumerated() {
      adj[edge.source, default: []].append((i, edge.target))
    }

    var visited: Set<String> = []
    var inStack: Set<String> = []
    var reversed: Set<String> = []

    func dfs(_ node: String) {
      if visited.contains(node) { return }
      visited.insert(node)
      inStack.insert(node)

      for (edgeIndex, target) in adj[node] ?? [] {
        if inStack.contains(target) {
          edges[edgeIndex].reverse()
          reversed.insert(edges[edgeIndex].id)
        } else if !visited.contains(target) {
          dfs(target)
        }
      }

      inStack.remove(node)
    }

    for node in nodes { dfs(node) }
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
