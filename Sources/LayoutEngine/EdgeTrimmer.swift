/// Trims edge endpoints to node shape boundaries.
enum EdgeTrimmer {

  private struct Place {
    var center: Point
    var size: Size
    var geometry: any ShapeGeometry
    /// The groups around the node.
    var groups: [String]
  }

  static func trim(_ result: LayoutResult, customGeometries: [String: any ShapeGeometry]) -> LayoutResult {
    var places: [String: Place] = [:]
    var open = result.nodes.map { (node: $0, groups: [String]()) }
    while let (node, groups) = open.popLast() {
      places[node.id] = Place(
        center: Point(x: node.x + node.width / 2, y: node.y + node.height / 2),
        size: Size(width: node.width, height: node.height),
        geometry: customGeometries[node.id] ?? node.shape.geometry,
        groups: groups
      )
      for child in node.children { open.append((child, groups + [node.id])) }
    }

    var trimmed = result
    for (number, edge) in result.edges.enumerated() {
      guard edge.points.count >= 2, let source = places[edge.source], let target = places[edge.target] else { continue }
      var points = edge.points
      let last = points.count - 1
      // An edge between a group and its own content starts or ends on the border of the group already.
      if !target.groups.contains(edge.source) { points[0] = cut(from: edge.points[0], to: edge.points[1], at: source) }
      if !source.groups.contains(edge.target) { points[last] = cut(from: edge.points[last], to: edge.points[last - 1], at: target) }
      trimmed.edges[number].points = removeZeroLengthSegments(points)
    }
    return trimmed
  }

  /// The point where a line that starts inside of a node leaves it.
  private static func cut(from inside: Point, to outside: Point, at place: Place) -> Point {
    func border(towards point: Point) -> Point {
      let border = place.geometry.intersect(center: place.center, size: place.size, outsidePoint: point)
      return border.x.isFinite && border.y.isFinite ? border : place.center
    }
    func isInside(_ point: Point) -> Bool {
      place.center.distance(to: point) <= place.center.distance(to: border(towards: point))
    }
    // A geometry looks from the center. A line that starts there, or not inside of the shape, needs one look.
    guard inside.distance(to: place.center) > 1e-6, isInside(inside), !isInside(outside) else { return border(towards: outside) }
    var (near, far) = (inside, outside)
    for _ in 0..<50 {
      let middle = Point(x: (near.x + far.x) / 2, y: (near.y + far.y) / 2)
      if isInside(middle) { near = middle } else { far = middle }
    }
    return near
  }

  private static func removeZeroLengthSegments(_ points: [Point]) -> [Point] {
    guard points.count > 1 else { return points }
    var result = [points[0]]
    for i in 1..<points.count {
      let prev = result.last!
      if abs(points[i].x - prev.x) > 1e-6 || abs(points[i].y - prev.y) > 1e-6 {
        result.append(points[i])
      }
    }
    if result.count < 2 && points.count >= 2 {
      result = [points.first!, points.last!]
    }
    return result
  }
}
