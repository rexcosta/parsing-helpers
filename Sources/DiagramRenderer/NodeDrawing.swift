import SwiftUI
import LayoutEngine

/// Node shape + label drawing.
enum NodeDrawing {

  static func draw(_ node: PositionedNode, in context: inout GraphicsContext,
                   style: DiagramStyle, labelText: String?, table: NodeTable?) {
    var rect = CGRect(x: node.x, y: node.y, width: node.width, height: node.height)
    var textMiddle = ShapeDrawing.textMiddle(of: node.shape, in: rect)
    // The text of a person stands beside the figure, so all of the box is filled.
    let filled = node.shape == .person ? Path(rect) : nil
    if node.shape == .person, let labelText {
      // The figure stands above its text.
      let height = TextSize.of(labelText, fontSize: style.nodeFontSize).height, gap = style.nodeFontSize / 4
      textMiddle.y = rect.maxY - gap - height / 2
      rect.origin.y += gap
      rect.size.height = max(0, rect.height - height - 3 * gap)
    }
    let outline = ShapeDrawing.outline(of: node.shape, in: rect)
    let details = ShapeDrawing.details(of: node.shape, in: rect)

    context.fill(filled ?? outline, with: .color(style.resolvedNodeFill(for: node.id)))
    if node.shape == .doubleCircle, let innerFill = style.nodeStyles[node.id]?.innerFillColor {
      context.fill(details, with: .color(innerFill))
    }
    let contents = table?.contents(fontSize: style.nodeFontSize)
    var lines = Path()
    for y in contents?.lines ?? [] {
      lines.move(to: CGPoint(x: rect.minX, y: rect.minY + y))
      lines.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + y))
    }
    var strokeStyle = style.nodeStyles[node.id]?.strokePattern?.strokeStyle ?? StrokeStyle()
    strokeStyle.lineWidth = style.resolvedNodeStrokeWidth(for: node.id)
    for path in [outline, details, lines] {
      context.stroke(path, with: .color(style.resolvedNodeStroke(for: node.id)), style: strokeStyle)
    }

    let fontColor = style.resolvedNodeFontColor(for: node.id)
    if let contents {
      // Alone, the title is in the middle of the box.
      let shift = contents.lines.isEmpty && contents.cells.isEmpty ? (rect.height - contents.size.height) / 2 : 0
      for (cell, top) in contents.title {
        TextDrawing.draw(cell, at: CGPoint(x: rect.midX, y: rect.minY + top + shift), .top, fontSize: style.nodeFontSize, color: fontColor, in: &context)
      }
      for (cell, left, top) in contents.cells {
        TextDrawing.draw(cell, at: CGPoint(x: rect.minX + left, y: rect.minY + top), .topLeading, fontSize: style.nodeFontSize, color: fontColor, in: &context)
      }
    } else if let text = labelText {
      TextDrawing.draw(text, middle: textMiddle, fontSize: style.nodeFontSize, color: fontColor, in: &context)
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
    var strokeStyle = (style.nodeStyles[node.id]?.strokePattern ?? style.groupStrokePattern).strokeStyle
    strokeStyle.lineWidth = strokeWidth
    context.stroke(bgPath, with: .color(strokeColor), style: strokeStyle)

    // Group label (top-center)
    if let text = labelText {
      let firstLine = CGPoint(x: node.x + node.width / 2, y: node.y + style.groupCornerRadius + style.nodeFontSize / 2)
      TextDrawing.draw(text, firstLine: firstLine, fontSize: style.nodeFontSize,
                       color: style.resolvedNodeFontColor(for: node.id), in: &context)
    }
  }
}
