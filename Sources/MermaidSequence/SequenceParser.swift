import Foundation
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

  /// The `autonumber` statements collected during parsing.
  var autonumbers: [MermaidAutonumber] = []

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
      autonumbers: autonumbers,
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
    if isMessage {
      guard let message = parseMessage() else { return false }
      messages.append(message)
      return true
    }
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

      // `create participant …`: the declaration counts, but not the time.
    case .kwCreate:
      guard let next = tokens[position...].dropFirst().first(where: \.isContent), next.kind == .kwParticipant || next.kind == .kwActor else { return false }
      diagnostics.warnUnrecognized(tokens[position...position])
      advance()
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

      // The participants of a `box` count, but not the box around them.
    case .kwBox:
      let start = current.range
      skipUnrecognized()
      parseBody(messages: &messages, blocks: &blocks, terminator: .end)
      expectEnd(of: "box", from: start)
      return true

      // End keyword (handled by caller)
    case .kwEnd:
      return false

      // Else/And/Option (handled by alt/par/critical parsers)
    case .kwElse, .kwAnd, .kwOption:
      return false

    default:
      guard let unknownArrow, let message = parseMessage(arrow: unknownArrow) else { return false }
      messages.append(message)
      return true
    }
  }

  // MARK: - Participant declarations

  mutating func parseParticipantDeclaration() {
    let pType: ParticipantType = current.kind == .kwActor ? .actor : .participant
    let start = position
    let startRange = current.range
    advance() // consume participant/actor
    skipTrivia()

    guard let name = parseName(endsAtAlias: true)?.text else {
      position = start
      skipUnrecognized()
      return
    }
    // Settings can stand here.
    let first = position
    while !isAtEnd, ![.newline, .semicolon, .kwAs].contains(current.kind) { advance() }
    diagnostics.warnUnrecognized(tokens[first..<position])

    var alias: String?

    // Check for "as Alias"
    if case .kwAs = current.kind {
      advance()
      skipTrivia()
      alias = parseText()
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
      switch word.lowercased() {
      case "right", "left":
        advance()
        skipTrivia()
        // Consume "of" if present
        if case .identifier(let of) = current.kind, of.lowercased() == "of" { advance() }
        notePosition = word.lowercased() == "right" ? .rightOf : .leftOf
      case "over":
        advance()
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
    while let name = parseName() {
      participantNames.append(name.text)
      ensureParticipant(name.text, at: name.range)
      // For "over", there may be comma-separated participants
      guard notePosition == .over, case .comma = current.kind else { break }
      advance()
    }

    // Parse note text after colon
    var text = ""
    if case .colon = current.kind {
      advance()
      // Skip leading whitespace only
      if case .whitespace = current.kind {
        advance()
      }
      text = parseText()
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

  /// `autonumber`, `autonumber off`, or `autonumber 10 5` with the next number and the step
  mutating func parseAutonumber() {
    let start = position
    advance() // consume 'autonumber'
    skipTrivia()
    var isEnabled = true, numbers: [Int] = []
    if case .identifier(let word) = current.kind, word.lowercased() == "off" {
      isEnabled = false
      advance()
    }
    while numbers.count < 2, case .integerLiteral(let digits) = current.kind, let number = Int(digits) {
      numbers.append(number)
      advance()
      skipTrivia()
    }
    autonumbers.append(MermaidAutonumber(
      isEnabled: isEnabled, start: numbers.first, step: numbers.dropFirst().first, range: tokens.range(from: start, to: position)
    ))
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

  /// `title …`, or `title: …` in older texts
  mutating func parseTitle() {
    advance() // consume 'title'
    if case .colon = current.kind { advance() }
    title = collectToEndOfLine()
  }

  // MARK: - Message parsing

  /// Whether the statement is a message: an arrow stands in it before a colon. A keyword with a text behind it, such as
  /// `loop`, is a name only if the arrow follows at once. The alias of a participant is a text as well.
  var isMessage: Bool {
    let takesText = Self.takesText(current), isDeclaration = [.kwParticipant, .kwActor, .kwCreate].contains(current.kind)
    var place = position
    while place < tokens.count {
      switch tokens[place].kind {
      case .whitespace: break
      case .newline, .semicolon, .colon: return false
      case .kwAs where isDeclaration: return false
      case let kind where Self.arrow(kind) != nil: return place > position
      default: if takesText, place > position { return false }
      }
      place += 1
    }
    return false
  }

  static func takesText(_ token: MermaidToken) -> Bool {
    switch token.kind {
    case .kwLoop, .kwAlt, .kwElse, .kwOpt, .kwPar, .kwAnd, .kwCritical, .kwOption, .kwBreak, .kwRect, .kwBox, .kwTitle, .kwAccDescr:
      return true
    default:
      return false
    }
  }

  /// Whether a token has only these signs.
  static func consists(_ token: MermaidToken, of signs: String) -> Bool {
    !token.lexeme.isEmpty && token.lexeme.allSatisfy(signs.contains)
  }

  /// The place of the arrow that begins here. The signs beside an arrow that no name can have there in Mermaid belong to it:
  /// `->>>`, `--->`.
  var arrow: Range<Int>? {
    var end = position
    while Self.consists(tokens[end], of: "-<") { end += 1 }
    guard Self.arrow(tokens[end].kind) != nil else { return nil }
    end += 1
    while Self.consists(tokens[end], of: ">") { end += 1 }
    return position..<end
  }

  /// The place of signs that look like an arrow and are none in Mermaid, in a statement with a text: `A=>B: text`.
  var unknownArrow: Range<Int>? {
    var place = position, arrow: Range<Int>?
    while place < tokens.count {
      let start = place
      switch tokens[place].kind {
      case .newline, .semicolon: return nil
      case .colon: return arrow
      default: while Self.consists(tokens[place], of: "-=~.|<>") { place += 1 }
      }
      let signs = tokens[start..<place].map(\.lexeme).joined()
      if arrow == nil, signs.count > 1, signs.hasPrefix("<") || signs.hasSuffix(">") { arrow = start..<place }
      place = max(place, start + 1)
    }
    return nil
  }

  static func arrow(_ kind: MermaidTokenKind) -> SequenceArrowType? {
    switch kind {
    case .seqArrowSolid: return .solid
    case .seqArrowDotted: return .dotted
    case .seqArrowSolidFilled: return .solidArrow
    case .seqArrowDottedFilled: return .dottedArrow
    case .seqArrowSolidCross: return .solidCross
    case .seqArrowDottedCross: return .dottedCross
    case .seqArrowSolidAsync: return .solidOpen
    case .seqArrowDottedAsync: return .dottedOpen
    case .seqArrowBidiSolid: return .solidBidirectional
    case .seqArrowBidiDotted: return .dottedBidirectional
    default: return nil
    }
  }

  /// `Alice->>+Bob: text`. Nil if a name is missing. An arrow that Mermaid does not have counts as `->`.
  ///
  /// - Parameter unknownArrow: The place of the arrow, if it has no known one in it.
  mutating func parseMessage(arrow unknownArrow: Range<Int>? = nil) -> SequenceMessage? {
    let start = position
    guard let from = parseName(endsAt: unknownArrow?.lowerBound) else { return nil }
    var marks = [skipCentralMark()]
    guard let arrow = unknownArrow ?? arrow, arrow.lowerBound == position else {
      position = start
      return nil
    }
    let arrowType = arrow.count == 1 ? Self.arrow(tokens[arrow.lowerBound].kind) : nil
    position = arrow.upperBound
    marks.append(skipCentralMark())
    let sign = current.kind
    if sign == .plus || sign == .minus { advance() }
    guard let to = parseName() else {
      position = start
      return nil
    }

    var text = "", end = to.range.end
    if case .colon = current.kind {
      advance()
      text = parseText()
      end = tokens[position - 1].range.end
    }
    for mark in marks { diagnostics.warnUnrecognized(mark) }
    if arrowType == nil {
      diagnostics.append(.error(
        "Unrecognized arrow '\(tokens[arrow].map(\.lexeme).joined())', '->' is used instead",
        at: SourceRange(start: tokens[arrow.lowerBound].range.start, end: tokens[arrow.upperBound - 1].range.end),
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    }
    ensureParticipant(from.text, at: from.range)
    ensureParticipant(to.text, at: to.range)
    return SequenceMessage(
      from: from.text, to: to.text, text: text, arrowType: arrowType ?? .solid, activateTarget: sign == .plus, deactivateSource: sign == .minus,
      range: SourceRange(start: from.range.start, end: end)
    )
  }

  // MARK: - Activate / Deactivate

  mutating func parseActivateDeactivate() {
    let start = position, keyword = advance()
    if let name = parseName() {
      let range = SourceRange(start: keyword.range.start, end: name.range.end)
      activationSpans.append(ActivationSpan(participant: name.text, isStart: keyword.kind == .kwActivate, range: range))
      ensureParticipant(name.text, at: name.range)
    } else {
      position = start
    }
    skipUnrecognized()
  }

  // MARK: - Control flow blocks

  static func opensBlock(_ kind: MermaidTokenKind) -> Bool {
    switch kind {
    case .kwLoop, .kwAlt, .kwOpt, .kwPar, .kwCritical, .kwBreak, .kwRect, .kwBox: return true
    default: return false
    }
  }

  mutating func expectEnd(of name: String, from start: SourceRange) {
    if case .kwEnd = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed '\(name)' block started at line \(start.start.line + 1)",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }
  }

  mutating func parseControlFlowBlock(kind: SequenceBlockKind) -> SequenceBlock? {
    let startRange = current.range
    advance() // consume keyword
    skipTrivia()

    // Parse label (rest of line)
    let label = parseText()
    skipTriviaAndNewlines()

    // Parse body
    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []

    parseBody(messages: &messages, blocks: &blocks, terminator: .end)

    expectEnd(of: kind.rawValue, from: startRange)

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

    let label = parseText()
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
      let elseLabel = parseText()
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

    expectEnd(of: "alt", from: startRange)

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

    let label = parseText()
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
      let andLabel = parseText()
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

    expectEnd(of: "par", from: startRange)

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

    let label = parseText()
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
      let optLabel = parseText()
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

    expectEnd(of: "critical", from: startRange)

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

    let label = parseText()
    skipTriviaAndNewlines()

    var messages: [SequenceMessage] = []
    var blocks: [SequenceBlock] = []
    parseBody(messages: &messages, blocks: &blocks, terminator: .end)

    expectEnd(of: "rect", from: startRange)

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
    if isMessage { return false }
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

  /// The name of a participant: everything up to an arrow, a colon, a comma or the end of the statement, as in Mermaid. So
  /// it can have blanks and signs. Quotes around it are no part of it.
  /// - Parameters:
  ///   - endsAtAlias: whether an `as` ends it too
  ///   - arrow: the place of an arrow that Mermaid does not have, and that ends it too
  mutating func parseName(endsAtAlias: Bool = false, endsAt arrow: Int? = nil) -> (text: String, range: SourceRange)? {
    skipTrivia()
    let first = position
    var end = first
    search: while !isAtEnd, !beginsSettings, position != arrow {
      switch current.kind {
      case .newline, .semicolon, .colon, .comma, .lineComment: break search
      case .kwAs where endsAtAlias && end > first: break search
      case let kind where Self.arrow(kind) != nil:
        while position > first, Self.consists(tokens[position - 1], of: "-<") { position -= 1 } // `--->`, `<->`
        end = min(end, position)
        while end > first, case .whitespace = tokens[end - 1].kind { end -= 1 }
        break search
      case .parenOpen where isCentralMark(behindNameAt: first): break search
      case .whitespace: advance()
      default:
        advance()
        end = position
      }
    }
    let parts = tokens[first..<end]
    guard let start = parts.first?.range.start, let last = parts.last else { return nil }
    var text = parts.map(\.lexeme).joined()
    if parts.count == 1, case .stringLiteral = last.kind { text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
    return (text, SourceRange(start: start, end: last.range.end))
  }

  /// Whether `()` stands here, between the name that begins at `first` and an arrow: `Alice()->>Bob`. With it, Mermaid draws
  /// the end of the line on the lifeline itself. A participant can have the name `Alice()` too.
  func isCentralMark(behindNameAt first: Int) -> Bool {
    guard peek(ahead: 1)?.kind == .parenClose else { return false }
    let next = tokens[(position + 2)...].first { if case .whitespace = $0.kind { false } else { true } }
    guard let next, Self.arrow(next.kind) != nil else { return false }
    return participantMap[tokens[first...(position + 1)].map(\.lexeme).joined()] == nil
  }

  /// Skips `()` beside an arrow. It is not supported.
  mutating func skipCentralMark() -> ArraySlice<MermaidToken> {
    skipTrivia()
    let first = position
    if current.kind == .parenOpen, peek(ahead: 1)?.kind == .parenClose { position += 2 }
    let mark = tokens[first..<position]
    skipTrivia()
    return mark
  }

  /// Whether the settings of a participant begin here, such as `@{ "type": "database" }`.
  var beginsSettings: Bool {
    var rest = tokens[position...]
    let hasSign = rest.first?.kind == .at
    if hasSign { rest = rest.dropFirst() }
    guard rest.first?.kind == .braceOpen else { return false }
    if hasSign { return true }
    if case .stringLiteral? = rest.dropFirst().first(where: \.isContent)?.kind { return true }
    return false
  }

  mutating func ensureParticipant(_ name: String, at range: SourceRange) {
    if participantMap[name] == nil {
      participantMap[name] = SequenceParticipant(name: name, alias: nil, participantType: .participant, range: range)
      participantOrder.append(name)
    }
  }

  // MARK: - Text helpers

  /// The text up to the end of the statement. A `wrap:` or `nowrap:` in front of it says how Mermaid breaks it into lines, and
  /// is no part of it.
  mutating func parseText() -> String {
    let text = collectToEndOfLine()
    for prefix in ["wrap:", "nowrap:", ":wrap:", ":nowrap:"] where text.hasPrefix(prefix) {
      return text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }
    return text
  }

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
