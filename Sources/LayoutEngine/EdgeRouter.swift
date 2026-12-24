import Foundation

/// Routes edges between positioned nodes.
enum EdgeRouter {

  static func routePolyline(source: Point, target: Point) -> [Point] {
    [source, target]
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

  /// Leaves out points that lie on the line between their neighbours.
  static func simplified(_ points: [Point]) -> [Point] {
    var result: [Point] = []
    for point in points {
      if let last = result.last, last.distance(to: point) < 1e-6 { continue }
      if result.count > 1 {
        let (first, middle) = (result[result.count - 2], result[result.count - 1])
        let detour = first.distance(to: middle) + middle.distance(to: point) - first.distance(to: point)
        if detour < 1e-6 { result.removeLast() }
      }
      result.append(point)
    }
    return result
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
