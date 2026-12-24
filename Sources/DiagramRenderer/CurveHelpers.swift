import SwiftUI
import Foundation

/// Curve construction helpers for edge rendering.
enum CurveHelpers {

  static func straightPath(through points: [CGPoint]) -> Path {
    var path = Path()
    guard let first = points.first else { return path }
    path.move(to: first)
    for point in points.dropFirst() { path.addLine(to: point) }
    return path
  }

  static func roundedCornersPath(through points: [CGPoint], radius: Double) -> Path {
    var path = Path()
    guard points.count >= 2 else {
      if let p = points.first { path.move(to: p) }
      return path
    }
    if points.count == 2 {
      path.move(to: points[0]); path.addLine(to: points[1]); return path
    }

    path.move(to: points[0])
    for i in 1..<(points.count - 1) {
      let prev = points[i - 1], curr = points[i], next = points[i + 1]
      let d1 = dist(prev, curr), d2 = dist(curr, next)
      let r = min(radius, d1 / 2, d2 / 2)

      let beforeX = curr.x + (prev.x - curr.x) / d1 * r
      let beforeY = curr.y + (prev.y - curr.y) / d1 * r
      path.addLine(to: CGPoint(x: beforeX, y: beforeY))

      let afterX = curr.x + (next.x - curr.x) / d2 * r
      let afterY = curr.y + (next.y - curr.y) / d2 * r
      path.addQuadCurve(to: CGPoint(x: afterX, y: afterY), control: curr)
    }
    path.addLine(to: points.last!)
    return path
  }

  /// Centripetal Catmull-Rom spline (α = 0.5) converted to cubic Bézier.
  static func splinePath(through points: [CGPoint]) -> Path {
    var path = Path()
    guard points.count >= 2 else {
      if let p = points.first { path.move(to: p) }
      return path
    }
    if points.count == 2 {
      path.move(to: points[0]); path.addLine(to: points[1]); return path
    }

    path.move(to: points[0])
    let extended = [points[0]] + points + [points[points.count - 1]]

    for i in 1..<(extended.count - 2) {
      let (cp1, cp2) = catmullRomToBezier(
        p0: extended[i - 1], p1: extended[i], p2: extended[i + 1], p3: extended[i + 2], alpha: 0.5
      )
      path.addCurve(to: extended[i + 1], control1: cp1, control2: cp2)
    }
    return path
  }

  private static func catmullRomToBezier(
    p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, alpha: Double
  ) -> (CGPoint, CGPoint) {
    let dt0 = max(pow(dist(p0, p1), alpha), 1e-4)
    let dt1 = max(pow(dist(p1, p2), alpha), 1e-4)
    let dt2 = max(pow(dist(p2, p3), alpha), 1e-4)

    let t1x = (p1.x - p0.x) / dt0 - (p2.x - p0.x) / (dt0 + dt1) + (p2.x - p1.x) / dt1
    let t1y = (p1.y - p0.y) / dt0 - (p2.y - p0.y) / (dt0 + dt1) + (p2.y - p1.y) / dt1
    let t2x = (p2.x - p1.x) / dt1 - (p3.x - p1.x) / (dt1 + dt2) + (p3.x - p2.x) / dt2
    let t2y = (p2.y - p1.y) / dt1 - (p3.y - p1.y) / (dt1 + dt2) + (p3.y - p2.y) / dt2

    return (
      CGPoint(x: p1.x + t1x * dt1 / 3, y: p1.y + t1y * dt1 / 3),
      CGPoint(x: p2.x - t2x * dt1 / 3, y: p2.y - t2y * dt1 / 3)
    )
  }

  private static func dist(_ a: CGPoint, _ b: CGPoint) -> Double {
    let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
    return (dx * dx + dy * dy).squareRoot()
  }
}
