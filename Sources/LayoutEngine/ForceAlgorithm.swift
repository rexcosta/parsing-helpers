import Foundation

/// Force-directed layout using spring-electrical model with simulated annealing.
enum ForceAlgorithm {

  static func layout(_ graph: LayoutGraph) -> LayoutResult {
    guard !graph.nodes.isEmpty else {
      return LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
    }

    let opts = graph.options.forceOptions ?? .default
    let n = graph.nodes.count
    let nodeIDs = graph.nodes.map(\.id)
    let idIndex = Dictionary(uniqueKeysWithValues: nodeIDs.enumerated().map { ($1, $0) })

    var edgePairs: [(Int, Int)] = []
    for edge in graph.edges {
      if let i = idIndex[edge.source], let j = idIndex[edge.target] {
        edgePairs.append((i, j))
      }
    }

    var px = [Double](repeating: 0, count: n)
    var py = [Double](repeating: 0, count: n)
    let initRadius = opts.repulsion.squareRoot()
    for i in 0..<n {
      let angle = 2.0 * Double.pi * Double(i) / Double(n)
      px[i] = cos(angle) * initRadius
      py[i] = sin(angle) * initRadius
    }

    var temperature = opts.temperature
    let coolingFactor = 0.95

    for _ in 0..<opts.iterationLimit {
      var fx = [Double](repeating: 0, count: n)
      var fy = [Double](repeating: 0, count: n)

      if opts.useBarnesHut && n > 10 {
        let minX = px.min()! - 100
        let minY = py.min()! - 100
        let maxX = px.max()! + 100
        let maxY = py.max()! + 100
        var tree = QuadTree(bounds: (minX, minY, maxX, maxY))
        for i in 0..<n { tree.insert(index: i, x: px[i], y: py[i]) }

        for i in 0..<n {
          let (rfx, rfy) = tree.calculateForce(px: px[i], py: py[i], repulsion: opts.repulsion)
          fx[i] += rfx
          fy[i] += rfy
        }
      } else {
        for i in 0..<n {
          for j in (i+1)..<n {
            let dx = px[i] - px[j]
            let dy = py[i] - py[j]
            let distSq = dx * dx + dy * dy
            guard distSq > 1e-10 else { continue }
            let dist = distSq.squareRoot()
            let force = opts.repulsion / distSq
            let fx_ij = force * dx / dist
            let fy_ij = force * dy / dist
            fx[i] += fx_ij; fy[i] += fy_ij
            fx[j] -= fx_ij; fy[j] -= fy_ij
          }
        }
      }

      for (i, j) in edgePairs {
        let dx = px[j] - px[i]
        let dy = py[j] - py[i]
        let dist = (dx * dx + dy * dy).squareRoot()
        guard dist > 1e-10 else { continue }
        let force = opts.attractionEdge * dist
        let fx_ij = force * dx / dist
        let fy_ij = force * dy / dist
        fx[i] += fx_ij; fy[i] += fy_ij
        fx[j] -= fx_ij; fy[j] -= fy_ij
      }

      for i in 0..<n {
        let fMag = (fx[i] * fx[i] + fy[i] * fy[i]).squareRoot()
        if fMag > temperature && fMag > 1e-10 {
          px[i] += fx[i] / fMag * temperature
          py[i] += fy[i] / fMag * temperature
        } else {
          px[i] += fx[i]
          py[i] += fy[i]
        }
      }

      temperature *= coolingFactor
      if temperature < 0.01 { break }
    }

    let positions = (0..<n).map { (px[$0], py[$0]) }
    return StressAlgorithm.buildResult(graph: graph, nodeIDs: nodeIDs, positions: positions)
  }
}
