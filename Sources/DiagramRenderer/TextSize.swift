import CoreText
import Foundation
import LayoutEngine

/// Measures texts with the font that draws them.
package enum TextSize {

  /// The size of a text whose lines are separated by line breaks.
  package static func of(_ text: String, fontSize: Double, isBold: Bool = false, isItalic: Bool = false) -> Size {
    guard !text.isEmpty else { return Size(width: 0, height: 0) }
    let font = font(size: fontSize, isBold: isBold, isItalic: isItalic)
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

  private static func font(size: Double, isBold: Bool, isItalic: Bool) -> CTFont {
    let plain = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    guard isBold || isItalic else { return plain }
    var traits: [CFString: Any] = [:]
    if isBold { traits[kCTFontWeightTrait] = 0.4 }
    if isItalic { traits[kCTFontSymbolicTrait] = CTFontSymbolicTraits.traitItalic.rawValue }
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(plain), [kCTFontTraitsAttribute: traits] as CFDictionary)
    return CTFontCreateWithFontDescriptor(descriptor, size, nil)
  }
}
