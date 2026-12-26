import Foundation
import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into a `GanttDiagram` AST.
///
/// The parser expects tokens produced by `MermaidLexer` in `gantt` mode.
/// It recognises configuration directives (title, dateFormat, axisFormat, etc.),
/// section declarations, task definitions with tags, dependencies, dates,
/// durations, click statements, and accessibility metadata.
public struct GanttParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into a `GanttDiagram`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic messages).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (GanttDiagram?, DiagnosticCollection) {
    var state = GanttParserState(tokens: tokens, source: source)
    let diagram = state.parseDiagram()
    return (diagram, state.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct GanttParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()

  // Configuration values
  var title: String?
  var dateFormat: String?
  var axisFormat: String?
  var tickInterval: String?
  var inclusiveEndDates: Bool = false
  var topAxis: Bool = false
  var excludes: [GanttExclude]?
  var includes: [GanttInclude]?
  var todayMarker: String?
  var weekday: GanttWeekday?
  var weekend: GanttWeekend?
  var sections: [GanttSection] = []
  var clickActions: [GanttClickAction] = []
  var accessibilityTitle: String?
  var accessibilityDescription: String?

  /// Counter for auto-generating task IDs.
  var autoIdCounter: Int = 0

  init(tokens: [MermaidToken], source: String) {
    self.tokens = tokens.endingWithEOF
    self.source = source
  }

  // MARK: - Token Navigation

  var isAtEnd: Bool {
    position >= tokens.count || current.isEOF
  }

  var current: MermaidToken {
    guard position < tokens.count else {
      return tokens.last ?? MermaidToken(kind: .eof, lexeme: "", range: .empty)
    }
    return tokens[position]
  }

  func peek(ahead offset: Int = 1) -> MermaidToken? {
    let idx = position + offset
    guard idx < tokens.count else { return nil }
    return tokens[idx]
  }

  @discardableResult
  mutating func advance() -> MermaidToken {
    let tok = current
    if position < tokens.count { position += 1 }
    return tok
  }

  mutating func skipTrivia() {
    while !isAtEnd {
      switch current.kind {
      case .whitespace, .lineComment:
        advance()
      default:
        return
      }
    }
  }

  mutating func skipTriviaAndNewlines() {
    while !isAtEnd {
      switch current.kind {
      case .whitespace, .newline, .lineComment, .semicolon:
        advance()
      default:
        return
      }
    }
  }

  mutating func skipToEndOfLine() {
    while !isAtEnd {
      if case .newline = current.kind {
        advance()
        return
      }
      if current.isEOF { return }
      advance()
    }
  }

  /// Collect remaining text on the current line (trimmed).
  mutating func consumeRestOfLine() -> (String, SourceRange) {
    skipTrivia()
    let startRange = current.range
    var parts: [String] = []
    var endRange = startRange

    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      parts.append(current.lexeme)
      endRange = current.range
      advance()
    }

    let text = parts.joined().trimmingCharacters(in: .whitespaces)
    let range = SourceRange(start: startRange.start, end: endRange.end)
    return (text, range)
  }

  // MARK: - Top-level Diagram

  mutating func parseDiagram() -> GanttDiagram? {
    let startRange = current.range

    skipTriviaAndNewlines()

    // Skip frontmatter
    if case .frontmatterDelimiter = current.kind {
      advance()
      while !isAtEnd {
        if case .frontmatterDelimiter = current.kind {
          advance()
          break
        }
        advance()
      }
      skipTriviaAndNewlines()
    }

    // Skip directives
    while case .directiveOpen = current.kind {
      while !isAtEnd {
        if case .directiveClose = current.kind {
          advance()
          break
        }
        if case .newline = current.kind { break }
        advance()
      }
      skipTriviaAndNewlines()
    }

    // Expect gantt keyword
    guard case .kwGantt = current.kind else {
      diagnostics.append(.error(
        "Expected 'gantt' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance()
    skipTrivia()

    // Skip rest of declaration line
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      advance()
    }
    if case .newline = current.kind { advance() }

    // Parse body
    parseBody()

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return GanttDiagram(
      title: title,
      dateFormat: dateFormat ?? "YYYY-MM-DD",
      axisFormat: axisFormat ?? "YYYY-MM-DD",
      tickInterval: tickInterval,
      inclusiveEndDates: inclusiveEndDates,
      topAxis: topAxis,
      excludes: excludes ?? [],
      includes: includes ?? [],
      todayMarker: todayMarker,
      weekday: weekday ?? .sunday,
      weekend: weekend ?? .saturday,
      sections: sections,
      clickActions: clickActions,
      range: diagramRange,
      accessibilityTitle: accessibilityTitle,
      accessibilityDescription: accessibilityDescription
    )
  }

  // MARK: - Body Parsing

  mutating func parseBody() {
    // Tasks that appear before any section go into an implicit default section.
    var implicitTasks: [GanttTask] = []
    var implicitStart: SourceRange?

    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      switch current.kind {
      case .kwTitle:
        advance() // consume 'title'
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        title = text

      case .kwDateFormat:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        dateFormat = text

      case .kwAxisFormat:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        axisFormat = text

      case .kwTickInterval:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        tickInterval = text

      case .kwExcludes:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        // GT-17: last `excludes` statement wins (replace, not accumulate)
        excludes = listItems(text).map { parseExcludeItem($0) }

      case .kwIncludes:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        // GT-17: last `includes` statement wins (replace, not accumulate)
        includes = listItems(text).map { parseIncludeItem($0) }

      case .kwInclusiveEndDates:
        advance()
        skipTrivia()
        inclusiveEndDates = true
        skipToEndOfLine()

      case .kwTopAxis:
        advance()
        skipTrivia()
        topAxis = true
        skipToEndOfLine()

      case .kwTodayMarker:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        todayMarker = text

      case .kwWeekday:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        if let wd = GanttWeekday(rawValue: text.lowercased()) {
          weekday = wd
        } else {
          diagnostics.append(.error(
            "Invalid weekday value '\(text)'; expected a day name (monday-sunday)",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
        }

      case .kwWeekend:
        advance()
        skipTrivia()
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        if let we = GanttWeekend(rawValue: text.lowercased()) {
          weekend = we
        } else {
          diagnostics.append(.error(
            "Invalid weekend value '\(text)'; expected 'friday' or 'saturday'",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
        }

      case .kwAccTitle, .kwAccDescr:
        parseAccessibility()

      case .kwClick:
        parseClickStatement()

      case .kwSection:
        // Before starting a new section, flush implicit tasks
        if !implicitTasks.isEmpty {
          let start = implicitStart ?? current.range
          let end = implicitTasks.last?.range ?? start
          let range = SourceRange(start: start.start, end: end.end)
          sections.append(GanttSection(name: "", tasks: implicitTasks, range: range))
          implicitTasks = []
          implicitStart = nil
        }
        let section = parseSection()
        sections.append(section)

      default:
        // Try to parse as a task line
        if let task = tryParseTask() {
          if sections.isEmpty {
            if implicitStart == nil {
              implicitStart = task.range
            }
            implicitTasks.append(task)
          } else {
            // Append to last section
            let lastSection = sections.removeLast()
            var tasks = lastSection.tasks
            tasks.append(task)
            let range = SourceRange(start: lastSection.range.start, end: task.range.end)
            sections.append(GanttSection(name: lastSection.name, tasks: tasks, range: range))
          }
        } else {
          diagnostics.append(.warning(
            "Unrecognized gantt content",
            at: current.range,
            code: MermaidDiagnosticCode.unexpectedToken.rawValue
          ))
          skipToEndOfLine()
        }
      }
    }

    // Flush remaining implicit tasks
    if !implicitTasks.isEmpty {
      let start = implicitStart ?? .empty
      let end = implicitTasks.last?.range ?? start
      let range = SourceRange(start: start.start, end: end.end)
      sections.insert(GanttSection(name: "", tasks: implicitTasks, range: range), at: 0)
    }
  }

  // MARK: - Accessibility Parsing

  /// `accTitle: text`, `accDescr: text` or `accDescr { lines }`. The colon may be missing.
  mutating func parseAccessibility() {
    guard let (text, end) = tokens[position...].accessibilityStatement(&diagnostics, needsColon: false) else { return skipToEndOfLine() }
    if current.kind == .kwAccTitle { accessibilityTitle = text } else { accessibilityDescription = text }
    position = end
  }

  // MARK: - Exclude / Include Parsing

  /// The values of a list. A space, a comma, or both stand between them.
  func listItems(_ text: String) -> [String] {
    text.split { $0 == "," || $0.isWhitespace }.map(String.init)
  }

  /// Parse a single exclude item string into a typed `GanttExclude`.
  func parseExcludeItem(_ item: String) -> GanttExclude {
    let lower = item.lowercased()
    if lower == "weekends" {
      return .weekends
    }
    let dayNames = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    if dayNames.contains(lower) {
      return .dayOfWeek(lower)
    }
    return .specificDate(item)
  }

  /// Parse a single include item string into a typed `GanttInclude`.
  func parseIncludeItem(_ item: String) -> GanttInclude {
    let lower = item.lowercased()
    let dayNames = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    if dayNames.contains(lower) {
      return .dayOfWeek(lower)
    }
    return .specificDate(item)
  }

  // MARK: - Click Statement Parsing

  /// Parse a `click <taskId> href "<url>"` and/or `call <func>()` statement.
  mutating func parseClickStatement() {
    let startRange = current.range
    advance() // consume 'click'
    skipTrivia()

    // Get the task ID
    let (lineText, lineRange) = consumeRestOfLine()
    guard !lineText.isEmpty else { return }

    // Parse the click line: <taskId> [href "<url>"] [call <func>()]
    let parts = lineText.components(separatedBy: " ")
    guard !parts.isEmpty else { return }

    let taskId = parts[0]
    var href: String?
    var callback: String?
    var i = 1

    while i < parts.count {
      let part = parts[i].lowercased()
      if part == "href", i + 1 < parts.count {
        i += 1
        // Extract URL, removing surrounding quotes
        var url = parts[i]
        // Handle quoted URLs that may contain spaces
        if url.hasPrefix("\"") {
          url = String(url.dropFirst())
          while !url.hasSuffix("\"") && i + 1 < parts.count {
            i += 1
            url += " " + parts[i]
          }
          if url.hasSuffix("\"") {
            url = String(url.dropLast())
          }
        }
        href = url
      } else if part == "call", i + 1 < parts.count {
        i += 1
        var funcName = parts[i]
        // Remove trailing () if present
        if funcName.hasSuffix("()") {
          funcName = String(funcName.dropLast(2))
        }
        callback = funcName
      }
      i += 1
    }

    let endRange = lineRange
    let actionRange = SourceRange(start: startRange.start, end: endRange.end)

    clickActions.append(GanttClickAction(
      taskId: taskId,
      href: href,
      callback: callback,
      range: actionRange
    ))
  }

  // MARK: - Section Parsing

  mutating func parseSection() -> GanttSection {
    let startRange = current.range
    advance() // consume 'section'
    skipTrivia()
    let (sectionName, _) = consumeRestOfLine()

    var tasks: [GanttTask] = []

    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Stop at next section, configuration keyword, or click
      switch current.kind {
      case .kwSection, .kwTitle, .kwDateFormat, .kwAxisFormat, .kwTickInterval,
          .kwExcludes, .kwIncludes, .kwInclusiveEndDates, .kwTopAxis,
          .kwTodayMarker, .kwWeekday, .kwWeekend, .kwClick,
          .kwAccTitle, .kwAccDescr:
        let endRange = tasks.last?.range ?? startRange
        let sectionRange = SourceRange(start: startRange.start, end: endRange.end)
        return GanttSection(name: sectionName, tasks: tasks, range: sectionRange)
      default:
        break
      }

      if let task = tryParseTask() {
        tasks.append(task)
      } else {
        diagnostics.append(.warning(
          "Unrecognized content in gantt section",
          at: current.range,
          code: MermaidDiagnosticCode.unexpectedToken.rawValue
        ))
        skipToEndOfLine()
      }
    }

    let endRange = tasks.last?.range ?? startRange
    let sectionRange = SourceRange(start: startRange.start, end: endRange.end)
    return GanttSection(name: sectionName, tasks: tasks, range: sectionRange)
  }

  // MARK: - Task Parsing

  /// Try to parse a task line: `TaskName :tags, id, startDate, endOrDuration`
  /// or `TaskName :tags, after id, duration`
  /// or `TaskName :tags, id, startDate, until otherId`
  mutating func tryParseTask() -> GanttTask? {
    let startRange = current.range
    let savedPosition = position

    // Collect the task name (text before colon)
    var nameParts: [String] = []
    var foundColon = false

    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      if case .colon = current.kind {
        foundColon = true
        advance() // consume colon
        break
      }
      nameParts.append(current.lexeme)
      advance()
    }

    let taskName = nameParts.joined().trimmingCharacters(in: .whitespaces)

    // Must have name and colon
    guard !taskName.isEmpty, foundColon else {
      position = savedPosition
      return nil
    }

    // Parse the specification part after the colon
    // Collect all tokens until end of line as comma-separated segments
    let segments = collectSegments()

    // Parse segments into task properties
    var tagDone = false
    var tagActive = false
    var tagCrit = false
    var tagMilestone = false
    var tagVert = false
    var id: String?
    var startSpec: GanttDateSpec?
    var endSpec: GanttDateSpec?
    var propertySegments: [String] = []
    var hasAfter = false
    var hasUntil = false
    var afterIds: [String] = []
    var untilIds: [String] = []

    for segment in segments {
      let trimmed = segment.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty { continue }

      // Check for tags
      switch trimmed.lowercased() {
      case "done":
        tagDone = true
      case "active":
        tagActive = true
      case "crit":
        tagCrit = true
      case "milestone":
        tagMilestone = true
      case "vert":
        tagVert = true
      default:
        // Check for 'after' dependency
        if trimmed.lowercased().hasPrefix("after ") {
          let afterPart = trimmed.dropFirst(6).trimmingCharacters(in: .whitespaces)
          let deps = afterPart.split(separator: " ").map { String($0).trimmingCharacters(in: .whitespaces) }
          afterIds.append(contentsOf: deps)
          hasAfter = true
        } else if trimmed.lowercased().hasPrefix("until ") {
          let untilPart = trimmed.dropFirst(6).trimmingCharacters(in: .whitespaces)
          let deps = untilPart.split(separator: " ").map { String($0).trimmingCharacters(in: .whitespaces) }
          untilIds.append(contentsOf: deps)
          hasUntil = true
        } else {
          propertySegments.append(trimmed)
        }
      }
    }

    // Build start/end specs from after/until and property segments
    assignTaskSpecs(
      propertySegments: propertySegments,
      hasAfter: hasAfter,
      hasUntil: hasUntil,
      afterIds: afterIds,
      untilIds: untilIds,
      id: &id,
      startSpec: &startSpec,
      endSpec: &endSpec
    )

    // Auto-generate ID if not provided (GT-25)
    autoIdCounter += 1
    let taskId = id ?? "task\(autoIdCounter)"

    let tags = GanttTaskTags(
      done: tagDone,
      active: tagActive,
      crit: tagCrit,
      milestone: tagMilestone,
      vert: tagVert
    )

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let taskRange = SourceRange(start: startRange.start, end: endRange.end)

    return GanttTask(
      name: taskName,
      id: taskId,
      tags: tags,
      startSpec: startSpec,
      endSpec: endSpec,
      range: taskRange
    )
  }

  /// Collect comma-separated segments from the current line.
  mutating func collectSegments() -> [String] {
    var segments: [String] = []
    var currentSegment: [String] = []

    skipTrivia()

    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }

      if case .comma = current.kind {
        segments.append(currentSegment.joined())
        currentSegment = []
        advance()
        continue
      }

      currentSegment.append(current.lexeme)
      advance()
    }

    // Don't forget the last segment
    if !currentSegment.isEmpty {
      segments.append(currentSegment.joined())
    }

    return segments
  }

  /// Assign non-tag, non-dependency segments to id, startSpec, endSpec.
  ///
  /// Mermaid Gantt task line format after tags/dependencies:
  /// - With `after`: after fills startSpec; remaining = [id,] endSpec
  /// - With `until`: until fills endSpec; remaining = [id,] startSpec
  /// - No deps, 1 segment: endSpec (date or duration)
  /// - No deps, 2 segments: (startDate, endDate/duration) or (id, endDate/duration)
  /// - No deps, 3 segments: (id, startDate, endDate/duration)
  mutating func assignTaskSpecs(
    propertySegments: [String],
    hasAfter: Bool,
    hasUntil: Bool,
    afterIds: [String],
    untilIds: [String],
    id: inout String?,
    startSpec: inout GanttDateSpec?,
    endSpec: inout GanttDateSpec?
  ) {
    if hasAfter {
      startSpec = .after(afterIds)
      // Remaining property segments: [id,] endSpec
      switch propertySegments.count {
      case 0:
        break
      case 1:
        endSpec = classifyDateOrDuration(propertySegments[0])
      default:
        id = propertySegments[0]
        endSpec = classifyDateOrDuration(propertySegments[1])
      }
      // If there's also an until (unlikely but handle it)
      if hasUntil {
        endSpec = .until(untilIds)
      }
      return
    }

    if hasUntil {
      endSpec = .until(untilIds)
      // Remaining property segments: [id,] startSpec
      switch propertySegments.count {
      case 0:
        break
      case 1:
        startSpec = classifyDateOrDuration(propertySegments[0])
      default:
        id = propertySegments[0]
        startSpec = classifyDateOrDuration(propertySegments[1])
      }
      return
    }

    // No after/until dependencies
    switch propertySegments.count {
    case 0:
      break
    case 1:
      // Single value: end date or duration
      endSpec = classifyDateOrDuration(propertySegments[0])
    case 2:
      // Could be: (startDate, endDate/duration) or (id, endDate/duration)
      let first = propertySegments[0]
      if looksLikeId(first) {
        id = first
        endSpec = classifyDateOrDuration(propertySegments[1])
      } else {
        startSpec = classifyDateOrDuration(first)
        endSpec = classifyDateOrDuration(propertySegments[1])
      }
    case 3:
      id = propertySegments[0]
      startSpec = classifyDateOrDuration(propertySegments[1])
      endSpec = classifyDateOrDuration(propertySegments[2])
    default:
      // More than 3: treat first as id, second as start, last as end
      id = propertySegments[0]
      startSpec = classifyDateOrDuration(propertySegments[1])
      endSpec = classifyDateOrDuration(propertySegments.last!)
    }
  }

  /// Classify a raw string as either a duration or a date spec.
  /// Duration strings match the pattern: digits (optional decimal) followed by a unit letter.
  /// Everything else is treated as a date string.
  func classifyDateOrDuration(_ value: String) -> GanttDateSpec {
    let trimmed = value.trimmingCharacters(in: .whitespaces)
    if looksLikeDuration(trimmed) {
      return .duration(trimmed)
    }
    return .date(trimmed)
  }

  /// Heuristic: duration strings are a number followed by a unit suffix.
  /// Valid units: d, w, h, m, s, ms, M, y
  func looksLikeDuration(_ s: String) -> Bool {
    guard !s.isEmpty else { return false }
    // Must start with a digit
    guard let first = s.unicodeScalars.first, first.isASCIIDigit else { return false }
    // Must end with a letter
    guard let last = s.unicodeScalars.last, last.isASCIILetter else { return false }
    return true
  }

  /// Heuristic: an identifier segment typically doesn't contain spaces, dashes in
  /// date patterns, or start with a digit.
  func looksLikeId(_ segment: String) -> Bool {
    let trimmed = segment.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return false }
    // If it starts with a letter and has no spaces, likely an id
    guard let first = trimmed.unicodeScalars.first else { return false }
    if first.isASCIILetter && !trimmed.contains(" ") && !trimmed.contains("-") {
      return true
    }
    return false
  }
}

// MARK: - Unicode.Scalar Helpers

private extension Unicode.Scalar {
  var isASCIILetter: Bool {
    (value >= 0x41 && value <= 0x5A) || (value >= 0x61 && value <= 0x7A)
  }

  var isASCIIDigit: Bool {
    value >= 0x30 && value <= 0x39
  }
}
