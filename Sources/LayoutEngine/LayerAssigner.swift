/// Phase 2 of the layered algorithm: assign each node to a layer (rank).
enum LayerAssigner {

  static func assign(nodes: [String], edges: [InternalEdge]) -> [String: Int] {
    var successors: [String: [String]] = [:]
    var predecessors: [String: [String]] = [:]
    for node in nodes { successors[node] = []; predecessors[node] = [] }
    for edge in edges {
      successors[edge.source, default: []].append(edge.target)
      predecessors[edge.target, default: []].append(edge.source)
    }

    let roots = nodes.filter { (predecessors[$0] ?? []).isEmpty }

    var layers: [String: Int] = [:]
    for node in nodes { layers[node] = 0 }

    var inDegree: [String: Int] = [:]
    for node in nodes { inDegree[node] = (predecessors[node] ?? []).count }

    var visited: Set<String> = []
    var topoQueue = roots
    while !topoQueue.isEmpty {
      let node = topoQueue.removeFirst()
      visited.insert(node)

      for next in successors[node] ?? [] {
        let newLayer = (layers[node] ?? 0) + 1
        if newLayer > (layers[next] ?? 0) {
          layers[next] = newLayer
        }
        inDegree[next, default: 0] -= 1
        if inDegree[next] == 0 {
          topoQueue.append(next)
        }
      }
    }

    for node in nodes {
      if !visited.contains(node) { layers[node] = 0 }
    }

    return layers
  }
}
