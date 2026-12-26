// MarkdownBlockParser — Block-level Markdown parsing.

import Foundation
import ParserCore

/// Parses raw Markdown source text into an array of `MarkdownBlock` elements.
/// Line-oriented: classifies each line, then groups related lines into blocks.
struct MarkdownBlockParser: Sendable {

  private let stack: StackLimit
  private let inlineParser: MarkdownInlineParser

  /// Create one per parse, on the thread that parses: `stack` belongs to that thread.
  init(stack: StackLimit) {
    self.stack = stack
    inlineParser = MarkdownInlineParser(stack: stack)
  }

  /// Parse source text into block elements.
  func parse(_ source: String) -> [MarkdownBlock] {
    if source.isEmpty { return [] }
    let lines = splitLines(source)
    return parseLines(lines)
  }

  // MARK: - Line Splitting

  /// Split source into lines, preserving empty lines.
  private func splitLines(_ source: String) -> [String] {
    var lines: [String] = []
    var current = ""
    for ch in source {
      if ch == "\n" {
        lines.append(current)
        current = ""
      } else {
        current.append(ch)
      }
    }
    // Add the last line if there's content after the last newline
    if !current.isEmpty {
      lines.append(current)
    }
    return lines
  }

  // MARK: - Block Parsing

  private func parseLines(_ lines: [String]) -> [MarkdownBlock] {
    var result: [MarkdownBlock] = []
    var i = 0

    while i < lines.count {
      let line = lines[i]
      let trimmed = line.trimmingCharacters(in: .whitespaces)

      // Blank line
      if trimmed.isEmpty {
        result.append(.blank)
        i += 1
        continue
      }

      // Fenced code block
      if let fenceInfo = detectFence(trimmed) {
        let (block, nextIndex) = parseFencedCodeBlock(
          lines, from: i, fenceChar: fenceInfo.char, fenceCount: fenceInfo.count, language: fenceInfo.language
        )
        result.append(block)
        i = nextIndex
        continue
      }

      // Heading
      if let heading = parseHeading(trimmed) {
        result.append(heading)
        i += 1
        continue
      }

      // Horizontal rule (must check before unordered list for `- - -` and `* * *`)
      if isHorizontalRule(trimmed) {
        result.append(.horizontalRule)
        i += 1
        continue
      }

      // Blockquote
      if trimmed.hasPrefix(">") {
        let (block, nextIndex) = parseBlockquote(lines, from: i)
        result.append(block)
        i = nextIndex
        continue
      }

      // Unordered list
      if isUnorderedItem(line) {
        let (block, nextIndex) = parseUnorderedList(lines, from: i)
        result.append(block)
        i = nextIndex
        continue
      }

      // Ordered list
      if isOrderedItem(line) {
        let (block, nextIndex) = parseOrderedList(lines, from: i)
        result.append(block)
        i = nextIndex
        continue
      }

      // Table
      if isTableLine(line) && i + 1 < lines.count && isAlignmentRow(lines[i + 1]) {
        let (block, nextIndex) = parseTable(lines, from: i)
        result.append(block)
        i = nextIndex
        continue
      }

      // Paragraph (default)
      let (block, nextIndex) = parseParagraph(lines, from: i)
      result.append(block)
      i = nextIndex
    }

    return result
  }

  // MARK: - Headings

  private func parseHeading(_ trimmed: String) -> MarkdownBlock? {
    guard trimmed.hasPrefix("#") else { return nil }
    let chars = Array(trimmed)

    var level = 0
    while level < chars.count && chars[level] == "#" {
      level += 1
    }

    // More than 6 # → not a heading
    if level > 6 { return nil }

    // Must be followed by space or be the end of string
    if level < chars.count && chars[level] != " " {
      return nil
    }

    // Extract content after # and space
    var contentStart = level
    if contentStart < chars.count && chars[contentStart] == " " {
      contentStart += 1
    }

    var content = String(chars[contentStart...])

    // Strip trailing # sequences preceded by space (CommonMark §4.2)
    content = stripTrailingHashes(content)

    let trimmedContent = content.trimmingCharacters(in: .whitespaces)

    if trimmedContent.isEmpty {
      return .heading(level: level, content: [])
    }

    let inlineContent = inlineParser.parse(trimmedContent)
    return .heading(level: level, content: inlineContent)
  }

  /// Strip trailing `#` characters preceded by space from heading content.
  private func stripTrailingHashes(_ text: String) -> String {
    var s = text
    // Remove trailing spaces first
    while s.hasSuffix(" ") {
      s = String(s.dropLast())
    }
    // Check for trailing # sequence
    if s.hasSuffix("#") {
      // Remove trailing #s
      while s.hasSuffix("#") {
        s = String(s.dropLast())
      }
      // Only strip if preceded by space (or if now empty)
      if s.isEmpty || s.hasSuffix(" ") {
        // Remove trailing space
        while s.hasSuffix(" ") {
          s = String(s.dropLast())
        }
        return s
      } else {
        // No space before the #s, restore them
        return text
      }
    }
    return s
  }

  // MARK: - Fenced Code Blocks

  private struct FenceInfo {
    let char: Character
    let count: Int
    let language: String?
  }

  private func detectFence(_ trimmed: String) -> FenceInfo? {
    guard let first = trimmed.first, first == "`" || first == "~" else { return nil }

    var count = 0
    for ch in trimmed {
      if ch == first {
        count += 1
      } else {
        break
      }
    }

    guard count >= 3 else { return nil }

    let rest = String(trimmed.dropFirst(count)).trimmingCharacters(in: .whitespaces)
    let language = rest.isEmpty ? nil : rest

    return FenceInfo(char: first, count: count, language: language)
  }

  private func parseFencedCodeBlock(
    _ lines: [String],
    from startIndex: Int,
    fenceChar: Character,
    fenceCount: Int,
    language: String?
  ) -> (MarkdownBlock, Int) {
    var codeLines: [String] = []
    var i = startIndex + 1

    while i < lines.count {
      let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
      // Check for closing fence: same char, >= same count, nothing else
      if isClosingFence(trimmed, fenceChar: fenceChar, fenceCount: fenceCount) {
        i += 1
        break
      }
      codeLines.append(lines[i])
      i += 1
    }

    let code = codeLines.joined(separator: "\n") + "\n"
    return (.codeBlock(language: language, code: code), i)
  }

  private func isClosingFence(_ trimmed: String, fenceChar: Character, fenceCount: Int) -> Bool {
    guard !trimmed.isEmpty else { return false }
    var count = 0
    for ch in trimmed {
      if ch == fenceChar {
        count += 1
      } else {
        return false
      }
    }
    return count >= fenceCount
  }

  // MARK: - Horizontal Rules

  private func isHorizontalRule(_ trimmed: String) -> Bool {
    let stripped = trimmed.filter { $0 != " " }
    guard stripped.count >= 3 else { return false }

    guard let first = stripped.first else { return false }
    guard first == "-" || first == "*" || first == "_" else { return false }

    // All non-space characters must be the same
    return stripped.allSatisfy { $0 == first }
  }

  // MARK: - Blockquotes

  private func parseBlockquote(_ lines: [String], from startIndex: Int) -> (MarkdownBlock, Int) {
    var quotedLines: [String] = []
    var i = startIndex

    while i < lines.count {
      let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
      guard trimmed.hasPrefix(">") else { break }

      var content = String(trimmed.dropFirst()) // Remove >
      if content.hasPrefix(" ") {
        content = String(content.dropFirst()) // Remove optional space
      }
      quotedLines.append(content)
      i += 1
    }

    let innerSource = quotedLines.joined(separator: "\n")
    if stack.isReached {
      return (.blockquote([.paragraph([.text(innerSource)])]), i)
    }
    let innerBlocks = parse(innerSource)
    return (.blockquote(innerBlocks), i)
  }

  // MARK: - Unordered Lists

  private func isUnorderedItem(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return (trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ "))
    && !isHorizontalRule(trimmed)
  }

  private func parseUnorderedList(_ lines: [String], from startIndex: Int) -> (MarkdownBlock, Int) {
    var items: [ListItem] = []
    var i = startIndex

    while i < lines.count && isUnorderedItem(lines[i]) {
      let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
      let content = String(trimmed.dropFirst(2)) // Remove marker + space
      let inlineContent = inlineParser.parse(content)
      items.append(ListItem(content: inlineContent, startNumber: nil))
      i += 1
    }

    return (.unorderedList(items), i)
  }

  // MARK: - Ordered Lists

  private func isOrderedItem(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    // Match pattern: <digits>. <text>
    guard let dotIndex = trimmed.firstIndex(of: ".") else { return false }
    let numberPart = trimmed[trimmed.startIndex..<dotIndex]
    // Other digits, such as Arabic ones, and numbers that are too long for `Int` stay text.
    guard numberPart.allSatisfy({ $0.isASCII && $0.isNumber }), Int(numberPart) != nil else { return false }
    let afterDot = trimmed[trimmed.index(after: dotIndex)...]
    return afterDot.hasPrefix(" ")
  }

  private func parseOrderedList(_ lines: [String], from startIndex: Int) -> (MarkdownBlock, Int) {
    var items: [ListItem] = []
    var i = startIndex

    while i < lines.count && isOrderedItem(lines[i]) {
      let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
      let dotIndex = trimmed.firstIndex(of: ".")!
      let numberPart = trimmed[trimmed.startIndex..<dotIndex]
      let number = Int(numberPart)!
      let contentStart = trimmed.index(dotIndex, offsetBy: 2) // skip ". "
      let content: String
      if contentStart <= trimmed.endIndex {
        content = String(trimmed[contentStart...])
      } else {
        content = ""
      }
      let inlineContent = inlineParser.parse(content)
      items.append(ListItem(content: inlineContent, startNumber: number))
      i += 1
    }

    return (.orderedList(items), i)
  }

  // MARK: - Tables

  private func isTableLine(_ line: String) -> Bool {
    // Require at least 2 pipe characters
    let pipeCount = line.filter { $0 == "|" }.count
    return pipeCount >= 2
  }

  private func isAlignmentRow(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard isTableLine(trimmed) else { return false }
    let cells = splitTableCells(trimmed)
    guard !cells.isEmpty else { return false }
    return cells.allSatisfy { cell in
      let c = cell.trimmingCharacters(in: .whitespaces)
      if c.isEmpty { return true }
      return isAlignmentCell(c)
    }
  }

  private func isAlignmentCell(_ cell: String) -> Bool {
    let trimmed = cell.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return false }
    let chars = Array(trimmed)
    // Pattern: optional : at start, one or more -, optional : at end
    var i = 0
    if chars[i] == ":" { i += 1 }
    guard i < chars.count else { return false }
    var hasDash = false
    while i < chars.count && chars[i] == "-" {
      hasDash = true
      i += 1
    }
    guard hasDash else { return false }
    if i < chars.count && chars[i] == ":" { i += 1 }
    return i == chars.count
  }

  private func parseAlignment(_ cell: String) -> TableAlignment {
    let trimmed = cell.trimmingCharacters(in: .whitespaces)
    let hasLeadingColon = trimmed.hasPrefix(":")
    let hasTrailingColon = trimmed.hasSuffix(":")

    if hasLeadingColon && hasTrailingColon { return .center }
    if hasTrailingColon { return .right }
    if hasLeadingColon { return .left }
    return .none
  }

  private func splitTableCells(_ line: String) -> [String] {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    var cells: [String] = []
    let parts = trimmed.split(separator: "|", omittingEmptySubsequences: false).map { String($0) }

    // Leading | produces an empty first element; trailing | produces empty last
    for (index, part) in parts.enumerated() {
      let cell = part.trimmingCharacters(in: .whitespaces)
      // Skip leading and trailing empty cells from outer pipes
      if index == 0 && cell.isEmpty { continue }
      if index == parts.count - 1 && cell.isEmpty { continue }
      cells.append(cell)
    }
    return cells
  }

  private func parseTable(_ lines: [String], from startIndex: Int) -> (MarkdownBlock, Int) {
    var i = startIndex

    // Parse header row
    let headerCells = splitTableCells(lines[i])
    let header = headerCells.map { TableCell(content: inlineParser.parse($0)) }
    i += 1

    // Parse alignment row
    let alignmentCells = splitTableCells(lines[i])
    let alignments = alignmentCells.map { parseAlignment($0) }
    i += 1

    // Parse body rows
    var rows: [[TableCell]] = []
    while i < lines.count && isTableLine(lines[i]) {
      let rowCells = splitTableCells(lines[i])
      let row = rowCells.map { TableCell(content: inlineParser.parse($0)) }
      rows.append(row)
      i += 1
    }

    return (.table(header: header, alignments: alignments, rows: rows), i)
  }

  // MARK: - Paragraphs

  private func parseParagraph(_ lines: [String], from startIndex: Int) -> (MarkdownBlock, Int) {
    var paragraphLines: [String] = []
    var i = startIndex

    while i < lines.count {
      let line = lines[i]
      let trimmed = line.trimmingCharacters(in: .whitespaces)

      // Stop at blank lines
      if trimmed.isEmpty { break }

      // Stop at block-level elements
      if detectFence(trimmed) != nil { break }
      if isHeadingLine(trimmed) { break }
      if isHorizontalRule(trimmed) { break }
      if trimmed.hasPrefix(">") { break }
      if isUnorderedItem(line) { break }
      if isOrderedItem(line) { break }
      if isTableLine(line) && i + 1 < lines.count && isAlignmentRow(lines[i + 1]) { break }

      paragraphLines.append(trimmed)
      i += 1
    }

    let merged = paragraphLines.joined(separator: " ")
    let inlineContent = inlineParser.parse(merged)
    return (.paragraph(inlineContent), i)
  }

  private func isHeadingLine(_ trimmed: String) -> Bool {
    guard trimmed.hasPrefix("#") else { return false }
    let chars = Array(trimmed)
    var level = 0
    while level < chars.count && chars[level] == "#" {
      level += 1
    }
    if level > 6 { return false }
    if level < chars.count && chars[level] != " " { return false }
    return true
  }
}
