/// Phase 3 of the layered algorithm: reorder nodes within layers to minimize edge crossings.
enum CrossingMinimizer {

  static func minimize(
    layers: inout [[String]],
    edges: [InternalEdge],
    strategy: LayeredOptions.CrossingMinimizationStrategy
  ) {
    guard layers.count > 1 else { return }

    var successors: [String: [String]] = [:]
    var predecessors: [String: [String]] = [:]
    for edge in edges {
      successors[edge.source, default: []].append(edge.target)
      predecessors[edge.target, default: []].append(edge.source)
    }

    let sweeps = 4
    for sweep in 0..<sweeps {
      if sweep % 2 == 0 {
        for i in 0..<(layers.count - 1) {
          let positionMap = indexMap(layers[i])
          layers[i + 1] = reorder(layer: layers[i + 1], neighbors: predecessors, positionMap: positionMap, strategy: strategy)
        }
      } else {
        for i in stride(from: layers.count - 1, through: 1, by: -1) {
          let positionMap = indexMap(layers[i])
          layers[i - 1] = reorder(layer: layers[i - 1], neighbors: successors, positionMap: positionMap, strategy: strategy)
        }
      }
    }
  }

  private static func indexMap(_ layer: [String]) -> [String: Int] {
    Dictionary(uniqueKeysWithValues: layer.enumerated().map { ($1, $0) })
  }

  private static func reorder(
    layer: [String],
    neighbors: [String: [String]],
    positionMap: [String: Int],
    strategy: LayeredOptions.CrossingMinimizationStrategy
  ) -> [String] {
    var scored: [(node: String, value: Double)] = []

    for node in layer {
      let nbrs = (neighbors[node] ?? []).compactMap { positionMap[$0] }
      let value: Double
      if nbrs.isEmpty {
        value = Double(layer.firstIndex(of: node) ?? 0)
      } else {
        switch strategy {
        case .barycenter:
          value = Double(nbrs.reduce(0, +)) / Double(nbrs.count)
        case .median:
          let sorted = nbrs.sorted()
          value = Double(sorted[sorted.count / 2])
        }
      }
      scored.append((node, value))
    }

    return scored.sorted { $0.value < $1.value }.map(\.node)
  }
}
