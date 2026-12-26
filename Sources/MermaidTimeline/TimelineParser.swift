import Foundation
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

// MARK: - Internal Types

/// A section while it is read. Its periods and events are added in place, because a copy for each one takes too long.
private struct OpenSection {
  /// `nil` for the periods in front of the first `section`.
  let name: String?
  /// The range of the `section` keyword, or of the first period if there is none.
  let start: SourceRange
  var periods: [OpenPeriod] = []

  var section: TimelineSection {
    let end = periods.last?.range ?? start
    return TimelineSection(
      name: name ?? "",
      periods: periods.map { TimelinePeriod(name: $0.name, events: $0.events, range: $0.range) },
      range: SourceRange(start: start.start, end: end.end)
    )
  }
}

private struct OpenPeriod {
  let name: String
  private(set) var events: [TimelineEvent]
  private(set) var range: SourceRange

  mutating func append(_ event: TimelineEvent) {
    events.append(event)
    range = SourceRange(start: range.start, end: event.range.end)
  }
}

private extension MermaidToken {
  /// The lexer makes one token of `"a : b"`, but in a timeline a `"` is a sign like any other. So its colons become tokens again.
  var withoutString: [MermaidToken] {
    switch kind {
    case .stringLiteral, .markdownStringLiteral: break
    default: return [self]
    }
    guard lexeme.contains(":") else { return [self] }
    var tokens: [MermaidToken] = []
    var start = range.start
    var rest = lexeme.unicodeScalars[...]
    while let first = rest.first {
      let isBlank = first.properties.isWhitespace
      let part = first == ":" ? rest.prefix(1) : rest.prefix { $0 != ":" && $0.properties.isWhitespace == isBlank }
      let text = String(part)
      let end = SourcePosition(offset: start.offset + text.utf8.count, line: start.line, column: start.column + part.count)
      let kind: MermaidTokenKind = first == ":" ? .colon : isBlank ? .whitespace(text) : .identifier(text)
      tokens.append(MermaidToken(kind: kind, lexeme: text, range: SourceRange(start: start, end: end)))
      start = end
      rest = rest[part.endIndex...]
    }
    return tokens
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

  /// The title of the timeline.
  var title: String?

  /// The sections up to here. Periods and events belong to the last one.
  var sections: [OpenSection] = []

  /// Accessibility title.
  var accessibilityTitle: String?

  /// Accessibility description.
  var accessibilityDescription: String?

  init(tokens: [MermaidToken], source: String) {
    self.tokens = tokens.endingWithEOF.flatMap(\.withoutString)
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

    parseBody()

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return TimelineDiagram(
      direction: direction,
      title: title,
      sections: sections.map(\.section),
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

  mutating func parseBody() {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      switch current.kind {
      case .hash, .colorLiteral:
        // A line that begins with `#` is a comment (TL-32). The lexer takes the beginning of `#added later` for a color.
        skipToEndOfLine()
      case .kwTitle:
        parseTitle()
      case .kwAccTitle, .kwAccDescr:
        parseAccessibility()
      case .kwSection:
        parseSection()
      case .colon:
        parseContinuationEvents()
      default:
        parsePeriodLine()
      }
    }
  }

  mutating func parseTitle() {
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
  }

  /// `accTitle: text`, `accDescr: text` or `accDescr { lines }`. The colon may be missing.
  mutating func parseAccessibility() {
    let isTitle = current.kind == .kwAccTitle
    let text: String
    if let (statement, end) = tokens[position...].accessibilityStatement(&diagnostics) {
      text = statement
      position = end
    } else {
      advance() // consume the keyword
      text = consumeRestOfLine().0
    }
    if isTitle {
      accessibilityTitle = text
    } else {
      accessibilityDescription = text
    }
  }

  // MARK: - Section Parsing

  mutating func parseSection() {
    let startRange = current.range
    advance() // consume 'section'
    skipTrivia()
    let (sectionName, _) = consumeRestOfLine()
    sections.append(OpenSection(name: sectionName, start: startRange))
  }

  /// A line `: EventText : EventText2`. The events belong to the last period of the section.
  mutating func parseContinuationEvents() {
    guard isAtEvent else {
      // TL-41: No event begins here
      diagnostics.append(.error(
        "An event begins with ': '",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
      return skipToEndOfLine()
    }
    guard let lastPeriod = sections.last?.periods.indices.last else {
      // TL-28: Event before any period
      diagnostics.append(.error(
        "Event has no associated period",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
      return skipToEndOfLine()
    }
    for event in parseEvents(rangeWithColon: true) {
      sections[sections.count - 1].periods[lastPeriod].append(event)
    }
  }

  // MARK: - Period Parsing

  /// Adds the period of a line to the section. The first one without a `section` in front of it opens one without a name.
  mutating func parsePeriodLine() {
    if let period = tryParsePeriod() {
      if sections.isEmpty { sections.append(OpenSection(name: nil, start: period.range)) }
      sections[sections.count - 1].periods.append(period)
    } else {
      // Unrecognized line — skip with error (TL-37)
      diagnostics.append(.error(
        sections.last?.name == nil ? "Unrecognized timeline content" : "Unrecognized timeline content in section",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
      skipToEndOfLine()
    }
  }

  /// Try to parse a period line: `PeriodName : EventText : EventText2`
  /// A period line is any non-keyword text potentially followed by `:` and events.
  /// Multiple events on the same line are split by ` : ` (colon with surrounding context).
  mutating func tryParsePeriod() -> OpenPeriod? {
    let startRange = current.range
    let savedPosition = position

    // Collect the period name (text before the first event or end of line)
    var nameParts: [String] = []
    var endRange = startRange
    var colon: SourceRange?

    while !isAtEnd && current.kind != .newline && !isAtEvent {
      if case .colon = current.kind { colon = colon ?? current.range }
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
    if let colon {
      // TL-41: `12:30 : lunch` or `2004:x`
      diagnostics.append(.error(
        "A period name cannot contain ':'; an event begins with ': '",
        at: colon,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    }

    // Continuation events (`: text` lines) are handled by `parseContinuationEvents`.
    if isAtEvent { endRange = current.range }
    let events = parseEvents(rangeWithColon: false)

    let periodEnd = events.last?.range ?? endRange
    let periodRange = SourceRange(start: startRange.start, end: periodEnd.end)
    return OpenPeriod(name: periodName, events: events, range: periodRange)
  }

  // MARK: - Event Parsing

  /// Whether an event begins here: a colon with a blank or the end of the line behind it. Any other colon is text (TL-26).
  var isAtEvent: Bool {
    guard case .colon = current.kind, position + 1 < tokens.count else { return false }
    return tokens[position + 1].lexeme.first?.isWhitespace ?? true
  }

  /// Reads the events from here to the end of the line: `: Facebook : Google` gives `Facebook` and `Google` (TL-21).
  mutating func parseEvents(rangeWithColon: Bool) -> [TimelineEvent] {
    var events: [TimelineEvent] = []
    while isAtEvent {
      let colon = current.range
      advance() // consume colon
      skipTrivia()

      let textStart = current.range.start
      var parts: [String] = []
      var end = textStart
      while !isAtEnd && current.kind != .newline && !isAtEvent {
        parts.append(current.lexeme)
        end = current.range.end
        advance()
      }

      let text = parts.joined().trimmingCharacters(in: .whitespaces)
      if text.isEmpty {
        // TL-30: Empty event text
        diagnostics.append(.error(
          "Empty event text is not valid",
          at: isAtEvent ? current.range : colon,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
      } else {
        events.append(TimelineEvent(text: text, range: SourceRange(start: rangeWithColon ? colon.start : textStart, end: end)))
      }
    }
    return events
  }
}
