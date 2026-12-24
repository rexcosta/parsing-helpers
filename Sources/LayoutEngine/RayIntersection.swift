import Foundation

/// Shared geometry utilities for ray-shape intersection calculations.
enum RayIntersection {

  /// Intersect a ray from `center` toward `outside` with an axis-aligned bounding box.
  static func rayAABB(center: Point, hw: Double, hh: Double, outside: Point) -> Point {
    let dx = outside.x - center.x
    let dy = outside.y - center.y

    guard dx != 0 || dy != 0 else { return center }

    let absDx = abs(dx)
    let absDy = abs(dy)

    let tX = absDx > 0 ? hw / absDx : Double.infinity
    let tY = absDy > 0 ? hh / absDy : Double.infinity
    let t = min(tX, tY)

    return Point(x: center.x + dx * t, y: center.y + dy * t)
  }

  /// Intersect a ray from `center` toward `outside` with a circle.
  static func rayCircle(center: Point, radius: Double, outside: Point) -> Point {
    let dx = outside.x - center.x
    let dy = outside.y - center.y
    let dist = (dx * dx + dy * dy).squareRoot()

    guard dist > 0 else { return Point(x: center.x + radius, y: center.y) }

    return Point(
      x: center.x + dx / dist * radius,
      y: center.y + dy / dist * radius
    )
  }

  /// Intersect a ray from `center` toward `outside` with an ellipse.
  static func rayEllipse(center: Point, a: Double, b: Double, outside: Point) -> Point {
    let dx = outside.x - center.x
    let dy = outside.y - center.y

    guard dx != 0 || dy != 0 else { return Point(x: center.x + a, y: center.y) }

    let denom = (dx * dx) / (a * a) + (dy * dy) / (b * b)
    let t = 1.0 / denom.squareRoot()

    return Point(x: center.x + dx * t, y: center.y + dy * t)
  }

  /// Intersect a ray from `center` toward `outside` with a convex polygon.
  static func rayPolygon(center: Point, vertices: [Point], outside: Point) -> Point {
    var bestPoint = outside
    var bestDist = Double.infinity

    for i in 0..<vertices.count {
      let j = (i + 1) % vertices.count
      if let p = raySegment(from: center, to: outside, segA: vertices[i], segB: vertices[j]) {
        let d = center.distance(to: p)
        if d < bestDist {
          bestDist = d
          bestPoint = p
        }
      }
    }

    return bestPoint
  }

  /// Intersect a ray (from → to) with a line segment (segA → segB).
  static func raySegment(from: Point, to: Point, segA: Point, segB: Point) -> Point? {
    let dx = to.x - from.x
    let dy = to.y - from.y
    let sx = segB.x - segA.x
    let sy = segB.y - segA.y

    let denom = dx * sy - dy * sx
    guard abs(denom) > 1e-10 else { return nil }

    let t = ((segA.x - from.x) * sy - (segA.y - from.y) * sx) / denom
    let u = ((segA.x - from.x) * dy - (segA.y - from.y) * dx) / denom

    guard t >= 0 && u >= 0 && u <= 1 else { return nil }

    return Point(x: from.x + t * dx, y: from.y + t * dy)
  }
}
