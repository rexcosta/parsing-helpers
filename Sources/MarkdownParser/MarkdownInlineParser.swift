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
    let chars = Array(text)
    let result = parseInline(chars, startIndex: 0, endIndex: chars.count)
    return coalesceText(result)
  }

  // MARK: - Core Recursive Parser

  private func parseInline(
    _ chars: [Character],
    startIndex: Int,
    endIndex: Int
  ) -> [InlineContent] {
    if stack.isReached {
      return [.text(String(chars[startIndex..<endIndex]))]
    }
    var result: [InlineContent] = []
    var i = startIndex
    var textBuffer = ""

    func flushText() {
      if !textBuffer.isEmpty {
        result.append(.text(textBuffer))
        textBuffer = ""
      }
    }

    while i < endIndex {
      let ch = chars[i]

      // Backslash escapes
      if ch == "\\" {
        if i + 1 < endIndex {
          let next = chars[i + 1]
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
      if ch == " " && i + 1 < endIndex {
        // Check if we have two+ spaces followed by newline
        var spaceEnd = i
        while spaceEnd < endIndex && chars[spaceEnd] == " " {
          spaceEnd += 1
        }
        if spaceEnd < endIndex && chars[spaceEnd] == "\n" && spaceEnd - i >= 2 {
          flushText()
          result.append(.hardBreak)
          i = spaceEnd + 1
          continue
        }
      }

      // Code spans (backtick)
      if ch == "`" {
        _ = i // backtick start position
        var backtickCount = 0
        while i < endIndex && chars[i] == "`" {
          backtickCount += 1
          i += 1
        }
        // Find matching closing backtick sequence
        if let closeStart = findClosingBackticks(chars, from: i, endIndex: endIndex, count: backtickCount) {
          let codeContent = String(chars[i..<closeStart])
          flushText()
          result.append(.code(codeContent))
          i = closeStart + backtickCount
          continue
        } else {
          // No closing backticks; treat as literal text
          textBuffer.append(contentsOf: String(repeating: "`", count: backtickCount))
          continue
        }
      }

      // Image: ![alt](url)
      if ch == "!" && i + 1 < endIndex && chars[i + 1] == "[" {
        if let (imageNode, newIndex) = parseImage(chars, from: i, endIndex: endIndex) {
          flushText()
          result.append(imageNode)
          i = newIndex
          continue
        } else {
          textBuffer.append("!")
          i += 1
          continue
        }
      }

      // Link: [text](url)
      if ch == "[" {
        if let (linkNode, newIndex) = parseLink(chars, from: i, endIndex: endIndex) {
          flushText()
          result.append(linkNode)
          i = newIndex
          continue
        } else {
          textBuffer.append("[")
          i += 1
          continue
        }
      }

      // Strikethrough: ~~text~~
      if ch == "~" && i + 1 < endIndex && chars[i + 1] == "~" {
        if let (node, newIndex) = parseDelimited(chars, from: i, endIndex: endIndex, delimiter: "~~", wrapper: { .strikethrough($0) }) {
          flushText()
          result.append(node)
          i = newIndex
          continue
        } else {
          textBuffer.append("~")
          i += 1
          continue
        }
      }

      // Bold+Italic (***), Bold (**), or Italic (*)
      if ch == "*" {
        _ = i // star start position
        var starCount = 0
        var j = i
        while j < endIndex && chars[j] == "*" {
          starCount += 1
          j += 1
        }

        if starCount >= 3 {
          // Try ***bolditalic***
          if let (node, newIndex) = parseBoldItalic(chars, from: i, endIndex: endIndex) {
            flushText()
            result.append(node)
            i = newIndex
            continue
          }
          // Try **bold**
          if let (node, newIndex) = parseDelimited(chars, from: i, endIndex: endIndex, delimiter: "**", wrapper: { .bold($0) }) {
            flushText()
            result.append(node)
            i = newIndex
            continue
          }
          // Try *italic*
          if let (node, newIndex) = parseDelimited(chars, from: i, endIndex: endIndex, delimiter: "*", wrapper: { .italic($0) }) {
            flushText()
            result.append(node)
            i = newIndex
            continue
          }
          textBuffer.append("*")
          i += 1
          continue
        }

        if starCount == 2 {
          // Try **bold**
          if let (node, newIndex) = parseDelimited(chars, from: i, endIndex: endIndex, delimiter: "**", wrapper: { .bold($0) }) {
            flushText()
            result.append(node)
            i = newIndex
            continue
          }
          textBuffer.append("*")
          i += 1
          continue
        }

        if starCount == 1 {
          // Try *italic*
          if let (node, newIndex) = parseDelimited(chars, from: i, endIndex: endIndex, delimiter: "*", wrapper: { .italic($0) }) {
            flushText()
            result.append(node)
            i = newIndex
            continue
          }
          textBuffer.append("*")
          i += 1
          continue
        }
      }

      // Regular character (including newlines that aren't hard breaks)
      textBuffer.append(ch)
      i += 1
    }

    flushText()
    return result
  }

  // MARK: - Delimiter Matching

  /// Find the closing backtick sequence of `count` backticks starting from `from`.
  private func findClosingBackticks(
    _ chars: [Character],
    from: Int,
    endIndex: Int,
    count: Int
  ) -> Int? {
    var i = from
    while i <= endIndex - count {
      if chars[i] == "`" {
        var bc = 0
        let start = i
        while i < endIndex && chars[i] == "`" {
          bc += 1
          i += 1
        }
        if bc == count {
          return start
        }
        // Not the right count, keep looking
        continue
      }
      i += 1
    }
    return nil
  }

  /// Parse a delimited span (e.g., **bold**, *italic*, ~~strikethrough~~).
  private func parseDelimited(
    _ chars: [Character],
    from: Int,
    endIndex: Int,
    delimiter: String,
    wrapper: ([InlineContent]) -> InlineContent
  ) -> (InlineContent, Int)? {
    let delimChars = Array(delimiter)
    let delimLen = delimChars.count

    // Check that the opening delimiter matches
    guard from + delimLen <= endIndex else { return nil }
    for k in 0..<delimLen {
      guard chars[from + k] == delimChars[k] else { return nil }
    }

    let contentStart = from + delimLen
    // Find closing delimiter
    var i = contentStart
    while i <= endIndex - delimLen {
      // Skip escaped characters
      if chars[i] == "\\" && i + 1 < endIndex {
        i += 2
        continue
      }
      // Check for backtick spans (skip them)
      if chars[i] == "`" {
        var bc = 0
        _ = i // backtick span start
        while i < endIndex && chars[i] == "`" {
          bc += 1
          i += 1
        }
        // Find closing backticks
        if let closeStart = findClosingBackticks(chars, from: i, endIndex: endIndex, count: bc) {
          i = closeStart + bc
          continue
        } else {
          // No closing backticks, continue from after opening
          continue
        }
      }
      var matches = true
      for k in 0..<delimLen {
        if chars[i + k] != delimChars[k] {
          matches = false
          break
        }
      }
      if matches {
        // For single * delimiter, don't match if the * is part of ** (i.e., followed by another *)
        if delimLen == 1 && delimChars[0] == "*" {
          if i + 1 < endIndex && chars[i + 1] == "*" {
            // This * is the start of **, skip the ** ... ** span
            if let (_, skipEnd) = parseDelimited(chars, from: i, endIndex: endIndex, delimiter: "**", wrapper: { .bold($0) }) {
              i = skipEnd
              continue
            }
            // Not a valid ** span, just skip this char
            i += 1
            continue
          }
          // Also check if preceded by * (this * is the end of **)
          if i > contentStart && chars[i - 1] == "*" {
            i += 1
            continue
          }
        }
        // Don't match empty content
        if i == contentStart {
          i += 1
          continue
        }
        let inner = parseInline(chars, startIndex: contentStart, endIndex: i)
        return (wrapper(coalesceText(inner)), i + delimLen)
      }
      i += 1
    }
    return nil
  }

  /// Parse ***bolditalic*** syntax.
  private func parseBoldItalic(
    _ chars: [Character],
    from: Int,
    endIndex: Int
  ) -> (InlineContent, Int)? {
    guard from + 3 <= endIndex else { return nil }
    guard chars[from] == "*" && chars[from + 1] == "*" && chars[from + 2] == "*" else { return nil }

    let contentStart = from + 3
    // Find closing ***
    var i = contentStart
    while i + 2 < endIndex {
      if chars[i] == "\\" && i + 1 < endIndex {
        i += 2
        continue
      }
      if chars[i] == "*" && chars[i + 1] == "*" && chars[i + 2] == "*" {
        if i == contentStart {
          i += 1
          continue
        }
        let inner = parseInline(chars, startIndex: contentStart, endIndex: i)
        let coalesced = coalesceText(inner)
        return (.bold([.italic(coalesced)]), i + 3)
      }
      i += 1
    }
    return nil
  }

  // MARK: - Link and Image Parsing

  /// Parse [text](url) link syntax starting at `from`.
  private func parseLink(
    _ chars: [Character],
    from: Int,
    endIndex: Int
  ) -> (InlineContent, Int)? {
    guard from < endIndex && chars[from] == "[" else { return nil }

    // Find closing ] with bracket depth tracking
    guard let closeBracket = findClosingBracket(chars, from: from + 1, endIndex: endIndex) else {
      return nil
    }

    // Expect ( immediately after ]
    let parenStart = closeBracket + 1
    guard parenStart < endIndex && chars[parenStart] == "(" else {
      return nil
    }

    // Find closing )
    guard let closeParen = findUnescaped(chars, char: ")", from: parenStart + 1, endIndex: endIndex) else {
      return nil
    }

    let linkText = parseInline(chars, startIndex: from + 1, endIndex: closeBracket)
    let url = String(chars[(parenStart + 1)..<closeParen]).trimmingCharacters(in: .whitespaces)
    return (.link(text: coalesceText(linkText), url: url), closeParen + 1)
  }

  /// Parse ![alt](url) image syntax starting at `from`.
  private func parseImage(
    _ chars: [Character],
    from: Int,
    endIndex: Int
  ) -> (InlineContent, Int)? {
    guard from + 1 < endIndex && chars[from] == "!" && chars[from + 1] == "[" else { return nil }

    // Find closing ] with bracket depth tracking
    guard let closeBracket = findClosingBracket(chars, from: from + 2, endIndex: endIndex) else {
      return nil
    }

    // Expect ( immediately after ]
    let parenStart = closeBracket + 1
    guard parenStart < endIndex && chars[parenStart] == "(" else {
      return nil
    }

    // Find closing )
    guard let closeParen = findUnescaped(chars, char: ")", from: parenStart + 1, endIndex: endIndex) else {
      return nil
    }

    let altText = parseInline(chars, startIndex: from + 2, endIndex: closeBracket)
    let url = String(chars[(parenStart + 1)..<closeParen]).trimmingCharacters(in: .whitespaces)
    return (.image(alt: coalesceText(altText), url: url), closeParen + 1)
  }

  /// Find the next unescaped occurrence of `char` starting from `from`.
  private func findUnescaped(
    _ chars: [Character],
    char target: Character,
    from: Int,
    endIndex: Int
  ) -> Int? {
    var i = from
    while i < endIndex {
      if chars[i] == "\\" {
        i += 2
        continue
      }
      if chars[i] == target {
        return i
      }
      i += 1
    }
    return nil
  }

  /// Find the closing `]` bracket, tracking nested `[`/`]` pairs.
  private func findClosingBracket(
    _ chars: [Character],
    from: Int,
    endIndex: Int
  ) -> Int? {
    var depth = 1
    var i = from
    while i < endIndex {
      if chars[i] == "\\" {
        i += 2
        continue
      }
      if chars[i] == "[" {
        depth += 1
      } else if chars[i] == "]" {
        depth -= 1
        if depth == 0 {
          return i
        }
      }
      i += 1
    }
    return nil
  }

  // MARK: - Text Coalescing

  /// Merge adjacent `.text` nodes into single nodes.
  private func coalesceText(_ nodes: [InlineContent]) -> [InlineContent] {
    var result: [InlineContent] = []
    var buffer = ""
    for node in nodes {
      if case .text(let t) = node {
        buffer += t
      } else {
        if !buffer.isEmpty {
          result.append(.text(buffer))
          buffer = ""
        }
        result.append(node)
      }
    }
    if !buffer.isEmpty {
      result.append(.text(buffer))
    }
    return result
  }
}
