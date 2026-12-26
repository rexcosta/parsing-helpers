import Foundation

/// Routes edges between positioned nodes.
enum EdgeRouter {

  /// How far a text at an end of an edge is away from the line, so that it is clear of the head there.
  static let textDistance = 8.0
  /// How far it is away from the node.
  static let textMargin = 4.0

  static func routePolyline(source: Point, target: Point) -> [Point] {
    [source, target]
  }

  /// - Parameter turn: how far down the flow the line turns. Without it, that is in the middle.
  static func routeOrthogonal(
    source: Point, target: Point, direction: LayoutFlowDirection, turn: Double? = nil
  ) -> [Point] {
    if abs(source.x - target.x) < 1e-6 || abs(source.y - target.y) < 1e-6 { return [source, target] }
    if direction.isVertical {
      let midY = turn ?? (source.y + target.y) / 2
      return [source, Point(x: source.x, y: midY), Point(x: target.x, y: midY), target]
    } else {
      let midX = turn ?? (source.x + target.x) / 2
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

  /// The direction from a line to its right side, for somebody who walks along it. It has no length if the line has none.
  static func side(from start: Point, to end: Point) -> Point {
    let length = start.distance(to: end)
    return length > 0 ? Point(x: (start.y - end.y) / length, y: (end.x - start.x) / length) : Point(x: 0, y: 0)
  }

  /// The same line further to its right side. With a negative distance it is the left side.
  static func shifted(_ points: [Point], by distance: Double) -> [Point] {
    let sides = zip(points, points.dropFirst()).map { side(from: $0, to: $1) }
    return points.enumerated().map { number, point in
      // At a bend, both pieces move.
      let before = sides[max(number - 1, 0)], after = sides[min(number, sides.count - 1)]
      let share = distance / (1 + before.x * after.x + before.y * after.y)
      return Point(x: point.x + (before.x + after.x) * share, y: point.y + (before.y + after.y) * share)
    }
  }

  /// The place of a text beside the first piece of a line: on the right, or below if the line is more level than upright.
  /// - Parameter place: any place on the side of the line where the text has to be, if that is not the usual one.
  static func positionLabel(atStartOf points: [Point], labelSize: LabelSize, near place: PositionedLabel? = nil) -> PositionedLabel? {
    guard points.count >= 2 else { return nil }
    let start = points[0], length = start.distance(to: points[1]), (width, height) = (labelSize.width, labelSize.height)
    let along = length > 0 ? Point(x: (points[1].x - start.x) / length, y: (points[1].y - start.y) / length) : Point(x: 0, y: 1)
    var side = abs(along.x) > abs(along.y) ? (along.x > 0 ? 1.0 : -1) : (along.y > 0 ? -1.0 : 1)
    if let place { side = along.x * (place.y - start.y) - along.y * (place.x - start.x) < 0 ? -1 : 1 }
    let across = Point(x: -along.y * side, y: along.x * side)
    let near = textMargin + (abs(along.x) * width + abs(along.y) * height) / 2
    let far = textDistance + (abs(across.x) * width + abs(across.y) * height) / 2
    return PositionedLabel(x: start.x + along.x * near + across.x * far, y: start.y + along.y * near + across.y * far, width: width, height: height)
  }

  /// The place of a text on a line, or beside it.
  /// - Parameter share: how far along the line, from 0 to 1
  /// - Parameter side: 1 for the right side, -1 for the left side, and 0 for a text on the line
  static func positionLabel(along points: [Point], labelSize: LabelSize, share: Double = 0.5, side: Double = 0) -> PositionedLabel {
    func label(at place: Point, between start: Point, and end: Point) -> PositionedLabel {
      let across = Self.side(from: start, to: end)
      let distance = side * (textMargin + (abs(across.x) * labelSize.width + abs(across.y) * labelSize.height) / 2)
      return PositionedLabel(x: place.x + across.x * distance, y: place.y + across.y * distance, width: labelSize.width, height: labelSize.height)
    }
    guard points.count >= 2 else {
      let p = points.first ?? Point(x: 0, y: 0)
      return label(at: p, between: p, and: p)
    }

    var totalLength: Double = 0
    for i in 0..<(points.count - 1) {
      totalLength += points[i].distance(to: points[i + 1])
    }

    let wantedLength = totalLength * share
    var accumulated: Double = 0

    for i in 0..<(points.count - 1) {
      let segLength = points[i].distance(to: points[i + 1])
      if accumulated + segLength >= wantedLength {
        let t = segLength > 0 ? (wantedLength - accumulated) / segLength : 0
        let midX = points[i].x + (points[i + 1].x - points[i].x) * t
        let midY = points[i].y + (points[i + 1].y - points[i].y) * t
        return label(at: Point(x: midX, y: midY), between: points[i], and: points[i + 1])
      }
      accumulated += segLength
    }

    return label(at: points[points.count / 2], between: points[points.count / 2 - 1], and: points[points.count / 2])
  }
}
