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
  public var geometry: any ShapeGeometry { NodeShapeGeometry(shape: self) }
}
