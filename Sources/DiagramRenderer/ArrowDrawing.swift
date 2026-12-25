import SwiftUI
import LayoutEngine

/// Arrow head path generation and drawing.
enum ArrowDrawing {

  static func draw(
    at point: Point, angle: Double, style: ArrowStyle, size: Double, lineWidth: Double,
    in context: inout GraphicsContext, color: Color
  ) {
    let cgPoint = CGPoint(x: point.x, y: point.y)
    let p = Self.path(for: style, at: cgPoint, angle: angle, size: size, lineWidth: lineWidth)
    guard !p.isEmpty else { return }

    switch style {
    case .none: break
    case .arrow, .diamond, .circle:
      context.fill(p, with: .color(color))
    case .openArrow, .cross:
      context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
    case .hollowArrow, .hollowDiamond, .hollowCircle, .one, .zeroOrOne, .oneOrMore, .zeroOrMore:
      context.stroke(p, with: .color(color), lineWidth: outlineWidth(size: size, lineWidth: lineWidth))
    }
  }

  /// How long before its end a line of this width stops. The head covers the rest, and the line does not stick out
  /// beside the tip.
  static func cover(of style: ArrowStyle, size: Double, lineWidth: Double) -> Double {
    switch style {
    case .none, .cross: 0
    case .openArrow: min(lineWidth, size)
    case .arrow, .circle: max(size - 1, 0)
    case .diamond: max(size * 1.5 - 1, 0)
    case .hollowArrow, .hollowDiamond, .hollowCircle, .one, .zeroOrOne, .oneOrMore, .zeroOrMore:
      outline(of: style, size: size, lineWidth: lineWidth).boundingRect.maxX
    }
  }

  static func path(for style: ArrowStyle, at point: CGPoint, angle: Double, size: Double, lineWidth: Double) -> Path {
    switch style {
    case .none: return Path()
    case .arrow: return arrowPath(at: point, angle: angle, size: size)
    case .openArrow: return openArrowPath(at: point, angle: angle, size: size)
    case .diamond: return diamondPath(at: point, angle: angle, size: size)
    case .circle: return circlePath(at: point, angle: angle, size: size)
    case .cross: return crossPath(at: point, angle: angle, size: size)
    case .hollowArrow, .hollowDiamond, .hollowCircle, .one, .zeroOrOne, .oneOrMore, .zeroOrMore:
      return outline(of: style, size: size, lineWidth: lineWidth)
        .applying(CGAffineTransform(translationX: point.x, y: point.y).rotated(by: angle + .pi))
    }
  }

  /// The lines of a hollow head, or of an end that says how many, are as wide as the line. They leave something of the inside.
  private static func outlineWidth(size: Double, lineWidth: Double) -> Double { min(lineWidth, size / 4) }

  /// The middle of these lines: x is the way back from the point, and y the way to the side. The line of the arrow ends behind
  /// them, so what it has inside is drawn here.
  private static func outline(of style: ArrowStyle, size: Double, lineWidth: Double) -> Path {
    let width = outlineWidth(size: size, lineWidth: lineWidth)
    var path = Path()

    /// Corners with the same distance to a middle on all sides. The outer border of the line goes through them.
    func addCorners(_ corners: [(x: Double, y: Double)], middle: Double, distance: Double) {
      let share = 1 - width / 2 / distance
      path.addLines(corners.map { CGPoint(x: middle + ($0.x - middle) * share, y: $0.y * share) })
      path.closeSubpath()
    }
    func addCircle(middle: Double, radius: Double) {
      let radius = radius - width / 2
      path.addEllipse(in: CGRect(x: middle - radius, y: -radius, width: 2 * radius, height: 2 * radius))
    }
    func addLine(from start: (x: Double, y: Double), to end: (x: Double, y: Double)) {
      path.move(to: CGPoint(x: start.x, y: start.y))
      path.addLine(to: CGPoint(x: end.x, y: end.y))
    }
    func addBar(at place: Double) { addLine(from: (place, -0.6 * size), to: (place, 0.6 * size)) }
    func addToes() { for side in [-0.6, 0, 0.6] { addLine(from: (size, 0), to: (0, side * size)) } }

    switch style {
    case .hollowArrow:
      let length = 1.5 * size, half = 0.75 * size, side = (length * length + half * half).squareRoot()
      let distance = length * half / (side + half)
      addCorners([(0, 0), (length, half), (length, -half)], middle: length - distance, distance: distance)
    case .hollowDiamond:
      let length = 0.75 * size, half = 0.5 * size
      let distance = length * half / (length * length + half * half).squareRoot()
      addCorners([(0, 0), (length, half), (2 * length, 0), (length, -half)], middle: length, distance: distance)
    case .hollowCircle:
      addCircle(middle: size / 2, radius: size / 2)
    case .one:
      addBar(at: size / 2)
      addBar(at: size)
      addLine(from: (0, 0), to: (size, 0))
    case .zeroOrOne:
      addBar(at: size / 2)
      addLine(from: (0, 0), to: (0.85 * size + width / 2, 0))
      addCircle(middle: 1.25 * size, radius: 0.4 * size)
    case .oneOrMore:
      addToes()
      addLine(from: (size, 0), to: (1.4 * size, 0))
      addBar(at: 1.4 * size)
    case .zeroOrMore:
      addToes()
      addCircle(middle: 1.4 * size - width / 2, radius: 0.4 * size)
    case .none, .arrow, .openArrow, .diamond, .circle, .cross:
      break
    }
    return path
  }

  static func arrowPath(at point: CGPoint, angle: Double, size: Double) -> Path {
    let hw = size / 2
    var path = Path()
    let left = CGPoint(
      x: point.x - cos(angle) * size + sin(angle) * hw,
      y: point.y - sin(angle) * size - cos(angle) * hw
    )
    let right = CGPoint(
      x: point.x - cos(angle) * size - sin(angle) * hw,
      y: point.y - sin(angle) * size + cos(angle) * hw
    )
    path.move(to: point)
    path.addLine(to: left)
    path.addLine(to: right)
    path.closeSubpath()
    return path
  }

  static func openArrowPath(at point: CGPoint, angle: Double, size: Double) -> Path {
    let hw = size / 2
    var path = Path()
    let left = CGPoint(
      x: point.x - cos(angle) * size + sin(angle) * hw,
      y: point.y - sin(angle) * size - cos(angle) * hw
    )
    let right = CGPoint(
      x: point.x - cos(angle) * size - sin(angle) * hw,
      y: point.y - sin(angle) * size + cos(angle) * hw
    )
    path.move(to: left)
    path.addLine(to: point)
    path.addLine(to: right)
    return path
  }

  static func diamondPath(at point: CGPoint, angle: Double, size: Double) -> Path {
    let length = size * 1.5, hw = size / 2
    var path = Path()
    let left = CGPoint(
      x: point.x - cos(angle) * length / 2 + sin(angle) * hw,
      y: point.y - sin(angle) * length / 2 - cos(angle) * hw
    )
    let back = CGPoint(x: point.x - cos(angle) * length, y: point.y - sin(angle) * length)
    let right = CGPoint(
      x: point.x - cos(angle) * length / 2 - sin(angle) * hw,
      y: point.y - sin(angle) * length / 2 + cos(angle) * hw
    )
    path.move(to: point)
    path.addLine(to: left)
    path.addLine(to: back)
    path.addLine(to: right)
    path.closeSubpath()
    return path
  }

  /// A circle that touches the point from outside.
  static func circlePath(at point: CGPoint, angle: Double, size: Double) -> Path {
    let r = size / 2
    let center = CGPoint(x: point.x - cos(angle) * r, y: point.y - sin(angle) * r)
    return Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: size, height: size))
  }

  /// Two bars across the line, a little in front of the point.
  static func crossPath(at point: CGPoint, angle: Double, size: Double) -> Path {
    let arm = size * 0.5
    let center = CGPoint(x: point.x - cos(angle) * size * 0.75, y: point.y - sin(angle) * size * 0.75)
    var path = Path()
    for side in [-1.0, 1.0] {
      let bar = CGPoint(x: (cos(angle) - side * sin(angle)) * arm, y: (sin(angle) + side * cos(angle)) * arm)
      path.move(to: CGPoint(x: center.x - bar.x, y: center.y - bar.y))
      path.addLine(to: CGPoint(x: center.x + bar.x, y: center.y + bar.y))
    }
    return path
  }
}
