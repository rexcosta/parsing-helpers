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

  /// The text with more line breaks, so that no line is wider than `width`. They are between two words, except in a word
  /// that is wider itself.
  package static func broken(_ text: String, fontSize: Double, width: Double) -> String {
    let attributes = [kCTFontAttributeName: font(size: fontSize, isBold: false, isItalic: false)] as CFDictionary
    var lines: [String] = []
    for var rest in text.split(separator: "\n", omittingEmptySubsequences: false) {
      repeat {
        // More than can stand in one line. With all of the rest, the time would grow with the square of its length.
        let part = rest.prefix(500)
        let typesetter = CTTypesetterCreateWithAttributedString(CFAttributedStringCreate(nil, String(part) as CFString, attributes))
        let count = CTTypesetterSuggestLineBreak(typesetter, 0, width)
        let end = count > 0 ? part.utf16.index(part.startIndex, offsetBy: count, limitedBy: part.endIndex) ?? part.endIndex : part.endIndex
        var line = rest[..<end]
        rest = rest[end...]
        while !rest.isEmpty, line.last?.isWhitespace == true { line.removeLast() }
        lines.append(String(line))
      } while !rest.isEmpty
    }
    return lines.joined(separator: "\n")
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
