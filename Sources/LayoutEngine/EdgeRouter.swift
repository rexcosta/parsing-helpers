import Foundation

/// Routes edges between positioned nodes.
enum EdgeRouter {

  static func routePolyline(source: Point, target: Point) -> [Point] {
    [source, target]
  }

  static func routeParallelPolyline(
    source: Point, target: Point, edgeSpacing: Double, edgeIndex: Int, totalParallel: Int
  ) -> [Point] {
    guard totalParallel > 1 else { return [source, target] }

    let dx = target.x - source.x
    let dy = target.y - source.y
    let dist = (dx * dx + dy * dy).squareRoot()
    guard dist > 1e-10 else { return [source, target] }

    let px = -dy / dist
    let py = dx / dist

    let centerIndex = Double(totalParallel - 1) / 2.0
    let offset = (Double(edgeIndex) - centerIndex) * edgeSpacing

    let mid = Point(
      x: (source.x + target.x) / 2 + px * offset,
      y: (source.y + target.y) / 2 + py * offset
    )

    return [source, mid, target]
  }

  static func routeOrthogonal(
    source: Point, target: Point, direction: LayoutFlowDirection
  ) -> [Point] {
    let isVertical = direction == .topToBottom || direction == .bottomToTop

    if isVertical {
      let midY = (source.y + target.y) / 2
      if abs(source.x - target.x) < 1e-6 {
        return [source, target]
      }
      return [source, Point(x: source.x, y: midY), Point(x: target.x, y: midY), target]
    } else {
      let midX = (source.x + target.x) / 2
      if abs(source.y - target.y) < 1e-6 {
        return [source, target]
      }
      return [source, Point(x: midX, y: source.y), Point(x: midX, y: target.y), target]
    }
  }

  static func routeSelfLoop(
    nodeCenter: Point, nodeSize: Size, edgeSpacing: Double, loopIndex: Int
  ) -> [Point] {
    let hw = nodeSize.width / 2
    let hh = nodeSize.height / 2
    let offset = edgeSpacing * Double(loopIndex + 1)

    let exitX = nodeCenter.x + hw * 0.5
    let enterX = nodeCenter.x - hw * 0.5
    let topY = nodeCenter.y - hh
    let loopTop = topY - offset - edgeSpacing

    return [
      Point(x: exitX, y: topY),
      Point(x: exitX, y: loopTop),
      Point(x: enterX, y: loopTop),
      Point(x: enterX, y: topY)
    ]
  }

  static func positionLabel(along points: [Point], labelSize: LabelSize) -> PositionedLabel {
    guard points.count >= 2 else {
      let p = points.first ?? Point(x: 0, y: 0)
      return PositionedLabel(x: p.x, y: p.y, width: labelSize.width, height: labelSize.height)
    }

    var totalLength: Double = 0
    for i in 0..<(points.count - 1) {
      totalLength += points[i].distance(to: points[i + 1])
    }

    let halfLength = totalLength / 2
    var accumulated: Double = 0

    for i in 0..<(points.count - 1) {
      let segLength = points[i].distance(to: points[i + 1])
      if accumulated + segLength >= halfLength {
        let t = (halfLength - accumulated) / segLength
        let midX = points[i].x + (points[i + 1].x - points[i].x) * t
        let midY = points[i].y + (points[i + 1].y - points[i].y) * t
        return PositionedLabel(x: midX, y: midY, width: labelSize.width, height: labelSize.height)
      }
      accumulated += segLength
    }

    let mid = points[points.count / 2]
    return PositionedLabel(x: mid.x, y: mid.y, width: labelSize.width, height: labelSize.height)
  }
}
