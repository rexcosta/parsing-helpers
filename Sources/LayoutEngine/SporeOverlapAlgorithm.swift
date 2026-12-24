import Foundation

/// Post-processor that removes node overlaps while preserving relative ordering.
enum SporeOverlapAlgorithm {

  static func process(_ result: LayoutResult, options: SporeOverlapOptions?) -> LayoutResult {
    let opts = options ?? .default
    var nodes = result.nodes
    guard nodes.count > 1 else { return result }

    let speed = opts.overlapRemovalSpeed
    let maxIterations = 100

    for _ in 0..<maxIterations {
      var hasOverlap = false

      for i in 0..<nodes.count {
        for j in (i + 1)..<nodes.count {
          let overlapX = min(nodes[i].x + nodes[i].width, nodes[j].x + nodes[j].width) - max(nodes[i].x, nodes[j].x)
          let overlapY = min(nodes[i].y + nodes[i].height, nodes[j].y + nodes[j].height) - max(nodes[i].y, nodes[j].y)

          if overlapX > 0 && overlapY > 0 {
            hasOverlap = true

            let centerIX = nodes[i].x + nodes[i].width / 2
            let centerIY = nodes[i].y + nodes[i].height / 2
            let centerJX = nodes[j].x + nodes[j].width / 2
            let centerJY = nodes[j].y + nodes[j].height / 2

            var dx = centerJX - centerIX
            var dy = centerJY - centerIY
            let dist = (dx * dx + dy * dy).squareRoot()

            if dist < 1e-10 { dx = 1; dy = 0 } else { dx /= dist; dy /= dist }

            let pushX: Double
            let pushY: Double
            if overlapX < overlapY {
              pushX = overlapX / 2 * speed * (dx >= 0 ? 1 : -1)
              pushY = 0
            } else {
              pushX = 0
              pushY = overlapY / 2 * speed * (dy >= 0 ? 1 : -1)
            }

            nodes[i] = PositionedNode(id: nodes[i].id, x: nodes[i].x - pushX, y: nodes[i].y - pushY, width: nodes[i].width, height: nodes[i].height, shape: nodes[i].shape, children: nodes[i].children)
            nodes[j] = PositionedNode(id: nodes[j].id, x: nodes[j].x + pushX, y: nodes[j].y + pushY, width: nodes[j].width, height: nodes[j].height, shape: nodes[j].shape, children: nodes[j].children)
          }
        }
      }

      if !hasOverlap { break }
    }

    let minX = nodes.map(\.x).min() ?? 0
    let minY = nodes.map(\.y).min() ?? 0
    nodes = nodes.map {
      PositionedNode(id: $0.id, x: $0.x - minX, y: $0.y - minY, width: $0.width, height: $0.height, shape: $0.shape, children: $0.children)
    }

    let maxX = nodes.map { $0.x + $0.width }.max() ?? 0
    let maxY = nodes.map { $0.y + $0.height }.max() ?? 0

    return LayoutResult(nodes: nodes, edges: result.edges, size: Size(width: maxX, height: maxY))
  }
}
