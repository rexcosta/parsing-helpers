import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into a `StateDiagram` AST.
///
/// The parser expects tokens produced by `MermaidLexer` for a `stateDiagram` or
/// `stateDiagram-v2` diagram. It recognises state declarations, transitions,
/// composite states, concurrent regions, forks/joins/choices, notes, and
/// produces structured diagnostics for invalid input.
public struct StateDiagramParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into a `StateDiagram`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic ranges).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (StateDiagram?, DiagnosticCollection) {
    var state = StateParserState(tokens: tokens, source: source)
    let diagram = state.parseDiagram()
    return (diagram, state.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct StateParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()
  let stack = StackLimit()
  /// True once a search for `end note` has failed, so that later notes do not search to the end again.
  var noEndNoteAhead = false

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

  func peek(ahead offset: Int = 0) -> MermaidToken? {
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

  /// Goes past the next line break or `;`, or up to a `}`, which closes the composite state around the statement.
  mutating func skipToEndOfLine() {
    while !isAtEnd, current.kind != .braceClose {
      let token = advance()
      if token.kind == .newline || token.kind == .semicolon { return }
    }
  }

  /// Skips the rest of the statement, and warns if that leaves something out.
  mutating func skipUnrecognized() {
    let first = position
    if let end = tokens[first...].endOfDescriptionBlock {
      position = end
    } else {
      skipToEndOfLine()
    }
    diagnostics.warnUnrecognized(tokens[first..<position])
  }

  /// Reports an error about everything from `start` to here, which is left out of the diagram.
  mutating func reportSkipped(from start: Int, _ message: String, code: MermaidDiagnosticCode) {
    let range = tokens[start..<position].content?.range ?? current.range
    diagnostics.append(.error(message, at: range, code: code.rawValue))
  }

  // MARK: - Top-level Diagram

  mutating func parseDiagram() -> StateDiagram? {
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

    // Expect stateDiagram keyword and determine version
    let version: StateVersion
    switch current.kind {
    case .kwStateDiagramV2:
      version = .v2
    case .kwStateDiagram:
      version = .v1
    default:
      diagnostics.append(.error(
        "Expected 'stateDiagram' or 'stateDiagram-v2' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance()
    skipUnrecognized()
    skipTriviaAndNewlines()

    // Parse body
    var states: [StateDefinition] = []
    var transitions: [StateTransition] = []
    var notes: [StateNote] = []
    var direction: MermaidDirection?

    parseBody(states: &states, transitions: &transitions, notes: &notes, direction: &direction, insideComposite: false)

    // Semantic validation: detect [*] --> [*] transitions
    for transition in transitions {
      if transition.from == "[*]" && transition.to == "[*]" {
        diagnostics.append(.error(
          "Direct transition from start to end state",
          at: transition.range,
          code: MermaidDiagnosticCode.semanticError.rawValue
        ))
      }
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return StateDiagram(
      version: version,
      direction: direction,
      states: states,
      transitions: transitions,
      notes: notes,
      range: diagramRange
    )
  }

  // MARK: - Body Parsing

  mutating func parseBody(
    states: inout [StateDefinition],
    transitions: inout [StateTransition],
    notes: inout [StateNote],
    direction: inout MermaidDirection?,
    insideComposite: Bool
  ) {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd || (insideComposite && isAtEndOfRegion) { break }

      if case .kwState = current.kind {
        parseStateDeclaration(states: &states, transitions: &transitions, notes: &notes, direction: &direction)
      } else {
        parseFlatStatement(states: &states, transitions: &transitions, notes: &notes, direction: &direction)
      }
    }
  }

  /// `}` ends a composite state, and `--` one of its regions.
  var isAtEndOfRegion: Bool { current.kind == .braceClose || isAtSeparator }

  /// Parses a statement that contains no others. Stays out of `parseBody`, which calls itself through
  /// `parseStateDeclaration`: every byte that those two keep on the stack costs nesting depth.
  @inline(never)
  mutating func parseFlatStatement(
    states: inout [StateDefinition],
    transitions: inout [StateTransition],
    notes: inout [StateNote],
    direction: inout MermaidDirection?
  ) {
    switch current.kind {
    case _ where isAtEndOfRegion: // outside a composite state
      let start = position
      let isBrace = current.kind == .braceClose
      if isBrace { advance() } else { consumeConcurrentSeparator() }
      reportSkipped(
        from: start,
        isBrace ? "'}' closes no composite state" : "Concurrent separator '--' is only valid inside composite states",
        code: .syntaxError
      )

    case .kwNoteLC, .kwNote:
      if let note = parseNote() { notes.append(note) }

    case .kwEndNote:
      let start = position
      advance()
      reportSkipped(from: start, "'end note' without a note", code: .syntaxError)

    case .kwDirection:
      let start = position
      advance()
      skipTrivia()
      if let text = consumeIdentifierText(), let parsed = parseDirection(text) {
        direction = parsed
      } else {
        position = start
      }
      skipUnrecognized()

    case .kwClassDef, .kwClass: // styles are not supported
      skipUnrecognized()

    default:
      if !tryParseTransitionOrState(states: &states, transitions: &transitions) { skipUnrecognized() }
    }
  }

  // MARK: - Direction Parsing

  func parseDirection(_ text: String) -> MermaidDirection? {
    switch text.uppercased() {
    case "TB", "TD":
      return .topToBottom
    case "BT":
      return .bottomToTop
    case "LR":
      return .leftToRight
    case "RL":
      return .rightToLeft
    default:
      return nil
    }
  }

  // MARK: - State Declaration

  mutating func parseStateDeclaration(
    states: inout [StateDefinition],
    transitions: inout [StateTransition],
    notes: inout [StateNote],
    direction: inout MermaidDirection?
  ) {
    let start = position
    let startRange = current.range
    advance() // consume 'state'
    skipTrivia()

    // Check for quoted description: state "Description" as id
    var description: String?
    var stateId: String

    if case .stringLiteral(let str) = current.kind {
      description = unquoteString(str)
      advance()
      skipTrivia()

      // Expect 'as' keyword (may be .kwAs or identifier("as"))
      if case .kwAs = current.kind {
        advance()
        skipTrivia()
      } else if case .identifier(let asText) = current.kind, asText == "as" {
        advance()
        skipTrivia()
      }

      guard let id = consumeIdentifierText() else {
        skipToEndOfLine()
        reportSkipped(from: start, "Expected state identifier after 'as'", code: .expectedToken)
        return
      }
      stateId = id
    } else if let id = consumeIdentifierText() {
      stateId = id
    } else {
      skipToEndOfLine()
      reportSkipped(from: start, "Expected state name", code: .expectedToken)
      return
    }

    skipTrivia()

    let annotation = position
    let stateType = parseAnnotation()
    let annotationEnd = position
    skipTrivia()

    // Check for composite state body { ... }
    if case .braceOpen = current.kind {
      if stateType != .simple { diagnostics.warnUnrecognized(tokens[annotation..<annotationEnd]) }
      guard !stack.isReached else {
        position = tokens.skipOverlyDeepBlock(
          at: position, opens: { $0 == .braceOpen }, closes: { $0 == .braceClose }, diagnostics: &diagnostics
        )
        return
      }
      advance() // consume {
      skipTriviaAndNewlines()

      var childStates: [StateDefinition] = []
      var childTransitions: [StateTransition] = []
      var childDirection: MermaidDirection?
      let bodyStart = current.range.start
      parseBody(
        states: &childStates,
        transitions: &childTransitions,
        notes: &notes,
        direction: &childDirection,
        insideComposite: true
      )

      // A `--` makes what has been read so far the first of several regions
      var regions: [ConcurrentRegion]?
      if isAtSeparator {
        regions = [makeRegion(from: bodyStart, childStates, childTransitions, childDirection)] + parseFurtherRegions(notes: &notes)
        childStates = []
        childTransitions = []
        childDirection = nil
      }

      // Consume closing brace
      let unclosed: Bool
      if case .braceClose = current.kind {
        advance()
        unclosed = false
      } else {
        diagnostics.append(.error(
          "Unclosed composite state '\(stateId)' started at line \(startRange.start.line + 1); implicitly closed at end of input",
          at: startRange,
          code: MermaidDiagnosticCode.unclosedBlock.rawValue
        ))
        unclosed = true
      }
      _ = unclosed

      let endRange = position > 0 ? tokens[position - 1].range : startRange
      let range = SourceRange(start: startRange.start, end: endRange.end)

      let compositeState = StateDefinition(
        id: stateId,
        description: description,
        type: .composite,
        children: childStates,
        transitions: childTransitions,
        concurrentRegions: regions,
        direction: childDirection,
        range: range
      )
      states.append(compositeState)
    } else {
      // Simple state declaration
      let endRange = position > 0 ? tokens[position - 1].range : startRange
      let range = SourceRange(start: startRange.start, end: endRange.end)

      let stateNode = StateDefinition(
        id: stateId,
        description: description,
        type: stateType,
        children: nil,
        transitions: nil,
        concurrentRegions: nil,
        range: range
      )
      states.append(stateNode)
      skipUnrecognized()
    }
  }

  /// `<<choice>>`, `<<fork>>` or `<<join>>` after the name of a state. The lexer may produce these as dedicated
  /// keyword tokens, or as chevronOpen + identifier + chevronClose. Any other `<<…>>` is reported.
  mutating func parseAnnotation() -> StateType {
    let start = position
    switch current.kind {
    case .kwChoiceAnnotation:
      advance()
      return .choice
    case .kwForkAnnotation:
      advance()
      return .fork
    case .kwJoinAnnotation:
      advance()
      return .join
    case .chevronOpen:
      advance() // consume <<
      skipTrivia()
      guard case .identifier(let name) = current.kind else { break }
      advance() // consume identifier
      skipTrivia()
      guard case .chevronClose = current.kind else { break }
      advance() // consume >>
      switch name.lowercased() {
      case "choice": return .choice
      case "fork": return .fork
      case "join": return .join
      default: diagnostics.warnUnrecognized(tokens[start..<position])
      }
      return .simple
    default:
      return .simple
    }
    position = start
    return .simple
  }

  // MARK: - Concurrent Regions

  /// Whether a `--` that separates regions starts here.
  var isAtSeparator: Bool { current.kind == .kwConcurrentSeparator || isConcurrentSeparator() }

  /// Check if the current token position represents a concurrent separator.
  /// The lexer may produce `kwConcurrentSeparator`, or two consecutive `.minus` tokens
  /// on a line by themselves. A comment, `;` or `}` may follow.
  func isConcurrentSeparator() -> Bool {
    guard case .minus = current.kind else { return false }
    // Check that next non-whitespace token is also minus, and the last thing on the line
    var scanPos = position + 1
    // Skip whitespace between the two minus tokens (unlikely but be safe)
    while scanPos < tokens.count {
      if case .whitespace = tokens[scanPos].kind {
        scanPos += 1
        continue
      }
      break
    }
    guard scanPos < tokens.count, case .minus = tokens[scanPos].kind else { return false }
    // After the second minus, check that it's end of line
    scanPos += 1
    while scanPos < tokens.count {
      switch tokens[scanPos].kind {
      case .whitespace:
        scanPos += 1
        continue
      case .newline, .eof, .braceClose, .semicolon, .lineComment:
        return true
      default:
        // If there's something else (like '>'), this is an arrow, not separator
        return false
      }
    }
    return true
  }

  /// Consume a concurrent separator (two minus tokens).
  mutating func consumeConcurrentSeparator() {
    if case .kwConcurrentSeparator = current.kind {
      advance()
      return
    }
    // Consume two minus tokens
    if case .minus = current.kind {
      advance()
    }
    // Skip whitespace between
    while !isAtEnd, case .whitespace = current.kind { advance() }
    if case .minus = current.kind {
      advance()
    }
  }

  /// Parses the regions after the first one, each from its `--` on.
  mutating func parseFurtherRegions(notes: inout [StateNote]) -> [ConcurrentRegion] {
    var regions: [ConcurrentRegion] = []

    while isAtSeparator {
      consumeConcurrentSeparator()
      skipTriviaAndNewlines()
      if isAtEnd { break }

      let start = current.range.start
      var states: [StateDefinition] = []
      var transitions: [StateTransition] = []
      var direction: MermaidDirection?
      parseBody(
        states: &states,
        transitions: &transitions,
        notes: &notes,
        direction: &direction,
        insideComposite: true
      )
      regions.append(makeRegion(from: start, states, transitions, direction))
    }

    return regions
  }

  func makeRegion(
    from start: SourcePosition, _ states: [StateDefinition], _ transitions: [StateTransition], _ direction: MermaidDirection?
  ) -> ConcurrentRegion {
    ConcurrentRegion(
      states: states,
      transitions: transitions,
      direction: direction,
      range: SourceRange(start: start, end: tokens[position - 1].range.end)
    )
  }

  // MARK: - Transition or State Reference

  @discardableResult
  mutating func tryParseTransitionOrState(
    states: inout [StateDefinition],
    transitions: inout [StateTransition]
  ) -> Bool {
    let savedPosition = position

    // Try to parse a state reference (identifier or [*])
    guard let leftId = consumeStateReference() else {
      position = savedPosition
      return false
    }
    skipTrivia()
    skipStyleClass()
    skipTrivia()

    // Check for colon syntax: stateId : description
    if case .colon = current.kind {
      // Check if this is a simple state description, not a transition label
      // If there's no arrow before the colon, it's a description
      advance() // consume :
      skipTrivia()
      let desc = consumeRestOfLine()

      let startPos = tokens[savedPosition].range.start
      let endPos = position > 0 ? tokens[position - 1].range.end : startPos
      let range = SourceRange(start: startPos, end: endPos)

      let stateNode = StateDefinition(
        id: leftId,
        description: desc.isEmpty ? nil : desc,
        type: .simple,
        range: range
      )
      states.append(stateNode)
      return true
    }

    // Check for transition arrow
    if case .stateArrow = current.kind {
      advance() // consume -->
      skipTrivia()

      guard let rightId = consumeStateReference() else {
        skipToEndOfLine()
        reportSkipped(from: savedPosition, "Expected state name after transition arrow", code: .syntaxError)
        return true
      }
      skipTrivia()
      skipStyleClass()
      skipTrivia()

      // Check for label
      var label: String?
      if case .colon = current.kind {
        advance() // consume :
        skipTrivia()
        label = consumeRestOfLine()
        if label?.isEmpty == true { label = nil }
      }

      let startPos = tokens[savedPosition].range.start
      let endPos = position > 0 ? tokens[position - 1].range.end : startPos
      let range = SourceRange(start: startPos, end: endPos)

      let transition = StateTransition(
        from: leftId,
        to: rightId,
        label: label,
        range: range
      )
      transitions.append(transition)

      // Ensure states exist
      ensureState(leftId, states: &states, range: range)
      ensureState(rightId, states: &states, range: range)

      skipUnrecognized()
      return true
    }

    // Just a bare state reference. With more text after it, it is some other statement.
    if leftId == "[*]" || hasMore {
      position = savedPosition
      return false
    }
    ensureState(leftId, states: &states, range: SourceRange(
      start: tokens[savedPosition].range.start, end: tokens[position - 1].range.end
    ))
    skipToEndOfLine()
    return true
  }

  /// Whether the statement goes on with something other than blanks, comments and directives.
  var hasMore: Bool {
    for token in tokens[position...] {
      switch token.kind {
      case .newline, .semicolon, .braceClose: return false
      default: if token.isContent { return true }
      }
    }
    return false
  }

  // MARK: - Note Parsing

  mutating func parseNote() -> StateNote? {
    let start = position
    let startRange = current.range
    advance() // consume 'note'
    skipTrivia()

    // Parse position: "right of" or "left of"
    let notePosition: StateNotePosition
    switch consumeIdentifierText()?.lowercased() {
    case "right":
      notePosition = .rightOf
    case "left":
      notePosition = .leftOf
    default: // there are no others
      position = start
      skipNote()
      diagnostics.warnUnrecognized(tokens[start..<position])
      return nil
    }
    skipTrivia()

    // Consume 'of'
    if case .identifier(let text) = current.kind, text.lowercased() == "of" {
      advance()
    } else if case .kwRightOf = current.kind {
      advance()
    } else if case .kwLeftOf = current.kind {
      advance()
    }
    skipTrivia()

    // Parse state id
    guard let stateId = consumeStateReference() else {
      skipNote()
      reportSkipped(from: start, "Expected state identifier after 'note'", code: .expectedToken)
      return nil
    }
    skipTrivia()

    // Check for single-line note with colon
    if case .colon = current.kind {
      advance() // consume :
      skipTrivia()
      let text = consumeRestOfLine()

      let endRange = position > 0 ? tokens[position - 1].range : startRange
      let range = SourceRange(start: startRange.start, end: endRange.end)

      return StateNote(
        stateId: stateId,
        position: notePosition,
        text: text,
        range: range
      )
    }

    // Multi-line note: read until "end note"
    skipTriviaAndNewlines()
    var noteText = ""
    var isClosed = false
    while !isAtEnd {
      if case .kwEndNote = current.kind {
        advance()
        isClosed = true
        break
      }
      if case .newline = current.kind {
        if !noteText.isEmpty {
          noteText += "\n"
        }
        advance()
        continue
      }
      if case .whitespace = current.kind {
        // Only add space if we have content
        if !noteText.isEmpty && !noteText.hasSuffix("\n") {
          noteText += current.lexeme
        }
        advance()
        continue
      }
      noteText += current.lexeme
      advance()
    }

    noteText = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
    if !isClosed {
      diagnostics.append(.error(
        "Unclosed note started at line \(startRange.start.line + 1); insert 'end note' to close it",
        at: startRange,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    return StateNote(
      stateId: stateId,
      position: notePosition,
      text: noteText,
      range: range
    )
  }

  /// Skips a note that belongs to no state. If its line has neither a `:` nor a quoted text, its text goes on up
  /// to `end note`.
  mutating func skipNote() {
    let line = tokens[position...].prefix { $0.kind != .newline && $0.kind != .semicolon }
    let hasText = line.contains { token in
      if case .stringLiteral = token.kind { return true }
      return token.kind == .colon
    }
    if !hasText, let end = endOfNoteText(from: line.endIndex) {
      position = end
    } else {
      skipToEndOfLine()
    }
  }

  /// The position after the next `end note`. Nil if there is none, or if it belongs to a later note.
  mutating func endOfNoteText(from start: Int) -> Int? {
    guard !noEndNoteAhead else { return nil }
    for index in start..<tokens.count {
      switch tokens[index].kind {
      case .kwEndNote:
        return index + 1
      case .kwNoteLC, .kwNote:
        let words = tokens[index...].lazy.filter(\.isContent).dropFirst().prefix(2).map { $0.lexeme.lowercased() }
        if ["right of", "left of"].contains(words.joined(separator: " ")) { return nil }
      default:
        break
      }
    }
    noEndNoteAhead = true
    return nil
  }

  // MARK: - Helpers

  mutating func consumeIdentifierText() -> String? {
    switch current.kind {
    case .identifier(let text):
      advance()
      return text
    case .text(let text):
      advance()
      return text
    default:
      return nil
    }
  }

  mutating func consumeStateReference() -> String? {
    // Check for [*] (start/end state)
    if case .bracketOpen = current.kind {
      advance() // consume [
      if case .asterisk = current.kind {
        advance() // consume *
        if case .bracketClose = current.kind {
          advance() // consume ]
          return "[*]"
        }
      }
      // Malformed — not [*]
      return nil
    }

    return consumeIdentifierText()
  }

  /// Skips `:::name` after a state, with a warning. Style classes are not supported.
  mutating func skipStyleClass() {
    let colons = tokens[position...].prefix(3)
    guard colons.count == 3, colons.allSatisfy({ $0.kind == .colon }) else { return }
    let first = position
    position += 3
    _ = consumeIdentifierText()
    diagnostics.warnUnrecognized(tokens[first..<position])
  }

  mutating func consumeRestOfLine() -> String {
    var text = ""
    while !isAtEnd {
      if current.kind == .newline || current.kind == .semicolon { break }
      text += current.lexeme
      advance()
    }
    return text.trimmingCharacters(in: .whitespaces)
  }

  mutating func ensureState(_ id: String, states: inout [StateDefinition], range: SourceRange) {
    // For [*], we don't add a separate state node
    if id == "[*]" { return }

    if !states.contains(where: { $0.id == id }) {
      let stateNode = StateDefinition(
        id: id,
        description: nil,
        type: .simple,
        range: range
      )
      states.append(stateNode)
    }
  }

  func unquoteString(_ str: String) -> String {
    var result = str
    if result.hasPrefix("\"") { result = String(result.dropFirst()) }
    if result.hasSuffix("\"") { result = String(result.dropLast()) }
    return result
  }
}
