import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into a `SequenceDiagram` AST.
///
/// The parser expects tokens produced by `MermaidLexer` for a `sequenceDiagram`.
/// It recognises participant/actor declarations, messages with all arrow types,
/// control flow blocks (alt/else, opt, loop, par/and, critical/option, break, rect),
/// notes, and activation/deactivation shorthand.
public struct SequenceParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into a `SequenceDiagram`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic ranges).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (SequenceDiagram?, DiagnosticCollection) {
    var state = SequenceParserState(tokens: tokens, source: source)
    let diagram = state.parseDiagram()
    return (diagram, state.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct SequenceParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()
  let stack = StackLimit()

  /// Participants in order of first appearance.
  var participantMap: [String: SequenceParticipant] = [:]
  var participantOrder: [String] = []
  /// The participants that have a `participant` or `actor` statement, not just a first use.
  var declaredParticipants: Set<String> = []

  /// Notes collected during parsing.
  var notes: [SequenceNote] = []

  /// Activation spans collected during parsing.
  var activationSpans: [ActivationSpan] = []

  /// Title from a `title` statement.
  var title: String?

  /// Whether `autonumber` is enabled.
  var autonumber: Bool = false

  var accessibilityTitle: String?
  var accessibilityDescription: String?

  init(tokens: [MermaidToken], source: String) {
    self.tokens = tokens.endingWithEOF
    self.source = source
  }

  // MARK: - Token navigation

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

  // MARK: - Top-level

  mutating func parseDiagram() -> SequenceDiagram? {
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

    // Expect sequenceDiagram keyword
    guard case .kwSequenceDiagram = current.kind else {
      diagnostics.append(.error(
        "Expected 'sequenceDiagram' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance()
    skipUnrecognized()
    skipTriviaAndNewlines()

    // Parse body
    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []

    parseBody(messages: &messages, blocks: &blocks, terminator: nil)

    let participants = participantOrder.compactMap { participantMap[$0] }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return SequenceDiagram(
      participants: participants,
      messages: messages,
      blocks: blocks,
      notes: notes,
      activationSpans: activationSpans,
      title: title,
      autonumber: autonumber,
      range: diagramRange,
      accessibilityTitle: accessibilityTitle,
      accessibilityDescription: accessibilityDescription
    )
  }

  // MARK: - Body parsing

  mutating func parseBody(
    messages: inout [SequenceMessage],
    blocks: inout [SequenceBlock],
    terminator: BlockTerminator?
  ) {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Check for block terminators
      if let term = terminator {
        if shouldTerminate(term) {
          break
        }
      }

      // Parse the next statement
      if !parseStatement(messages: &messages, blocks: &blocks, terminator: terminator) {
        skipUnrecognized()
      }
    }
  }

  mutating func parseStatement(
    messages: inout [SequenceMessage],
    blocks: inout [SequenceBlock],
    terminator: BlockTerminator?
  ) -> Bool {
    if Self.opensBlock(current.kind), stack.isReached {
      position = tokens.skipOverlyDeepBlock(
        at: position, opens: Self.opensBlock, closes: { $0 == .kwEnd }, diagnostics: &diagnostics
      )
      return true
    }

    switch current.kind {
      // Participant/Actor declarations
    case .kwParticipant, .kwActor:
      parseParticipantDeclaration()
      return true

      // Note
    case .kwNote:
      parseNote()
      return true

      // Activate/Deactivate
    case .kwActivate, .kwDeactivate:
      parseActivateDeactivate()
      return true

      // Autonumber
    case .kwAutonumber:
      parseAutonumber()
      return true

      // Title
    case .kwTitle:
      parseTitle()
      return true

    case .kwAccTitle, .kwAccDescr:
      return parseAccessibilityStatement()

      // Control flow blocks
    case .kwLoop:
      if let block = parseControlFlowBlock(kind: .loop) {
        blocks.append(block)
      }
      return true

    case .kwAlt:
      if let block = parseAltBlock() {
        blocks.append(block)
      }
      return true

    case .kwOpt:
      if let block = parseControlFlowBlock(kind: .opt) {
        blocks.append(block)
      }
      return true

    case .kwPar:
      if let block = parseParBlock() {
        blocks.append(block)
      }
      return true

    case .kwCritical:
      if let block = parseCriticalBlock() {
        blocks.append(block)
      }
      return true

    case .kwBreak:
      if let block = parseControlFlowBlock(kind: .break) {
        blocks.append(block)
      }
      return true

    case .kwRect:
      if let block = parseRectBlock() {
        blocks.append(block)
      }
      return true

      // End keyword (handled by caller)
    case .kwEnd:
      return false

      // Else/And/Option (handled by alt/par/critical parsers)
    case .kwElse, .kwAnd, .kwOption:
      return false

      // Identifier — could be a message or a title statement
    case .identifier(let ident):
      // Handle "title" as a statement (lexer emits it as identifier in sequence mode)
      if ident == "title" {
        parseTitle()
        return true
      }
      if let msg = tryParseMessage() {
        messages.append(msg)
        return true
      }
      skipUnrecognized()
      return true

    default:
      return false
    }
  }

  // MARK: - Participant declarations

  mutating func parseParticipantDeclaration() {
    let pType: ParticipantType = current.kind == .kwActor ? .actor : .participant
    let start = position
    let startRange = current.range
    advance() // consume participant/actor
    skipTrivia()

    guard case .identifier(let name) = current.kind else {
      position = start
      skipUnrecognized()
      return
    }
    advance()
    skipTrivia()

    var alias: String?

    // Check for "as Alias"
    if case .kwAs = current.kind {
      advance()
      skipTrivia()
      alias = collectToEndOfLine()
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    let participant = SequenceParticipant(
      name: name,
      alias: alias,
      participantType: pType,
      range: range
    )

    if declaredParticipants.insert(name).inserted {
      // It may have been used already. Then it keeps its place.
      if participantMap.updateValue(participant, forKey: name) == nil { participantOrder.append(name) }
    } else {
      diagnostics.append(.warning(
        "Participant '\(name)' is declared already; this declaration is left out of the diagram",
        at: range,
        code: MermaidDiagnosticCode.duplicateParticipant.rawValue
      ))
    }
    skipUnrecognized()
  }

  // MARK: - Note parsing

  mutating func parseNote() {
    let start = position
    let startRange = current.range
    advance() // consume 'Note'
    skipTrivia()

    // Determine position: "right of", "left of", or "over"
    // The lexer emits these as identifiers in sequence mode.
    let notePosition: NotePosition
    if case .identifier(let word) = current.kind {
      switch word {
      case "right":
        advance()
        skipTrivia()
        // Consume "of" if present
        if case .identifier(let of) = current.kind, of == "of" {
          advance()
          skipTrivia()
        }
        notePosition = .rightOf
      case "left":
        advance()
        skipTrivia()
        // Consume "of" if present
        if case .identifier(let of) = current.kind, of == "of" {
          advance()
          skipTrivia()
        }
        notePosition = .leftOf
      case "over":
        advance()
        skipTrivia()
        notePosition = .over
      default:
        position = start
        skipUnrecognized()
        return
      }
    } else {
      position = start
      skipUnrecognized()
      return
    }

    // Parse participant name(s)
    var participantNames: [String] = []
    if case .identifier(let name) = current.kind {
      participantNames.append(name)
      ensureParticipant(name, at: current.range)
      advance()
      skipTrivia()

      // For "over", there may be comma-separated participants
      if notePosition == .over {
        while case .comma = current.kind {
          advance() // consume comma
          skipTrivia()
          if case .identifier(let nextName) = current.kind {
            participantNames.append(nextName)
            ensureParticipant(nextName, at: current.range)
            advance()
            skipTrivia()
          }
        }
      }
    }

    // Parse note text after colon
    var text = ""
    if case .colon = current.kind {
      advance()
      // Skip leading whitespace only
      if case .whitespace = current.kind {
        advance()
      }
      text = collectToEndOfLine()
    }

    let endPos = self.position > 0 ? tokens[self.position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    let note = SequenceNote(
      position: notePosition,
      participants: participantNames,
      text: text,
      range: range
    )
    notes.append(note)
  }

  // MARK: - Autonumber parsing

  mutating func parseAutonumber() {
    advance() // consume 'autonumber'
    autonumber = true
    skipUnrecognized()
  }

  // MARK: - Title parsing

  /// `accTitle: …`, `accDescr: …` or `accDescr { … }`
  mutating func parseAccessibilityStatement() -> Bool {
    guard let (text, end) = tokens[position...].accessibilityStatement(&diagnostics) else { return false }
    if current.kind == .kwAccTitle { accessibilityTitle = text } else { accessibilityDescription = text }
    position = end
    return true
  }

  mutating func parseTitle() {
    advance() // consume 'title'
    skipTrivia()
    title = collectToEndOfLine()
  }

  // MARK: - Message parsing

  mutating func tryParseMessage() -> SequenceMessage? {
    // Save position for backtracking
    let savedPos = position

    guard case .identifier(let fromName) = current.kind else { return nil }
    let startRange = current.range
    advance()
    skipTrivia()

    // Try to find an arrow
    guard let arrowType = tryParseArrowType() else {
      position = savedPos
      return nil
    }

    skipTrivia()

    // Check for activation/deactivation shorthand: + or -
    var activateTarget = false
    var deactivateSource = false
    if case .plus = current.kind {
      activateTarget = true
      advance()
      skipTrivia()
    } else if case .minus = current.kind {
      deactivateSource = true
      advance()
      skipTrivia()
    }

    // Parse target participant
    guard case .identifier(let toName) = current.kind else {
      position = savedPos
      return nil
    }
    advance()
    skipTrivia()

    // Parse message text after colon
    var text = ""
    if case .colon = current.kind {
      advance()
      // Skip leading whitespace only
      if case .whitespace = current.kind {
        advance()
      }
      text = collectToEndOfLine()
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    // Ensure participants are registered
    ensureParticipant(fromName, at: startRange)
    ensureParticipant(toName, at: range)

    return SequenceMessage(
      from: fromName,
      to: toName,
      text: text,
      arrowType: arrowType,
      activateTarget: activateTarget,
      deactivateSource: deactivateSource,
      range: range
    )
  }

  // MARK: - Arrow type parsing

  mutating func tryParseArrowType() -> SequenceArrowType? {
    switch current.kind {
    case .seqArrowSolid:
      advance()
      return .solid
    case .seqArrowDotted:
      advance()
      return .dotted
    case .seqArrowSolidFilled:
      advance()
      return .solidArrow
    case .seqArrowDottedFilled:
      advance()
      return .dottedArrow
    case .seqArrowSolidCross:
      advance()
      return .solidCross
    case .seqArrowDottedCross:
      advance()
      return .dottedCross
    case .seqArrowSolidAsync:
      advance()
      return .solidOpen
    case .seqArrowDottedAsync:
      advance()
      return .dottedOpen
    default:
      return nil
    }
  }

  // MARK: - Activate / Deactivate

  mutating func parseActivateDeactivate() {
    let start = position
    let startRange = current.range
    let isActivate = current.kind == .kwActivate
    advance() // consume activate/deactivate
    skipTrivia()
    // consume participant name
    if case .identifier(let name) = current.kind {
      let endPos = current.range.end
      let range = SourceRange(start: startRange.start, end: endPos)
      let span = ActivationSpan(participant: name, range: range)
      activationSpans.append(span)
      ensureParticipant(name, at: range)
      _ = isActivate
      advance()
    } else {
      position = start
    }
    skipUnrecognized()
  }

  // MARK: - Control flow blocks

  static func opensBlock(_ kind: MermaidTokenKind) -> Bool {
    switch kind {
    case .kwLoop, .kwAlt, .kwOpt, .kwPar, .kwCritical, .kwBreak, .kwRect: return true
    default: return false
    }
  }

  mutating func parseControlFlowBlock(kind: SequenceBlockKind) -> SequenceBlock? {
    let startRange = current.range
    advance() // consume keyword
    skipTrivia()

    // Parse label (rest of line)
    let label = collectToEndOfLine()
    skipTriviaAndNewlines()

    // Parse body
    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []

    parseBody(messages: &messages, blocks: &blocks, terminator: .end)

    // Expect end
    if case .kwEnd = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed '\(kind.rawValue)' block started at line \(startRange.start.line + 1)",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    return SequenceBlock(
      kind: kind,
      label: label.isEmpty ? nil : label,
      messages: messages,
      blocks: blocks.isEmpty ? nil : blocks,
      alternatives: nil,
      range: range
    )
  }

  mutating func parseAltBlock() -> SequenceBlock? {
    let startRange = current.range
    advance() // consume 'alt'
    skipTrivia()

    let label = collectToEndOfLine()
    skipTriviaAndNewlines()

    // Parse main branch
    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []

    parseBody(messages: &messages, blocks: &blocks, terminator: .altElse)

    var alternatives: [SequenceBlock] = []

    // Parse else branches
    while case .kwElse = current.kind {
      let elseStart = current.range
      advance()
      skipTrivia()
      let elseLabel = collectToEndOfLine()
      skipTriviaAndNewlines()

      var elseMsgs: [SequenceMessage] = []
      var elseBlocks: [SequenceBlock] = []
      parseBody(messages: &elseMsgs, blocks: &elseBlocks, terminator: .altElse)

      let elseEnd = position > 0 ? tokens[position - 1].range.end : elseStart.end
      let elseBlock = SequenceBlock(
        kind: .alt,
        label: elseLabel.isEmpty ? nil : elseLabel,
        messages: elseMsgs,
        blocks: elseBlocks.isEmpty ? nil : elseBlocks,
        alternatives: nil,
        range: SourceRange(start: elseStart.start, end: elseEnd)
      )
      alternatives.append(elseBlock)
    }

    // Expect end
    if case .kwEnd = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed 'alt' block started at line \(startRange.start.line + 1)",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    return SequenceBlock(
      kind: .alt,
      label: label.isEmpty ? nil : label,
      messages: messages,
      blocks: blocks.isEmpty ? nil : blocks,
      alternatives: alternatives.isEmpty ? nil : alternatives,
      range: range
    )
  }

  mutating func parseParBlock() -> SequenceBlock? {
    let startRange = current.range
    advance() // consume 'par'
    skipTrivia()

    let label = collectToEndOfLine()
    skipTriviaAndNewlines()

    // Parse main branch
    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []
    parseBody(messages: &messages, blocks: &blocks, terminator: .parAnd)

    var alternatives: [SequenceBlock] = []

    // Parse and branches
    while case .kwAnd = current.kind {
      let andStart = current.range
      advance()
      skipTrivia()
      let andLabel = collectToEndOfLine()
      skipTriviaAndNewlines()

      var andMsgs: [SequenceMessage] = []
      var andBlocks: [SequenceBlock] = []
      parseBody(messages: &andMsgs, blocks: &andBlocks, terminator: .parAnd)

      let andEnd = position > 0 ? tokens[position - 1].range.end : andStart.end
      let andBlock = SequenceBlock(
        kind: .par,
        label: andLabel.isEmpty ? nil : andLabel,
        messages: andMsgs,
        blocks: andBlocks.isEmpty ? nil : andBlocks,
        alternatives: nil,
        range: SourceRange(start: andStart.start, end: andEnd)
      )
      alternatives.append(andBlock)
    }

    // Expect end
    if case .kwEnd = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed 'par' block started at line \(startRange.start.line + 1)",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    return SequenceBlock(
      kind: .par,
      label: label.isEmpty ? nil : label,
      messages: messages,
      blocks: blocks.isEmpty ? nil : blocks,
      alternatives: alternatives.isEmpty ? nil : alternatives,
      range: range
    )
  }

  mutating func parseCriticalBlock() -> SequenceBlock? {
    let startRange = current.range
    advance() // consume 'critical'
    skipTrivia()

    let label = collectToEndOfLine()
    skipTriviaAndNewlines()

    // Parse main branch
    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []
    parseBody(messages: &messages, blocks: &blocks, terminator: .criticalOption)

    var alternatives: [SequenceBlock] = []

    // Parse option branches
    while case .kwOption = current.kind {
      let optStart = current.range
      advance()
      skipTrivia()
      let optLabel = collectToEndOfLine()
      skipTriviaAndNewlines()

      var optMsgs: [SequenceMessage] = []
      var optBlocks: [SequenceBlock] = []
      parseBody(messages: &optMsgs, blocks: &optBlocks, terminator: .criticalOption)

      let optEnd = position > 0 ? tokens[position - 1].range.end : optStart.end
      let optBlock = SequenceBlock(
        kind: .critical,
        label: optLabel.isEmpty ? nil : optLabel,
        messages: optMsgs,
        blocks: optBlocks.isEmpty ? nil : optBlocks,
        alternatives: nil,
        range: SourceRange(start: optStart.start, end: optEnd)
      )
      alternatives.append(optBlock)
    }

    // Expect end
    if case .kwEnd = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed 'critical' block started at line \(startRange.start.line + 1)",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    return SequenceBlock(
      kind: .critical,
      label: label.isEmpty ? nil : label,
      messages: messages,
      blocks: blocks.isEmpty ? nil : blocks,
      alternatives: alternatives.isEmpty ? nil : alternatives,
      range: range
    )
  }

  mutating func parseRectBlock() -> SequenceBlock? {
    let startRange = current.range
    advance() // consume 'rect'
    skipTrivia()

    let label = collectToEndOfLine()
    skipTriviaAndNewlines()

    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []
    parseBody(messages: &messages, blocks: &blocks, terminator: .end)

    if case .kwEnd = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed 'rect' block started at line \(startRange.start.line + 1)",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startRange.end
    let range = SourceRange(start: startRange.start, end: endPos)

    return SequenceBlock(
      kind: .rect,
      label: label.isEmpty ? nil : label,
      messages: messages,
      blocks: blocks.isEmpty ? nil : blocks,
      alternatives: nil,
      range: range
    )
  }

  // MARK: - Block terminator

  enum BlockTerminator {
    case end
    case altElse
    case parAnd
    case criticalOption
  }

  func shouldTerminate(_ terminator: BlockTerminator) -> Bool {
    switch terminator {
    case .end:
      return current.kind == .kwEnd
    case .altElse:
      return current.kind == .kwEnd || current.kind == .kwElse
    case .parAnd:
      return current.kind == .kwEnd || current.kind == .kwAnd
    case .criticalOption:
      return current.kind == .kwEnd || current.kind == .kwOption
    }
  }

  // MARK: - Participant helpers

  mutating func ensureParticipant(_ name: String, at range: SourceRange) {
    if participantMap[name] == nil {
      participantMap[name] = SequenceParticipant(name: name, alias: nil, participantType: .participant, range: range)
      participantOrder.append(name)
    }
  }

  // MARK: - Text helpers

  mutating func collectToEndOfLine() -> String {
    var parts: [String] = []
    while !isAtEnd {
      switch current.kind {
      case .newline, .semicolon, .eof:
        let result = parts.joined().trimmingCharacters(in: .whitespaces)
        return result
      default:
        parts.append(current.lexeme)
        advance()
      }
    }
    return parts.joined().trimmingCharacters(in: .whitespaces)
  }

  mutating func skipToEndOfLine() {
    while !isAtEnd {
      switch current.kind {
      case .newline, .semicolon, .eof:
        return
      default:
        advance()
      }
    }
  }

  /// Skips the rest of the statement, and warns if that leaves something out.
  mutating func skipUnrecognized() {
    let first = position
    skipToEndOfLine()
    diagnostics.warnUnrecognized(tokens[first..<position])
  }
}
