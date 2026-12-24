/// Phase 2 of the layered algorithm: assign each node to a layer (rank).
enum LayerAssigner {

  /// Puts every node below all nodes that point to it. A node that nothing points to stands directly above its nearest
  /// target. The edges must not form a cycle.
  static func assign(nodes: [String], edges: [InternalEdge]) -> [String: Int] {
    var targets: [String: [String]] = [:]
    var open: [String: Int] = [:]
    for edge in edges {
      targets[edge.source, default: []].append(edge.target)
      open[edge.target, default: 0] += 1
    }

    var layers: [String: Int] = [:]
    for node in nodes { layers[node] = 0 }
    let roots = nodes.filter { open[$0] == nil }
    var queue = roots
    var done = 0
    while done < queue.count {
      let node = queue[done]
      done += 1
      for target in targets[node] ?? [] {
        layers[target] = max(layers[target]!, layers[node]! + 1)
        open[target]! -= 1
        if open[target] == 0 { queue.append(target) }
      }
    }
    for root in roots {
      if let nearest = targets[root]?.map({ layers[$0]! }).min() { layers[root] = nearest - 1 }
    }
    return layers
  }
}
