// MarkdownInlineParser — Inline content parsing for Markdown.

import Foundation
import ParserCore

/// Parses inline Markdown content (bold, italic, code, links, images, etc.)
/// from a string into an array of `InlineContent` elements.
struct MarkdownInlineParser: Sendable {

  let stack: StackLimit

  // CommonMark ASCII punctuation characters that can be escaped with backslash.
  private static let commonMarkPunctuation: Set<Character> = Set(
    "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
  )

  /// Parse a string into an array of inline content elements.
  func parse(_ text: String) -> [InlineContent] {
    var source = InlineSource(text)
    return parseInline(&source, 0, source.signs.count)
  }

  // MARK: - Core Recursive Parser

  /// Parse the whole text, or the content of a span.
  private func parseInline(_ source: inout InlineSource, _ startIndex: Int, _ endIndex: Int) -> [InlineContent] {
    var result: [InlineContent] = []
    var i = startIndex
    var textBuffer = ""
    var knowsClosers = false

    if stack.isReached {
      textBuffer = String(source[startIndex..<endIndex])
      i = endIndex
    }

    func flushText() {
      if !textBuffer.isEmpty {
        result.append(.text(textBuffer))
        textBuffer = ""
      }
    }

    while i < endIndex {
      let sign = source.signs[i]

      // Backslash escapes
      if sign == .backslash {
        if i + 1 < endIndex {
          let next = source[i + 1]
          if next == "\n" {
            // Backslash before newline = hard break
            flushText()
            result.append(.hardBreak)
            i += 2
            continue
          } else if Self.commonMarkPunctuation.contains(next) {
            textBuffer.append(next)
            i += 2
            continue
          } else {
            textBuffer.append("\\")
            i += 1
            continue
          }
        } else {
          // Trailing backslash at end of input
          textBuffer.append("\\")
          i += 1
          continue
        }
      }

      // Hard break: two trailing spaces before newline
      if sign == .hardBreak {
        flushText()
        result.append(.hardBreak)
        while source.signs[i] != .newline { i += 1 }
        i += 1
        continue
      }

      // Code spans (backtick)
      if sign == .backtick {
        let openStart = i
        while i < endIndex && source.signs[i] == .backtick { i += 1 }
        let backtickCount = i - openStart
        if let closeStart = source.partners[openStart], closeStart < endIndex {
          flushText()
          result.append(.code(String(source[i..<closeStart])))
          i = closeStart + backtickCount
        } else {
          // No closing backticks; treat as literal text
          textBuffer.append(contentsOf: String(repeating: "`", count: backtickCount))
        }
        continue
      }

      // Image: ![alt](url)
      if sign == .exclamation && i + 1 < endIndex && source.signs[i + 1] == .openBracket {
        if let (alt, url, newIndex) = parseLink(&source, openBracket: i + 1, endIndex: endIndex) {
          flushText()
          result.append(.image(alt: alt, url: url))
          i = newIndex
        } else {
          textBuffer.append("!")
          i += 1
        }
        continue
      }

      // Link: [text](url)
      if sign == .openBracket {
        if let (text, url, newIndex) = parseLink(&source, openBracket: i, endIndex: endIndex) {
          flushText()
          result.append(.link(text: text, url: url))
          i = newIndex
        } else {
          textBuffer.append("[")
          i += 1
        }
        continue
      }

      // Strikethrough (~~), Bold+Italic (***), Bold (**), or Italic (*)
      if sign == .star || (sign == .tilde && i + 1 < endIndex && source.signs[i + 1] == .tilde) {
        if !knowsClosers {
          source.findClosers(from: i, endIndex: endIndex)
          knowsClosers = true
        }
        if let (node, newIndex) = parseDelimited(&source, from: i, endIndex: endIndex) {
          flushText()
          result.append(node)
          i = newIndex
        } else {
          textBuffer.append(sign == .star ? "*" : "~")
          i += 1
        }
        continue
      }

      // Regular characters (including newlines that aren't hard breaks)
      let regularStart = i
      repeat { i += 1 } while i < endIndex && (source.signs[i] == .other || source.signs[i] == .space)
      textBuffer.append(contentsOf: source[regularStart..<i])
    }

    flushText()
    return result
  }

  /// Parse a delimited span (e.g., ***bold italic***, **bold**, *italic*, ~~strikethrough~~).
  private func parseDelimited(
    _ source: inout InlineSource,
    from: Int,
    endIndex: Int
  ) -> (InlineContent, Int)? {
    if source.signs[from] == .tilde {
      guard let close = source.closer(of: .strikethrough, from: from, endIndex: endIndex) else { return nil }
      return (.strikethrough(parseInline(&source, from + 2, close)), close + 2)
    }

    var starCount = 1
    while starCount < 3 && from + starCount < endIndex && source.signs[from + starCount] == .star { starCount += 1 }

    if starCount == 3, let close = source.closerOfBoldItalic(from: from, endIndex: endIndex) {
      return (.bold([.italic(parseInline(&source, from + 3, close))]), close + 3)
    }
    if starCount >= 2, let close = source.closer(of: .bold, from: from, endIndex: endIndex) {
      return (.bold(parseInline(&source, from + 2, close)), close + 2)
    }
    if starCount != 2, let close = source.closer(of: .italic, from: from, endIndex: endIndex) {
      return (.italic(parseInline(&source, from + 1, close)), close + 1)
    }
    return nil
  }

  /// Parse the `[text](url)` of a link or an image.
  private func parseLink(
    _ source: inout InlineSource,
    openBracket: Int,
    endIndex: Int
  ) -> (text: [InlineContent], url: String, end: Int)? {
    guard let closeBracket = source.partners[openBracket], let closeParen = source.partners[closeBracket], closeParen < endIndex else { return nil }
    let text = parseInline(&source, openBracket + 1, closeBracket)
    let url = source[(closeBracket + 2)..<closeParen].trimmingCharacters(in: .whitespaces)
    return (text, url, closeParen + 1)
  }
}

// MARK: - Source

/// A text by its characters, and where the spans in it end.
///
/// The ends are found in one go. A search from each sign that opens a span would read the rest of the text again and again.
private struct InlineSource {
  /// The characters with a meaning, by their ASCII codes.
  enum Sign: UInt8 {
    case newline = 0x0A, space = 0x20, exclamation = 0x21, openParen = 0x28, closeParen = 0x29, star = 0x2A
    case openBracket = 0x5B, backslash = 0x5C, closeBracket = 0x5D, backtick = 0x60, tilde = 0x7E
    /// The first of two or more spaces before a newline.
    case hardBreak = 0xFE
    case other = 0xFF
  }

  enum Delimiter { case bold, italic, strikethrough }

  private let text: String
  /// Where each character starts, and the end of the text.
  private var starts: [String.Index] = []
  private(set) var signs: [Sign] = []

  /// The position of the `]` for a `[`, of the `)` for a `]` with a `(` behind it, and of the closing backticks for a row of
  /// backticks.
  private(set) var partners: [Int: Int] = [:]

  /// For each position the next signs from there on that close a span. Only valid for the range that they were found for.
  private var closers: [Closers] = []

  private struct Closers { var bold = Int.max, italic = Int.max, strikethrough = Int.max }

  init(_ text: String) {
    self.text = text
    findSigns()
    findLinks()
    findCodeSpans()
  }

  subscript(position: Int) -> Character { text[starts[position]] }

  subscript(range: Range<Int>) -> Substring { text[starts[range.lowerBound]..<starts[range.upperBound]] }

  private mutating func findSigns() {
    starts.reserveCapacity(text.utf8.count + 1)
    signs.reserveCapacity(text.utf8.count)
    var start = text.startIndex
    var spaces = 0
    while start < text.endIndex {
      let end = text.index(after: start)
      let sign: Sign
      if text.utf8.index(after: start) == end {
        sign = Sign(rawValue: text.utf8[start]) ?? .other
      } else {
        sign = text[start] == "`" ? .backtick : .other // U+1FEF is the same character
      }
      if sign == .newline && spaces >= 2 { signs[signs.count - spaces] = .hardBreak }
      spaces = sign == .space ? spaces + 1 : 0
      starts.append(start)
      signs.append(sign)
      start = end
    }
    starts.append(text.endIndex)
  }

  private mutating func findLinks() {
    var openBrackets: [Int] = []
    var openLinks: [Int] = [] // each `](` that has no `)` yet
    var i = 0
    while i < signs.count {
      switch signs[i] {
      case .backslash:
        i += 1 // skip the escaped character
      case .openBracket:
        openBrackets.append(i)
      case .closeBracket:
        guard let openBracket = openBrackets.popLast() else { break }
        partners[openBracket] = i
        if i + 1 < signs.count && signs[i + 1] == .openParen { openLinks.append(i) }
      case .closeParen:
        for closeBracket in openLinks { partners[closeBracket] = i }
        openLinks.removeAll()
      default:
        break
      }
      i += 1
    }
  }

  /// Backticks are closed by the next row of the same length. In `` \`` `` only the second one opens a code span.
  private mutating func findCodeSpans() {
    var nextRow: [Int: Int] = [:] // by its length
    var i = signs.count
    while let last = signs[..<i].lastIndex(of: .backtick) {
      i = last
      while i > 0 && signs[i - 1] == .backtick { i -= 1 }
      let count = last - i + 1
      partners[i] = nextRow[count]
      if count > 1 { partners[i + 1] = nextRow[count - 1] }
      nextRow[count] = i
    }
  }

  /// Finds the signs that can close a `*`, `**` or `~~` between `startIndex` and `endIndex`, from the last one to the first.
  mutating func findClosers(from startIndex: Int, endIndex: Int) {
    if closers.isEmpty { closers = Array(repeating: Closers(), count: signs.count) }
    var endOfBackticks = endIndex
    for i in stride(from: endIndex - 1, through: startIndex, by: -1) {
      let sign = signs[i]
      let isDouble = i + 1 < endIndex && signs[i + 1] == sign
      var next = i + 1
      if sign == .backslash {
        next = i + 2
      } else if sign == .backtick {
        if !isDouble { endOfBackticks = i + 1 }
        next = endOfBackticks
        if let close = partners[i], close < endIndex { next = close + endOfBackticks - i }
      }

      var found = closers(at: next, endIndex: endIndex)
      if sign == .tilde && isDouble {
        found.strikethrough = i
      } else if sign == .star && isDouble {
        // Italic text goes on behind bold text
        if let close = closer(of: .bold, from: i, endIndex: endIndex) {
          found.italic = closers(at: close + 2, endIndex: endIndex).italic
        }
        found.bold = i
      } else if sign == .star && i > 0 && signs[i - 1] != .star {
        found.italic = i
      }
      closers[i] = found
    }
  }

  private func closers(at i: Int, endIndex: Int) -> Closers {
    i < endIndex ? closers[i] : Closers()
  }

  /// Where the span ends that opens at `from`. There has to be something between the signs.
  func closer(of delimiter: Delimiter, from: Int, endIndex: Int) -> Int? {
    func next(_ position: Int) -> Int {
      let next = closers(at: position, endIndex: endIndex)
      return switch delimiter {
      case .bold: next.bold
      case .italic: next.italic
      case .strikethrough: next.strikethrough
      }
    }
    let contentStart = delimiter == .italic ? from + 1 : from + 2
    var close = next(contentStart)
    if close == contentStart { close = next(contentStart + 1) }
    return close < endIndex ? close : nil
  }

  /// Where the next `***` stands, with something in front of it.
  func closerOfBoldItalic(from: Int, endIndex: Int) -> Int? {
    var i = from + 3
    while i + 2 < endIndex {
      if signs[i] == .backslash {
        i += 2
        continue
      }
      if i > from + 3 && signs[i] == .star && signs[i + 1] == .star && signs[i + 2] == .star { return i }
      i += 1
    }
    return nil
  }
}
