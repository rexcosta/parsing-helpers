import SwiftUI

/// Draws texts with several lines, each line in the middle.
enum TextDrawing {

  /// Draws a text around its middle.
  static func draw(_ text: String, middle: CGPoint, fontSize: Double, color: Color, in context: inout GraphicsContext) {
    let lines = lines(of: text, fontSize: fontSize, color: color, in: context)
    let height = lines.reduce(0) { $0 + $1.height }
    draw(lines, x: middle.x, top: middle.y - height / 2, in: &context)
  }

  /// Draws a text below the middle of its first line.
  static func draw(_ text: String, firstLine: CGPoint, fontSize: Double, color: Color, in context: inout GraphicsContext) {
    let lines = lines(of: text, fontSize: fontSize, color: color, in: context)
    draw(lines, x: firstLine.x, top: firstLine.y - lines[0].height / 2, in: &context)
  }

  private typealias Line = (text: GraphicsContext.ResolvedText, height: Double)

  private static func lines(of text: String, fontSize: Double, color: Color, in context: GraphicsContext) -> [Line] {
    let unlimited = CGSize(width: Double.infinity, height: Double.infinity)
    return text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
      // A text without a letter would have no height.
      let text = context.resolve(Text(line.isEmpty ? " " : String(line)).font(.system(size: fontSize)).foregroundColor(color))
      return (text, text.measure(in: unlimited).height)
    }
  }

  private static func draw(_ lines: [Line], x: Double, top: Double, in context: inout GraphicsContext) {
    var top = top
    for line in lines {
      context.draw(line.text, at: CGPoint(x: x, y: top + line.height / 2), anchor: .center)
      top += line.height
    }
  }
}
