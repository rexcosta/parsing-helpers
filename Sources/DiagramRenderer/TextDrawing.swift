import SwiftUI

/// Draws texts with several lines.
enum TextDrawing {

  /// Draws a text around its middle.
  static func draw(_ text: String, middle: CGPoint, fontSize: Double, color: Color, in context: inout GraphicsContext) {
    let lines = lines(of: .init(text), fontSize: fontSize, color: color, in: context)
    let height = lines.reduce(0) { $0 + $1.height }
    draw(lines, at: CGPoint(x: middle.x, y: middle.y - height / 2), .top, in: &context)
  }

  /// Draws a text below the middle of its first line.
  static func draw(_ text: String, firstLine: CGPoint, fontSize: Double, color: Color, in context: inout GraphicsContext) {
    let lines = lines(of: .init(text), fontSize: fontSize, color: color, in: context)
    draw(lines, at: CGPoint(x: firstLine.x, y: firstLine.y - lines[0].height / 2), .top, in: &context)
  }

  /// Draws a text of a table below a point: `.top` puts each line in the middle, and `.topLeading` to the right of it.
  static func draw(
    _ cell: NodeTable.Cell, at point: CGPoint, _ anchor: UnitPoint, fontSize: Double, color: Color, in context: inout GraphicsContext
  ) {
    draw(lines(of: cell, fontSize: fontSize, color: color, in: context), at: point, anchor, in: &context)
  }

  private typealias Line = (text: GraphicsContext.ResolvedText, height: Double)

  private static func lines(of cell: NodeTable.Cell, fontSize: Double, color: Color, in context: GraphicsContext) -> [Line] {
    let unlimited = CGSize(width: Double.infinity, height: Double.infinity)
    return cell.text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
      // A text without a letter would have no height.
      let text = Text(line.isEmpty ? " " : String(line)).font(.system(size: fontSize)).foregroundColor(color)
        .bold(cell.isBold).italic(cell.isItalic).underline(cell.isUnderlined)
      let resolved = context.resolve(text)
      return (resolved, resolved.measure(in: unlimited).height)
    }
  }

  private static func draw(_ lines: [Line], at point: CGPoint, _ anchor: UnitPoint, in context: inout GraphicsContext) {
    var point = point
    for line in lines {
      context.draw(line.text, at: point, anchor: anchor)
      point.y += line.height
    }
  }
}
