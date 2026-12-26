/// The outline of a node shape. The layout ends its arrows there, and `DiagramRenderer` draws it.
package enum ShapeOutline {
  /// Straight lines between corners. The places are measured from the middle of the shape.
  case polygon([Point])
  /// A box around the middle whose corners are quarters of an ellipse. Radii of half the size make a circle or an ellipse.
  case box(Size, radii: Size)
}

extension NodeShape {
  /// The outline of a node with this size.
  package func outline(of size: Size) -> ShapeOutline {
    let (x, y) = (size.width / 2, size.height / 2)
    func corners(_ places: (Double, Double)...) -> ShapeOutline { .polygon(places.map { Point(x: $0.0 * x, y: $0.1 * y) }) }
    func circle(_ radius: Double) -> ShapeOutline {
      .box(Size(width: 2 * radius, height: 2 * radius), radii: Size(width: radius, height: radius))
    }
    return switch self {
    case .rectangle, .subroutine, .bar, .person: .box(size, radii: Size(width: 0, height: 0))
    case .roundedRect: .box(size, radii: Size(width: min(x, y) * 0.2, height: min(x, y) * 0.2))
    case .stadium: .box(size, radii: Size(width: min(x, y), height: min(x, y)))
    case .cylindrical: .box(size, radii: Size(width: x, height: y * 0.2))
    case .ellipse: .box(size, radii: Size(width: x, height: y))
    case .circle: circle(min(x, y))
    case .doubleCircle: circle(min(x, y) + 4)
    case .diamond: corners((0, -1), (1, 0), (0, 1), (-1, 0))
    case .hexagon: corners((-0.75, -1), (0.75, -1), (1, 0), (0.75, 1), (-0.75, 1), (-1, 0))
    case .parallelogram: corners((-0.8, -1), (1, -1), (0.8, 1), (-1, 1))
    case .parallelogramAlt: corners((-1, -1), (0.8, -1), (1, 1), (-0.8, 1))
    case .trapezoid: corners((-0.8, -1), (0.8, -1), (1, 1), (-1, 1))
    case .trapezoidAlt: corners((-1, -1), (1, -1), (0.8, 1), (-0.8, 1))
    case .asymmetric: corners((-1, -1), (1, -1), (1, 1), (-1, 1), (-0.7, 0))
    }
  }
}

/// Finds the border of a built-in shape.
struct NodeShapeGeometry: ShapeGeometry {
  let shape: NodeShape

  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    switch shape.outline(of: size) {
    case .polygon(let corners):
      let vertices = corners.map { Point(x: center.x + $0.x, y: center.y + $0.y) }
      return RayIntersection.rayPolygon(center: center, vertices: vertices, outside: outsidePoint)
        ?? NodeShape.rectangle.geometry.intersect(center: center, size: size, outsidePoint: outsidePoint)
    case .box(let size, let radii):
      return RayIntersection.rayRoundedBox(center: center, size: size, radii: radii, outside: outsidePoint)
    }
  }
}
