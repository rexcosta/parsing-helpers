import SwiftUI
import LayoutEngine
import Foundation

/// Edge path drawing with curve modes, arrow heads, and labels.
enum EdgeDrawing {

  static func draw(_ edge: PositionedEdge, in context: inout GraphicsContext, style: DiagramStyle) {
    guard edge.points.count >= 2 else { return }

    let cgPoints = edge.points.map { CGPoint(x: $0.x, y: $0.y) }
    let strokeColor = style.resolvedEdgeStroke(for: edge.id)
    let strokeWidth = style.resolvedEdgeStrokeWidth(for: edge.id)

    let edgePath: Path
    switch style.edgeCurveMode {
    case .straight: edgePath = CurveHelpers.straightPath(through: cgPoints)
    case .roundedCorners: edgePath = CurveHelpers.roundedCornersPath(through: cgPoints, radius: 8)
    case .spline: edgePath = CurveHelpers.splinePath(through: cgPoints)
    }

    context.stroke(edgePath, with: .color(strokeColor), lineWidth: strokeWidth)

    // Target arrow
    let targetArrow = style.resolvedTargetArrow(for: edge.id)
    if targetArrow != .none && edge.points.count >= 2 {
      let last = edge.points[edge.points.count - 1]
      let prev = edge.points[edge.points.count - 2]
      let angle = atan2(last.y - prev.y, last.x - prev.x)
      ArrowDrawing.draw(at: last, angle: angle, style: targetArrow,
                        size: style.arrowSize, in: &context, color: strokeColor)
    }

    // Source arrow
    let sourceArrow = style.resolvedSourceArrow(for: edge.id)
    if sourceArrow != .none && edge.points.count >= 2 {
      let first = edge.points[0], second = edge.points[1]
      let angle = atan2(first.y - second.y, first.x - second.x)
      ArrowDrawing.draw(at: first, angle: angle, style: sourceArrow,
                        size: style.arrowSize, in: &context, color: strokeColor)
    }
  }

  static func drawLabel(_ label: PositionedLabel, text: String,
                        in context: inout GraphicsContext, style: DiagramStyle) {
    let textSize = CGSize(width: label.width + 8, height: label.height + 4)
    let bgRect = CGRect(
      x: label.x - textSize.width / 2, y: label.y - textSize.height / 2,
      width: textSize.width, height: textSize.height
    )
    context.fill(Path(roundedRect: bgRect, cornerRadius: 3), with: .color(style.edgeLabelBackground))

    let font = Font.system(size: style.edgeFontSize)
    let resolved = context.resolve(Text(text).font(font).foregroundColor(style.edgeFontColor))
    context.draw(resolved, at: CGPoint(x: label.x, y: label.y), anchor: .center)
  }
}
