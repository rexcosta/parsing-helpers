import Foundation

/// Shared geometry utilities for ray-shape intersection calculations.
enum RayIntersection {

  /// Intersect a ray from `center` toward `outside` with a box whose corners are quarters of an ellipse.
  static func rayRoundedBox(center: Point, size: Size, radii: Size, outside: Point) -> Point {
    let dx = outside.x - center.x
    let dy = outside.y - center.y

    guard dx != 0 || dy != 0 else { return Point(x: center.x + size.width / 2, y: center.y) }

    // Where the ray meets the frame, as a share of its way to the outside point
    var t = min(size.width / 2 / abs(dx), size.height / 2 / abs(dy))
    // The middle of the ellipse in that corner, from the center
    let x = size.width / 2 - radii.width, y = size.height / 2 - radii.height
    if radii.width > 0, radii.height > 0, abs(dx) * t > x, abs(dy) * t > y {
      let u = abs(dx) / radii.width, v = abs(dy) / radii.height, a = x / radii.width, b = y / radii.height
      // |t * (u, v) - (a, b)| = 1, and the ray leaves the ellipse at the larger solution
      let half = u * a + v * b, square = u * u + v * v
      t = (half + max(0, half * half - square * (a * a + b * b - 1)).squareRoot()) / square
    }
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
