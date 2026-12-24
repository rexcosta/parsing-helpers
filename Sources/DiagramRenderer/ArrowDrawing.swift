import SwiftUI
import LayoutEngine

/// Arrow head path generation and drawing.
enum ArrowDrawing {

  static func draw(
    at point: Point, angle: Double, style: ArrowStyle, size: Double,
    in context: inout GraphicsContext, color: Color
  ) {
    let cgPoint = CGPoint(x: point.x, y: point.y)
    let p = Self.path(for: style, at: cgPoint, angle: angle, size: size)
    guard !p.isEmpty else { return }

    switch style {
    case .none: break
    case .arrow, .diamond, .circle:
      context.fill(p, with: .color(color))
    case .openArrow, .cross:
      context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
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
    }
  }

  static func path(for style: ArrowStyle, at point: CGPoint, angle: Double, size: Double) -> Path {
    switch style {
    case .none: return Path()
    case .arrow: return arrowPath(at: point, angle: angle, size: size)
    case .openArrow: return openArrowPath(at: point, angle: angle, size: size)
    case .diamond: return diamondPath(at: point, angle: angle, size: size)
    case .circle: return circlePath(at: point, angle: angle, size: size)
    case .cross: return crossPath(at: point, angle: angle, size: size)
    }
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
