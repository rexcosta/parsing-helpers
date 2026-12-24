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
    case .openArrow:
      context.stroke(p, with: .color(color), lineWidth: 1.5)
    }
  }

  static func path(for style: ArrowStyle, at point: CGPoint, angle: Double, size: Double) -> Path {
    switch style {
    case .none: return Path()
    case .arrow: return arrowPath(at: point, angle: angle, size: size)
    case .openArrow: return openArrowPath(at: point, angle: angle, size: size)
    case .diamond: return diamondPath(at: point, angle: angle, size: size)
    case .circle: return circlePath(at: point, size: size)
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

  static func circlePath(at point: CGPoint, size: Double) -> Path {
    let r = size / 2
    return Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: size, height: size))
  }
}
