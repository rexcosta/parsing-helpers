import CoreText
import Foundation
import LayoutEngine

/// Measures texts with the font that draws them.
enum TextSize {

  /// The size of a text whose lines are separated by line breaks.
  static func of(_ text: String, fontSize: Double) -> Size {
    guard !text.isEmpty else { return Size(width: 0, height: 0) }
    let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
    let height = (CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)).rounded(.up)
    var size = Size(width: 0, height: 0)
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let attributes = [kCTFontAttributeName: font] as CFDictionary
      let content = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, String(line) as CFString, attributes))
      var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
      let width = CTLineGetTypographicBounds(content, &ascent, &descent, &leading)
      size.width = max(size.width, width.rounded(.up))
      size.height += max(height, (ascent + descent + leading).rounded(.up))
    }
    return size
  }
}
