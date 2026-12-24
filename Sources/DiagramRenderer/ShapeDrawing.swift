import SwiftUI
import LayoutEngine

/// Generates SwiftUI `Path` objects for all 15 node shapes.
enum ShapeDrawing {

  static func path(for shape: NodeShape, x: Double, y: Double, width: Double, height: Double) -> Path {
    switch shape {
    case .rectangle:
      return Path(CGRect(x: x, y: y, width: width, height: height))
    case .roundedRect:
      let r = min(width, height) * 0.2
      return Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: r)
    case .stadium:
      return stadiumPath(x: x, y: y, width: width, height: height)
    case .circle, .ellipse:
      return Path(ellipseIn: CGRect(x: x, y: y, width: width, height: height))
    case .diamond:
      return polygon(vertices: [
        CGPoint(x: x + width / 2, y: y),
        CGPoint(x: x + width, y: y + height / 2),
        CGPoint(x: x + width / 2, y: y + height),
        CGPoint(x: x, y: y + height / 2)
      ])
    case .hexagon:
      let indent = width * 0.25
      return polygon(vertices: [
        CGPoint(x: x + indent, y: y),
        CGPoint(x: x + width - indent, y: y),
        CGPoint(x: x + width, y: y + height / 2),
        CGPoint(x: x + width - indent, y: y + height),
        CGPoint(x: x + indent, y: y + height),
        CGPoint(x: x, y: y + height / 2)
      ])
    case .parallelogram:
      let s = width * 0.2
      return polygon(vertices: [
        CGPoint(x: x + s, y: y), CGPoint(x: x + width, y: y),
        CGPoint(x: x + width - s, y: y + height), CGPoint(x: x, y: y + height)
      ])
    case .parallelogramAlt:
      let s = width * 0.2
      return polygon(vertices: [
        CGPoint(x: x, y: y), CGPoint(x: x + width - s, y: y),
        CGPoint(x: x + width, y: y + height), CGPoint(x: x + s, y: y + height)
      ])
    case .trapezoid:
      let indent = width * 0.2
      return polygon(vertices: [
        CGPoint(x: x + indent, y: y), CGPoint(x: x + width - indent, y: y),
        CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)
      ])
    case .trapezoidAlt:
      let indent = width * 0.2
      return polygon(vertices: [
        CGPoint(x: x, y: y), CGPoint(x: x + width, y: y),
        CGPoint(x: x + width - indent, y: y + height), CGPoint(x: x + indent, y: y + height)
      ])
    case .subroutine:
      return subroutinePath(x: x, y: y, width: width, height: height)
    case .cylindrical:
      return cylindricalPath(x: x, y: y, width: width, height: height)
    case .doubleCircle:
      return doubleCirclePath(x: x, y: y, width: width, height: height)
    case .asymmetric:
      let notch = width * 0.3
      return polygon(vertices: [
        CGPoint(x: x, y: y), CGPoint(x: x + width, y: y),
        CGPoint(x: x + width - notch, y: y + height / 2),
        CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)
      ])
    }
  }

  private static func polygon(vertices: [CGPoint]) -> Path {
    var path = Path()
    guard let first = vertices.first else { return path }
    path.move(to: first)
    for v in vertices.dropFirst() { path.addLine(to: v) }
    path.closeSubpath()
    return path
  }

  private static func stadiumPath(x: Double, y: Double, width: Double, height: Double) -> Path {
    let r = height / 2
    var path = Path()
    path.addArc(center: CGPoint(x: x + r, y: y + r), radius: r,
                startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
    path.addLine(to: CGPoint(x: x + width - r, y: y))
    path.addArc(center: CGPoint(x: x + width - r, y: y + r), radius: r,
                startAngle: .degrees(270), endAngle: .degrees(90), clockwise: false)
    path.addLine(to: CGPoint(x: x + r, y: y + height))
    path.closeSubpath()
    return path
  }

  private static func subroutinePath(x: Double, y: Double, width: Double, height: Double) -> Path {
    var path = Path()
    path.addRect(CGRect(x: x, y: y, width: width, height: height))
    let inset = width * 0.1
    path.move(to: CGPoint(x: x + inset, y: y))
    path.addLine(to: CGPoint(x: x + inset, y: y + height))
    path.move(to: CGPoint(x: x + width - inset, y: y))
    path.addLine(to: CGPoint(x: x + width - inset, y: y + height))
    return path
  }

  private static func cylindricalPath(x: Double, y: Double, width: Double, height: Double) -> Path {
    let eH = height * 0.2
    var path = Path()
    path.addEllipse(in: CGRect(x: x, y: y, width: width, height: eH * 2))
    path.move(to: CGPoint(x: x, y: y + eH))
    path.addLine(to: CGPoint(x: x, y: y + height - eH))
    path.addArc(center: CGPoint(x: x + width / 2, y: y + height - eH),
                radius: width / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
    path.addLine(to: CGPoint(x: x + width, y: y + eH))
    return path
  }

  private static func doubleCirclePath(x: Double, y: Double, width: Double, height: Double) -> Path {
    var path = Path()
    path.addEllipse(in: CGRect(x: x, y: y, width: width, height: height))
    let gap: Double = 4
    path.addEllipse(in: CGRect(x: x - gap, y: y - gap, width: width + gap * 2, height: height + gap * 2))
    return path
  }
}
