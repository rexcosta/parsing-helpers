/// Built-in node shapes: the 15 shapes of the flowchart parser, and a bar.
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
  /// A bar across the flow, such as a fork in a state diagram. `width` is how long it is, and `height` how thick. The
  /// layered layout turns it if the flow around it is horizontal.
  case bar
}

extension NodeShape {
  /// Returns the shape geometry implementation for edge intersection calculations.
  public var geometry: any ShapeGeometry { NodeShapeGeometry(shape: self) }
}
