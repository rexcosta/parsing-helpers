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
    guard nodes != result.nodes else { return result }

    let minX = nodes.map(\.x).min() ?? 0
    let minY = nodes.map(\.y).min() ?? 0
    nodes = nodes.map {
      PositionedNode(id: $0.id, x: $0.x - minX, y: $0.y - minY, width: $0.width, height: $0.height, shape: $0.shape, children: $0.children)
    }

    let maxX = nodes.map { $0.x + $0.width }.max() ?? 0
    let maxY = nodes.map { $0.y + $0.height }.max() ?? 0

    return LayoutResult(nodes: nodes, edges: move(result.edges, from: result.nodes, to: nodes), size: Size(width: maxX, height: maxY))
  }

  /// Each end of an edge moves with its node, and what lies between them moves by a share of both.
  private static func move(_ edges: [PositionedEdge], from old: [PositionedNode], to new: [PositionedNode]) -> [PositionedEdge] {
    let moves = Dictionary(
      zip(old, new).map { ($0.id, Point(x: $1.x - $0.x, y: $1.y - $0.y)) }, uniquingKeysWith: { first, _ in first }
    )
    return edges.map { edge in
      guard let source = moves[edge.source], let target = moves[edge.target], edge.points.count > 1 else { return edge }
      func moved(_ x: Double, _ y: Double, share: Double) -> Point {
        Point(x: x + source.x * (1 - share) + target.x * share, y: y + source.y * (1 - share) + target.y * share)
      }
      var edge = edge
      let last = Double(edge.points.count - 1), start = edge.points[0], end = edge.points.last!
      /// How far along the way a text stands, from 0 to 1
      func share(of label: PositionedLabel) -> Double {
        let (dx, dy) = (end.x - start.x, end.y - start.y), square = dx * dx + dy * dy
        return square > 0 ? ((label.x - start.x) * dx + (label.y - start.y) * dy) / square : 0.5
      }
      edge.points = edge.points.enumerated().map { moved($1.x, $1.y, share: Double($0) / last) }
      func moved(_ label: PositionedLabel, share: Double) -> PositionedLabel {
        let place = moved(label.x, label.y, share: share)
        return PositionedLabel(x: place.x, y: place.y, width: label.width, height: label.height)
      }
      edge.label = edge.label.map { moved($0, share: share(of: $0)) }
      edge.sourceLabel = edge.sourceLabel.map { moved($0, share: 0) }
      edge.targetLabel = edge.targetLabel.map { moved($0, share: 1) }
      return edge
    }
  }
}
