import Foundation
import LayoutEngine

extension NodeShape {
  /// The size of a box in this shape that has room for a text inside of its outline.
  package func size(around text: Size, fontSize: Double) -> Size {
    // The free space beside the text, and above and below it
    let x = fontSize * 8 / 7, y = fontSize * 5 / 7
    let height = text.height + 2 * y
    switch self {
    case .rectangle, .roundedRect, .bar:
      return Size(width: text.width + 2 * x, height: height)
    case .subroutine: // a tenth of the width on each side is behind a line
      return Size(width: (text.width + 2 * x) / 0.8, height: height)
    case .stadium: // the text ends where the round ends begin
      return Size(width: text.width + max(2 * x, height), height: height)
    case .circle, .doubleCircle:
      let diameter = hypot(text.width, text.height) + 2 * y
      return Size(width: diameter, height: diameter)
    case .ellipse:
      return Size(width: text.width * 2.squareRoot() + 2 * x, height: text.height * 2.squareRoot() + 2 * y)
    case .diamond: // at most twice as wide as high
      let ratio = min(2, max(1, (text.width + x) / (text.height + y)))
      let height = (text.width + x) / ratio + text.height + y
      return Size(width: ratio * height, height: height)
    case .hexagon: // half as wide again at the top and the bottom as the points on the sides stick out
      return Size(width: (text.width + x) / (1 - 0.25 * text.height / height), height: height)
    case .parallelogram, .parallelogramAlt, .trapezoid, .trapezoidAlt: // the sides are slanted by a tenth of the width
      return Size(width: (text.width + x) / (0.9 - 0.1 * text.height / height), height: height)
    case .cylindrical: // the lid takes the upper fifth, and the round bottom a tenth
      return Size(width: text.width + 2 * x, height: (text.height + y) / 0.7)
    case .asymmetric: // the notch is this deep
      return Size(width: (text.width + x) / 0.85, height: height)
    case .person: // the figure stands above the text, with a quarter of the font size around and between them
      return Size(width: max(text.width, 2 * fontSize) + fontSize / 2, height: 3.75 * fontSize + text.height)
    }
  }
}
