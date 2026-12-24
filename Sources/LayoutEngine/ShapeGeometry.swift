/// Protocol for computing edge-to-boundary intersection points.
///
/// Given a line from `outsidePoint` toward the shape centered at `center`
/// with the given `size`, returns the intersection point on the shape boundary.
public protocol ShapeGeometry: Sendable {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point
}
