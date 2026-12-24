import SwiftUI
import LayoutEngine

/// Node shape + label drawing.
enum NodeDrawing {

  static func draw(_ node: PositionedNode, in context: inout GraphicsContext,
                   style: DiagramStyle, labelText: String?) {
    let shapePath = ShapeDrawing.path(for: node.shape, x: node.x, y: node.y,
                                      width: node.width, height: node.height)

    context.fill(shapePath, with: .color(style.resolvedNodeFill(for: node.id)))
    context.stroke(shapePath, with: .color(style.resolvedNodeStroke(for: node.id)),
                   lineWidth: style.resolvedNodeStrokeWidth(for: node.id))

    if let text = labelText {
      let font = Font.system(size: style.nodeFontSize)
      let resolved = context.resolve(
        Text(text).font(font).foregroundColor(style.resolvedNodeFontColor(for: node.id))
      )
      context.draw(resolved, at: CGPoint(x: node.x + node.width / 2, y: node.y + node.height / 2), anchor: .center)
    }
  }

  /// The frame of a group and its title, without the nodes inside.
  static func drawGroup(_ node: PositionedNode, in context: inout GraphicsContext,
                        style: DiagramStyle, labelText: String?) {
    // Group background
    let bgPath = Path(roundedRect: CGRect(x: node.x, y: node.y, width: node.width, height: node.height),
                      cornerRadius: style.groupCornerRadius)

    let fillColor = style.nodeStyles[node.id]?.fillColor ?? style.groupFillColor
    context.fill(bgPath, with: .color(fillColor))

    let strokeColor = style.nodeStyles[node.id]?.strokeColor ?? style.groupStrokeColor
    let strokeWidth = style.nodeStyles[node.id]?.strokeWidth ?? style.groupStrokeWidth
    var strokeStyle = style.groupStrokePattern.strokeStyle
    strokeStyle.lineWidth = strokeWidth
    context.stroke(bgPath, with: .color(strokeColor), style: strokeStyle)

    // Group label (top-center)
    if let text = labelText {
      let font = Font.system(size: style.nodeFontSize)
      let resolved = context.resolve(
        Text(text).font(font).foregroundColor(style.resolvedNodeFontColor(for: node.id))
      )
      let labelY = node.y + style.groupCornerRadius + style.nodeFontSize / 2
      context.draw(resolved, at: CGPoint(x: node.x + node.width / 2, y: labelY), anchor: .center)
    }
  }
}
