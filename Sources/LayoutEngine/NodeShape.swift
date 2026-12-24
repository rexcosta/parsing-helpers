/// Built-in node shapes matching the 15 flowchart parser shapes.
public enum NodeShape: String, Sendable, Equatable, Hashable, Codable {
  case rectangle
  case roundedRect
  case stadium
  case circle
  case ellipse
  case diamond
  case hexagon
  case parallelogram
  case parallelogramAlt
  case trapezoid
  case trapezoidAlt
  case subroutine
  case cylindrical
  case doubleCircle
  case asymmetric
}

extension NodeShape {
  /// Returns the shape geometry implementation for edge intersection calculations.
  public var geometry: any ShapeGeometry {
    switch self {
    case .rectangle:        return RectangleGeometry()
    case .roundedRect:      return RoundedRectGeometry()
    case .stadium:          return StadiumGeometry()
    case .circle:           return CircleGeometry()
    case .ellipse:          return EllipseGeometry()
    case .diamond:          return DiamondGeometry()
    case .hexagon:          return HexagonGeometry()
    case .parallelogram:    return ParallelogramGeometry(reversed: false)
    case .parallelogramAlt: return ParallelogramGeometry(reversed: true)
    case .trapezoid:        return TrapezoidGeometry(inverted: false)
    case .trapezoidAlt:     return TrapezoidGeometry(inverted: true)
    case .subroutine:       return RectangleGeometry()
    case .cylindrical:      return CylindricalGeometry()
    case .doubleCircle:     return DoubleCircleGeometry()
    case .asymmetric:       return AsymmetricGeometry()
    }
  }
}
