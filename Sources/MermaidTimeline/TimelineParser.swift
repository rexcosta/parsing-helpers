import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into a `TimelineDiagram` AST.
///
/// The parser expects tokens produced by `MermaidLexer` in `timeline` mode.
/// It recognises title, section, period, and event declarations and produces
/// structured diagnostics for invalid input.
public struct TimelineParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into a `TimelineDiagram`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic messages).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (TimelineDiagram?, DiagnosticCollection) {
    var state = TimelineParserState(tokens: tokens, source: source)
    let diagram = state.parseDiagram()
    return (diagram, state.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct TimelineParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()

  /// The parsed direction for the timeline.
  var direction: TimelineDirection = .leftToRight

  /// Accessibility title.
  var accessibilityTitle: String?

  /// Accessibility description.
  var accessibilityDescription: String?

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

  mutating func parseDiagram() -> TimelineDiagram? {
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

    // Expect timeline keyword
    guard case .kwTimeline = current.kind else {
      diagnostics.append(.error(
        "Expected 'timeline' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance()
    skipTrivia()

    // Parse optional direction on the declaration line (e.g. `timeline LR`, `timeline TD`)
    parseDirectionDeclaration()

    // Skip rest of declaration line
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      advance()
    }
    if case .newline = current.kind { advance() }

    // Parse body
    var title: String?
    var sections: [TimelineSection] = []
    var implicitPeriods: [TimelinePeriod] = []
    var implicitSectionStart: SourceRange?

    parseBody(
      title: &title,
      sections: &sections,
      implicitPeriods: &implicitPeriods,
      implicitSectionStart: &implicitSectionStart
    )

    // If there are implicit periods (no section declared), wrap them in a default section
    if !implicitPeriods.isEmpty {
      let sectionStart = implicitSectionStart ?? startRange
      let sectionEnd = implicitPeriods.last?.range ?? sectionStart
      let sectionRange = SourceRange(start: sectionStart.start, end: sectionEnd.end)
      sections.insert(
        TimelineSection(name: "", periods: implicitPeriods, range: sectionRange),
        at: 0
      )
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return TimelineDiagram(
      direction: direction,
      title: title,
      sections: sections,
      range: diagramRange,
      accessibilityTitle: accessibilityTitle,
      accessibilityDescription: accessibilityDescription
    )
  }

  // MARK: - Direction Parsing

  mutating func parseDirectionDeclaration() {
    // Check for direction: LR or TD
    // Patterns: `timeline LR`, `timeline TD`, `timeline`
    if case .identifier(let text) = current.kind {
      switch text.uppercased() {
      case "LR":
        direction = .leftToRight
        advance()
      case "TD":
        direction = .topDown
        advance()
      default:
        break
      }
    }
  }

  // MARK: - Body Parsing

  mutating func parseBody(
    title: inout String?,
    sections: inout [TimelineSection],
    implicitPeriods: inout [TimelinePeriod],
    implicitSectionStart: inout SourceRange?
  ) {
    // Track whether any period has been declared (for event-before-period detection).
    var currentPeriodExists = false

    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Handle # comments (TL-32): `#` at the start of a token position begins a line comment
      if case .hash = current.kind {
        skipToEndOfLine()
        continue
      }

      switch current.kind {
      case .kwTitle:
        let titleStartRange = current.range
        advance() // consume 'title'
        skipTrivia()
        // Optional colon after title
        if case .colon = current.kind { advance() }
        let (text, _) = consumeRestOfLine()
        if !text.isEmpty {
          title = text
        } else {
          diagnostics.append(.warning(
            "Empty title",
            at: titleStartRange,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
        }

      case .kwAccTitle:
        parseAccTitle()

      case .kwAccDescr:
        parseAccDescr()

      case .kwAccDescrMultiline:
        parseAccDescrMultiline()

      case .kwSection:
        let section = parseSection()
        sections.append(section)
        // After a section, periods within it are tracked by parseSection itself
        currentPeriodExists = !section.periods.isEmpty

      case .colon:
        // Continuation event line (`: text`) — check if we have a period
        if !currentPeriodExists && implicitPeriods.isEmpty {
          // TL-28: Event before any period
          diagnostics.append(.error(
            "Event has no associated period",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
          skipToEndOfLine()
        } else {
          // This is a continuation event — append to the last period in the
          // most recent context (implicit periods or last section)
          let evStart = current.range
          advance() // consume colon
          skipTrivia()
          let (evText, evRange) = consumeRestOfLine()
          if evText.isEmpty {
            // TL-30: Empty event text
            diagnostics.append(.error(
              "Empty event text is not valid",
              at: evStart,
              code: MermaidDiagnosticCode.syntaxError.rawValue
            ))
          } else {
            let combinedRange = SourceRange(start: evStart.start, end: evRange.end)
            let event = TimelineEvent(text: evText, range: combinedRange)
            if !sections.isEmpty {
              appendEventToLastPeriod(in: &sections[sections.count - 1], event: event)
            } else if !implicitPeriods.isEmpty {
              appendEventToPeriod(&implicitPeriods[implicitPeriods.count - 1], event: event)
            }
          }
        }

      default:
        // Try to parse as a period (text followed by optional colon + events)
        if let period = tryParsePeriod() {
          if implicitSectionStart == nil {
            implicitSectionStart = period.range
          }
          implicitPeriods.append(period)
          currentPeriodExists = true
        } else {
          // Unrecognized line — skip with error (TL-37)
          diagnostics.append(.error(
            "Unrecognized timeline content",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
          skipToEndOfLine()
        }
      }
    }
  }

  // MARK: - Accessibility Parsing

  mutating func parseAccTitle() {
    advance() // consume 'accTitle'
    skipTrivia()
    if case .colon = current.kind { advance() }
    skipTrivia()
    var title = ""
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      title += current.lexeme
      advance()
    }
    accessibilityTitle = title.trimmingCharacters(in: .whitespaces)
  }

  mutating func parseAccDescr() {
    advance() // consume 'accDescr'
    skipTrivia()
    if case .colon = current.kind { advance() }
    skipTrivia()
    var descr = ""
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      descr += current.lexeme
      advance()
    }
    accessibilityDescription = descr.trimmingCharacters(in: .whitespaces)
  }

  mutating func parseAccDescrMultiline() {
    advance() // consume 'accDescr {'
    var descr = ""
    while !isAtEnd {
      if case .braceClose = current.kind {
        advance()
        break
      }
      if current.isEOF { break }
      descr += current.lexeme
      advance()
    }
    accessibilityDescription = descr.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // MARK: - Section Parsing

  mutating func parseSection() -> TimelineSection {
    let startRange = current.range
    advance() // consume 'section'
    skipTrivia()
    let (sectionName, _) = consumeRestOfLine()

    var periods: [TimelinePeriod] = []

    // Parse periods until we hit another section, title, or EOF
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Handle # comments in sections
      if case .hash = current.kind {
        skipToEndOfLine()
        continue
      }

      // Stop at next section, title, or accessibility keywords
      switch current.kind {
      case .kwSection, .kwTitle, .kwAccTitle, .kwAccDescr, .kwAccDescrMultiline:
        let endRange = periods.last?.range ?? startRange
        let sectionRange = SourceRange(start: startRange.start, end: endRange.end)
        return TimelineSection(name: sectionName, periods: periods, range: sectionRange)
      case .colon:
        // Continuation event line: `: EventText`
        if periods.isEmpty {
          // TL-28: Event before any period in this section
          diagnostics.append(.error(
            "Event has no associated period",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
          skipToEndOfLine()
        } else {
          let evStart = current.range
          advance() // consume colon
          skipTrivia()
          let (evText, evRange) = consumeRestOfLine()
          if evText.isEmpty {
            // TL-30: Empty event text
            diagnostics.append(.error(
              "Empty event text is not valid",
              at: evStart,
              code: MermaidDiagnosticCode.syntaxError.rawValue
            ))
          } else {
            let combinedRange = SourceRange(start: evStart.start, end: evRange.end)
            let event = TimelineEvent(text: evText, range: combinedRange)
            appendEventToPeriod(&periods[periods.count - 1], event: event)
          }
        }
      default:
        // Try to parse as a period
        if let period = tryParsePeriod() {
          periods.append(period)
        } else {
          // Unrecognized line — skip with error (TL-37)
          diagnostics.append(.error(
            "Unrecognized timeline content in section",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
          skipToEndOfLine()
        }
      }
    }

    let endRange = periods.last?.range ?? startRange
    let sectionRange = SourceRange(start: startRange.start, end: endRange.end)
    return TimelineSection(name: sectionName, periods: periods, range: sectionRange)
  }

  // MARK: - Period Parsing

  /// Try to parse a period line: `PeriodName : EventText : EventText2`
  /// A period line is any non-keyword text potentially followed by `:` and events.
  /// Multiple events on the same line are split by ` : ` (colon with surrounding context).
  mutating func tryParsePeriod() -> TimelinePeriod? {
    let startRange = current.range
    let savedPosition = position

    // Collect the period name (text before colon or end of line)
    var nameParts: [String] = []
    var foundColon = false
    var endRange = startRange

    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      if case .colon = current.kind {
        foundColon = true
        endRange = current.range
        advance() // consume colon
        break
      }
      nameParts.append(current.lexeme)
      endRange = current.range
      advance()
    }

    let periodName = nameParts.joined().trimmingCharacters(in: .whitespaces)

    // A period must have a non-empty name
    guard !periodName.isEmpty else {
      position = savedPosition
      return nil
    }

    var events: [TimelineEvent] = []

    if foundColon {
      // Parse events on same line — split by colon (TL-21)
      // e.g. `2004 : Facebook : Google : LinkedIn`
      // After consuming the first colon above, we parse the rest of the line
      // splitting at each colon to get individual events.
      parseEventsOnLine(&events)
    }

    // No longer greedily consume subsequent lines here; continuation events
    // (`: text` lines) are handled by the body/section parser which appends
    // them to the last period.

    let periodEnd = events.last?.range ?? endRange
    let periodRange = SourceRange(start: startRange.start, end: periodEnd.end)
    return TimelinePeriod(name: periodName, events: events, range: periodRange)
  }

  /// Parse the remaining tokens on the current line as colon-delimited events.
  /// Called after the first colon of a period line has been consumed.
  /// `2004 : Facebook : Google` — after consuming `2004 :`, this parses `Facebook : Google`
  /// producing events ["Facebook", "Google"].
  mutating func parseEventsOnLine(_ events: inout [TimelineEvent]) {
    skipTrivia()

    // Accumulate tokens for the current event
    var eventParts: [String] = []
    var eventStartRange = current.range
    var eventEndRange = current.range

    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }

      if case .colon = current.kind {
        // Flush the current event
        let eventText = eventParts.joined().trimmingCharacters(in: .whitespaces)
        if !eventText.isEmpty {
          let evRange = SourceRange(start: eventStartRange.start, end: eventEndRange.end)
          events.append(TimelineEvent(text: eventText, range: evRange))
        } else {
          // TL-30: Empty event text
          diagnostics.append(.error(
            "Empty event text is not valid",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
        }
        advance() // consume colon
        skipTrivia()
        eventParts = []
        eventStartRange = current.range
        eventEndRange = current.range
        continue
      }

      eventParts.append(current.lexeme)
      eventEndRange = current.range
      advance()
    }

    // Flush the last event
    let eventText = eventParts.joined().trimmingCharacters(in: .whitespaces)
    if !eventText.isEmpty {
      let evRange = SourceRange(start: eventStartRange.start, end: eventEndRange.end)
      events.append(TimelineEvent(text: eventText, range: evRange))
    }
    // Note: trailing colon with nothing after (`: `) is already handled above
    // as an empty event — diagnosed at flush time.
  }

  // MARK: - Helpers

  /// Append an event to the last period in a section (mutating the section's periods array).
  mutating func appendEventToLastPeriod(in section: inout TimelineSection, event: TimelineEvent) {
    guard !section.periods.isEmpty else { return }
    var periods = section.periods
    var lastPeriod = periods[periods.count - 1]
    var events = lastPeriod.events
    events.append(event)
    let newRange = SourceRange(start: lastPeriod.range.start, end: event.range.end)
    lastPeriod = TimelinePeriod(name: lastPeriod.name, events: events, range: newRange)
    periods[periods.count - 1] = lastPeriod
    section = TimelineSection(name: section.name, periods: periods, range: section.range)
  }

  /// Append an event to a period (mutating).
  mutating func appendEventToPeriod(_ period: inout TimelinePeriod, event: TimelineEvent) {
    var events = period.events
    events.append(event)
    let newRange = SourceRange(start: period.range.start, end: event.range.end)
    period = TimelinePeriod(name: period.name, events: events, range: newRange)
  }
}
