import SwiftUI
import LayoutEngine

/// Generates SwiftUI `Path` objects for all node shapes.
enum ShapeDrawing {

  /// The closed outline. The layout ends the arrows on it, except for a person: there it is only the head.
  static func outline(of shape: NodeShape, in rect: CGRect) -> Path {
    if shape == .person { return Path(ellipseIn: person(in: rect).head) }
    switch shape.outline(of: Size(width: rect.width, height: rect.height)) {
    case .polygon(let corners):
      var path = Path()
      path.addLines(corners.map { CGPoint(x: rect.midX + $0.x, y: rect.midY + $0.y) })
      path.closeSubpath()
      return path
    case .box(let size, let radii):
      return roundedBox(rect.insetBy(dx: (rect.width - size.width) / 2, dy: (rect.height - size.height) / 2), radii: radii)
    }
  }

  /// A box whose corners are quarters of an ellipse, curve by curve. In an app that is built for macOS 26, SwiftUI
  /// fills `Path(roundedRect:cornerSize:)` beyond its border if the two radii differ. The tests do not show that,
  /// because they run in `xctest`.
  private static func roundedBox(_ box: CGRect, radii: Size) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: box.midX, y: box.minY))
    for (x, y, isLevel) in [(box.maxX, box.minY, true), (box.maxX, box.maxY, false), (box.minX, box.maxY, true), (box.minX, box.minY, false)] {
      let beside = CGPoint(x: x + (x == box.maxX ? -radii.width : radii.width), y: y)
      let above = CGPoint(x: x, y: y + (y == box.maxY ? -radii.height : radii.height))
      let (start, end) = isLevel ? (beside, above) : (above, beside)
      // How far the handles of a curve reach towards the corner, so that four of them make a circle
      func handle(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + (x - point.x) * 0.5522847498, y: point.y + (y - point.y) * 0.5522847498)
      }
      path.addLine(to: start)
      path.addCurve(to: end, control1: handle(start), control2: handle(end))
    }
    path.closeSubpath()
    return path
  }

  /// A person in the middle of a box, as large as it can be there: the head, then the body, the arms and the legs.
  private static func person(in rect: CGRect) -> (head: CGRect, body: [[CGPoint]]) {
    let height = min(rect.height, rect.width / 0.54), head = height * 0.36
    func place(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.midX + x * height, y: rect.midY + (y - 0.5) * height) }
    return (
      CGRect(x: rect.midX - head / 2, y: place(0, 0).y, width: head, height: head),
      [[place(0, 0.36), place(0, 0.7)], [place(-0.27, 0.48), place(0.27, 0.48)], [place(-0.22, 1), place(0, 0.7), place(0.22, 1)]]
    )
  }

  /// The middle of the part that is free for a text: below the lid of a cylinder, and beside the notch of a flag.
  static func textMiddle(of shape: NodeShape, in rect: CGRect) -> CGPoint {
    switch shape {
    case .cylindrical: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.05)
    case .asymmetric: CGPoint(x: rect.midX + rect.width * 0.075, y: rect.midY)
    default: CGPoint(x: rect.midX, y: rect.midY)
    }
  }

  /// The lines inside of the outline, if the shape has any, and the body of a person.
  static func details(of shape: NodeShape, in rect: CGRect) -> Path {
    var path = Path()
    switch shape {
    case .subroutine:
      let inset = rect.width * 0.1
      for x in [rect.minX + inset, rect.maxX - inset] {
        path.move(to: CGPoint(x: x, y: rect.minY))
        path.addLine(to: CGPoint(x: x, y: rect.maxY))
      }
    case .cylindrical:
      // The front half of the lid
      let lid = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.2)
      path.addPath(Path(ellipseIn: lid).trimmedPath(from: 0, to: 0.5))
    case .doubleCircle:
      path = outline(of: .circle, in: rect)
    case .person:
      person(in: rect).body.forEach { path.addLines($0) }
    default:
      break
    }
    return path
  }
}
