import SwiftUI
import LayoutEngine
import Foundation

/// Edge path drawing with curve modes, arrow heads, and labels.
enum EdgeDrawing {

  static func draw(_ edge: PositionedEdge, in context: inout GraphicsContext, style: DiagramStyle) {
    guard edge.points.count >= 2 else { return }

    let strokeColor = style.resolvedEdgeStroke(for: edge.id)
    let strokeWidth = style.resolvedEdgeStrokeWidth(for: edge.id)
    let targetArrow = style.resolvedTargetArrow(for: edge.id)
    let sourceArrow = style.resolvedSourceArrow(for: edge.id)
    var points = edge.points
    for arrow in [targetArrow, sourceArrow] {
      // The first round cuts the end, the second one the start.
      points = Array(shortened(points, by: ArrowDrawing.cover(of: arrow, size: style.arrowSize, lineWidth: strokeWidth)).reversed())
    }
    let cgPoints = points.map { CGPoint(x: $0.x, y: $0.y) }

    let edgePath: Path
    switch style.edgeCurveMode {
    case .straight: edgePath = CurveHelpers.straightPath(through: cgPoints)
    case .roundedCorners: edgePath = CurveHelpers.roundedCornersPath(through: cgPoints, radius: 8)
    case .spline: edgePath = CurveHelpers.splinePath(through: cgPoints)
    }

    var strokeStyle = style.edgeStyles[edge.id]?.strokePattern?.strokeStyle ?? StrokeStyle()
    strokeStyle.lineWidth = strokeWidth
    context.stroke(edgePath, with: .color(strokeColor), style: strokeStyle)

    // Target arrow
    if targetArrow != .none {
      let last = edge.points[edge.points.count - 1]
      let prev = edge.points[edge.points.count - 2]
      let angle = atan2(last.y - prev.y, last.x - prev.x)
      ArrowDrawing.draw(at: last, angle: angle, style: targetArrow,
                        size: style.arrowSize, in: &context, color: strokeColor)
    }

    // Source arrow
    if sourceArrow != .none {
      let first = edge.points[0], second = edge.points[1]
      let angle = atan2(first.y - second.y, first.x - second.x)
      ArrowDrawing.draw(at: first, angle: angle, style: sourceArrow,
                        size: style.arrowSize, in: &context, color: strokeColor)
    }
  }

  /// The line without its last part. Its last bend stays, because a head that is longer than the last piece covers it.
  private static func shortened(_ points: [Point], by length: Double) -> [Point] {
    guard length > 0, points.count >= 2 else { return points }
    let last = points[points.count - 1], before = points[points.count - 2]
    let whole = before.distance(to: last)
    guard whole > length else { return Array(points.dropLast()) }
    let share = length / whole
    return points.dropLast() + [Point(x: last.x + (before.x - last.x) * share, y: last.y + (before.y - last.y) * share)]
  }

  static func drawLabel(_ label: PositionedLabel, text: String,
                        in context: inout GraphicsContext, style: DiagramStyle) {
    let textSize = CGSize(width: label.width + 8, height: label.height + 4)
    let bgRect = CGRect(
      x: label.x - textSize.width / 2, y: label.y - textSize.height / 2,
      width: textSize.width, height: textSize.height
    )
    context.fill(Path(roundedRect: bgRect, cornerRadius: 3), with: .color(style.edgeLabelBackground))

    TextDrawing.draw(text, middle: CGPoint(x: label.x, y: label.y), fontSize: style.edgeFontSize, color: style.edgeFontColor, in: &context)
  }
}
