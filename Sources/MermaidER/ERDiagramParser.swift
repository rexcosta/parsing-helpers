import Foundation
import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into an `ERDiagram` AST.
///
/// The parser expects tokens produced by `MermaidLexer` in `erDiagram` mode.
/// It recognises entity definitions with attributes (including PK/FK/UK key
/// constraints), relationships with cardinality markers and identifying/
/// non-identifying lines, and produces structured diagnostics for invalid input.
///
/// Both symbol-based cardinality (`||--o{`) and text-alias cardinality
/// (`one or more to zero or one`) are supported.
public struct ERDiagramParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into an `ERDiagram`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic messages).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (ERDiagram?, DiagnosticCollection) {
    var state = ERParserState(tokens: tokens, source: source)
    let diagram = state.parseDiagram()
    return (diagram, state.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct ERParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()

  /// What the text has said about each entity so far, and the names in the order of their first use.
  var entities: [String: EntityDraft] = [:]
  var entityNames: [String] = []
  var relationships: [ERRelationship] = []
  var direction: MermaidDirection?
  var accessibilityTitle: String?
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

  /// Goes past the next line break or `;`.
  mutating func skipToEndOfLine() {
    while !isAtEnd {
      let token = advance()
      if token.kind == .newline || token.kind == .semicolon { return }
    }
  }

  /// Skips the rest of the statement, and warns if that leaves something out.
  mutating func skipUnrecognized() {
    let first = position
    skipToEndOfLine()
    diagnostics.warnUnrecognized(tokens[first..<position])
  }

  /// Reports an error about everything from `start` to here, which is left out of the diagram.
  mutating func reportSkipped(from start: Int, _ message: String, code: MermaidDiagnosticCode) {
    let range = tokens[start..<position].content?.range ?? current.range
    diagnostics.append(.error(message, at: range, code: code.rawValue))
  }

  /// The source from the token at `start` to here.
  func range(from start: Int) -> SourceRange {
    SourceRange(start: tokens[start].range.start, end: tokens[max(start, position - 1)].range.end)
  }

  // MARK: - Top-level Diagram

  mutating func parseDiagram() -> ERDiagram? {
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

    // Expect erDiagram keyword
    guard case .kwErDiagram = current.kind else {
      diagnostics.append(.error(
        "Expected 'erDiagram' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance()
    skipUnrecognized()
    parseBody()

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return ERDiagram(
      direction: direction,
      entities: entityNames.compactMap { name in entities[name].map { $0.entity(id: name) } },
      relationships: relationships,
      range: diagramRange,
      accessibilityTitle: accessibilityTitle,
      accessibilityDescription: accessibilityDescription
    )
  }

  // MARK: - Body Parsing

  mutating func parseBody() {
    while true {
      skipTriviaAndNewlines()
      switch current.kind {
      case .eof:
        return
      case .braceClose:
        let start = position
        advance()
        reportSkipped(from: start, "'}' closes no entity", code: .syntaxError)
      case .kwAccTitle, .kwAccDescr:
        parseAccessibilityStatement()
      case .kwDirection:
        if !parseDirection() { parseEntityOrRelationship() }
      default:
        parseEntityOrRelationship()
      }
    }
  }

  mutating func parseAccessibilityStatement() {
    guard let (text, end) = tokens[position...].accessibilityStatement else { return skipUnrecognized() }
    if current.kind == .kwAccTitle { accessibilityTitle = text } else { accessibilityDescription = text }
    position = end
  }

  /// `direction LR`. False if no direction follows: then `direction` is the name of an entity.
  mutating func parseDirection() -> Bool {
    let start = position
    advance() // consume 'direction'
    skipTrivia()
    guard let direction = MermaidDirection(keyword: current.lexeme) else {
      position = start
      return false
    }
    self.direction = direction
    advance()
    skipUnrecognized()
    return true
  }

  // MARK: - Entities and Relationships

  /// `A`, `A["Text"]`, `A { … }`, `A ||--o{ B : text` or `A one to many B : text`
  mutating func parseEntityOrRelationship() {
    let start = position
    if current.kind.isRelationshipMark {
      return reportBrokenRelationship(from: start, "Expected entity name before cardinality")
    }
    guard let from = parseEntityReference() else { return skipUnrecognized() }

    switch current.kind {
    case .braceOpen:
      keep(from)
      parseAttributes(of: from.name, from: start)
      return declare(from.name, at: range(from: start))
    case .newline, .semicolon, .eof:
      keep(from)
      return declare(from.name, at: from.range)
    default:
      break
    }

    let isInWords = !current.kind.isRelationshipMark
    guard let fromCardinality = parseCardinality(isInWords: isInWords, isRight: false) else {
      if !isInWords { return reportBrokenRelationship(from: start, "Invalid cardinality marker") }
      position = start
      return skipUnrecognized()
    }
    guard let identification = parseIdentification(isInWords: isInWords) else {
      let line = isInWords ? "'to' or 'optionally to'" : "'--' or '..'"
      return reportBrokenRelationship(from: start, "Expected \(line) in relationship")
    }
    guard let toCardinality = parseCardinality(isInWords: isInWords, isRight: true) else {
      return reportBrokenRelationship(from: start, "Invalid cardinality marker")
    }
    guard let to = parseEntityReference() else {
      return reportBrokenRelationship(from: start, "Expected entity name after cardinality")
    }
    keep(from)
    keep(to)
    let label = parseLabel()
    if label == nil {
      diagnostics.append(.warning("Missing relationship label", at: range(from: start), code: MermaidDiagnosticCode.syntaxError.rawValue))
    }
    relationships.append(ERRelationship(
      from: from.name,
      fromCardinality: fromCardinality,
      to: to.name,
      toCardinality: toCardinality,
      identification: identification,
      label: label ?? "",
      range: range(from: start)
    ))
    skipUnrecognized()
  }

  mutating func reportBrokenRelationship(from start: Int, _ message: String) {
    skipToEndOfLine()
    reportSkipped(from: start, message, code: .syntaxError)
  }

  /// `||`, `|o`, `}o` or `}|`, on the right mirrored, or the words for it. A relationship has either marks or words.
  mutating func parseCardinality(isInWords: Bool, isRight: Bool) -> ERCardinality? {
    if isInWords { return ERCardinality.words.first { consume($0.words) }?.value }
    guard let cardinality = isRight ? current.kind.rightCardinality : current.kind.leftCardinality else { return nil }
    advance()
    skipTrivia()
    return cardinality
  }

  /// `--` or `..`, or `to` or `optionally to`.
  mutating func parseIdentification(isInWords: Bool) -> ERIdentification? {
    if isInWords { return consume("to") ? .identifying : consume("optionally to") ? .nonIdentifying : nil }
    guard let identification = current.kind.identification else { return nil }
    advance()
    skipTrivia()
    return identification
  }

  /// Goes past these words if they stand here, in upper or lower case and with any blanks between them.
  mutating func consume(_ words: String) -> Bool {
    let start = position
    for word in words.split(separator: " ") {
      guard current.lexeme.lowercased() == word else {
        position = start
        return false
      }
      advance()
      skipTrivia()
    }
    return true
  }

  /// `: text` or `: "text"` behind a relationship. Nil if there is no text.
  mutating func parseLabel() -> String? {
    guard case .colon = current.kind else { return nil }
    advance()
    skipTrivia()
    if case .stringLiteral(let text) = current.kind {
      advance()
      return unquoteString(text)
    }
    let text = consumeText { $0 == .newline || $0 == .semicolon }
    return text.isEmpty ? nil : text
  }

  // MARK: - Names

  mutating func parseEntityReference() -> EntityReference? {
    let start = position
    guard let name = consumeName() else { return nil }
    let alias = parseAlias()
    let styleClasses = consumeStyleClasses()
    let reference = EntityReference(name: name, alias: alias, styleClasses: styleClasses, range: range(from: start))
    skipTrivia()
    return reference
  }

  /// Adds the entity to the diagram, with what stands beside its name. Only for a statement that is understood.
  mutating func keep(_ reference: EntityReference) {
    if entities[reference.name] == nil { entityNames.append(reference.name) }
    let alias = entities[reference.name]?.alias ?? reference.alias
    entities[reference.name, default: EntityDraft(range: reference.range)].alias = alias
    diagnostics.warnUnrecognized(reference.styleClasses)
  }

  mutating func declare(_ name: String, at range: SourceRange) {
    guard entities[name]?.isDeclared == false else { return }
    entities[name]?.range = range
    entities[name]?.isDeclared = true
  }

  /// An entity name reaches up to a blank, a bracket, a `:` or a mark: `A`, `1`, `a-b` or `a.b`. In quotes it can be
  /// any text.
  mutating func consumeName() -> String? {
    switch current.kind {
    case .stringLiteral(let text):
      let name = unquoteString(text)
      guard !name.isEmpty else { return nil }
      advance()
      return name
    case .integerLiteral, .floatLiteral:
      break
    default:
      if !current.isWord { return nil }
    }
    var name = advance().lexeme
    while current.isPartOfName { name += advance().lexeme }
    return name
  }

  /// `["text"]` or `[text]` after a name.
  mutating func parseAlias() -> String? {
    let start = position
    skipTrivia()
    if case .bracketOpen = current.kind {
      advance()
      skipTrivia()
      var alias: String?
      if case .stringLiteral(let text) = current.kind {
        advance()
        skipTrivia()
        alias = unquoteString(text)
      } else {
        alias = consumeText { $0 == .bracketClose || $0 == .newline || $0 == .semicolon }
      }
      if case .bracketClose = current.kind {
        advance()
        return alias
      }
    }
    position = start
    return nil
  }

  /// `:::red` or `:::red,blue` after a name. Styles are not supported.
  mutating func consumeStyleClasses() -> ArraySlice<MermaidToken> {
    let start = position
    skipTrivia()
    guard (0..<3).allSatisfy({ peek(ahead: $0)?.kind == .colon }) else {
      position = start
      return []
    }
    let first = position
    position += 3
    while current.isPartOfName || current.kind == .comma { advance() }
    return tokens[first..<position]
  }

  // MARK: - Attributes

  /// The attributes between the braces. Several can stand on one line.
  mutating func parseAttributes(of name: String, from start: Int) {
    advance() // consume {
    while true {
      skipTriviaAndNewlines()
      switch current.kind {
      case .eof:
        diagnostics.append(.error(
          "Unclosed body of entity '\(name)' started at line \(tokens[start].range.start.line + 1); insert '}' to close it",
          at: tokens[start].range,
          code: MermaidDiagnosticCode.unclosedBlock.rawValue
        ))
        return
      case .braceClose:
        advance()
        return
      default:
        if let attribute = parseAttribute() { entities[name]?.attributes.append(attribute) }
      }
    }
  }

  /// `int id PK, FK "text"`. Without a type and a name the rest of the line is an error.
  mutating func parseAttribute() -> ERAttribute? {
    let start = position
    let type = consumeWord()
    skipTrivia()
    guard let type, let name = consumeWord() else {
      while !isAtEnd, ![.newline, .semicolon, .braceClose].contains(current.kind) { advance() }
      reportSkipped(from: start, "Expected the type and the name of an attribute", code: .expectedToken)
      return nil
    }
    let keys = parseKeys()
    let comment = parseComment()
    return ERAttribute(type: type, name: name, keys: keys, comment: comment, range: range(from: start))
  }

  /// A type or a name reaches up to a blank or a `,`: `string(99)`, `int[]`, `*id`. In brackets and between two `~`
  /// both belong to it: `decimal(10, 2)`, `Map~K, V~`. Nil if there is none, or if a bracket has no end on its line.
  mutating func consumeWord() -> String? {
    var word = ""
    var open = 0
    loop: while true {
      switch current.kind {
      case .eof, .newline, .braceClose:
        break loop
      case .whitespace, .lineComment, .comma, .semicolon, .stringLiteral:
        if open == 0 { break loop }
      case .parenOpen, .bracketOpen:
        open += 1
      case .tilde where peek(ahead: 1)?.lexeme.first.map { $0.isLetter || $0.isNumber } ?? false:
        open += 1
      case .parenClose, .bracketClose, .tilde:
        open = max(0, open - 1)
      default:
        break
      }
      word += advance().lexeme
    }
    return word.isEmpty || open > 0 ? nil : word
  }

  /// `PK`, `FK` and `UK` behind the name of an attribute, with a `,` between them.
  mutating func parseKeys() -> [ERKey] {
    var keys: [ERKey] = []
    var end = position
    while true {
      skipTrivia()
      guard let key = consumeWord().flatMap({ ERKey(rawValue: $0.uppercased()) }) else { break }
      keys.append(key)
      end = position
      skipTrivia()
      guard case .comma = current.kind else { break }
      advance()
    }
    position = end
    return keys
  }

  /// `"text"` at the end of an attribute.
  mutating func parseComment() -> String? {
    let start = position
    skipTrivia()
    guard case .stringLiteral(let text) = current.kind else {
      position = start
      return nil
    }
    advance()
    return unquoteString(text)
  }

  // MARK: - Helpers

  /// The text up to a token that ends it.
  mutating func consumeText(upTo isEnd: (MermaidTokenKind) -> Bool) -> String {
    var text = ""
    while !isAtEnd, !isEnd(current.kind) { text += advance().lexeme }
    return text.trimmingCharacters(in: .whitespaces)
  }

  func unquoteString(_ str: String) -> String {
    var result = str
    if result.hasPrefix("\"") { result = String(result.dropFirst()) }
    if result.hasSuffix("\"") { result = String(result.dropLast()) }
    return result
  }
}

// MARK: - Drafts

/// An entity as a statement names it: `A`, `A["alias"]` or `A:::red`.
private struct EntityReference {
  let name: String
  let alias: String?
  let styleClasses: ArraySlice<MermaidToken>
  let range: SourceRange
}

/// What the text has said about an entity so far.
private struct EntityDraft {
  var alias: String?
  var attributes: [ERAttribute] = []
  /// The statement that declares the entity, or else its first use.
  var range: SourceRange
  var isDeclared = false

  init(range: SourceRange) {
    self.range = range
  }

  func entity(id: String) -> EREntity {
    EREntity(id: id, alias: alias, attributes: attributes, range: range)
  }
}

// MARK: - Marks and Words

private extension MermaidTokenKind {
  /// The cardinality of a mark in front of the line.
  var leftCardinality: ERCardinality? {
    switch self {
    case .erCardExactlyOne: .exactlyOne
    case .erCardZeroOrOneLeft: .zeroOrOne
    case .erCardOneOrMoreLeft: .oneOrMore
    case .erCardZeroOrMoreLeft: .zeroOrMore
    default: nil
    }
  }

  /// The cardinality of a mark behind the line.
  var rightCardinality: ERCardinality? {
    switch self {
    case .erCardExactlyOne: .exactlyOne
    case .erCardZeroOrOneRight: .zeroOrOne
    case .erCardOneOrMoreRight: .oneOrMore
    case .erCardZeroOrMoreRight: .zeroOrMore
    default: nil
    }
  }

  var identification: ERIdentification? {
    switch self {
    case .erIdentifying: .identifying
    case .erNonIdentifying: .nonIdentifying
    default: nil
    }
  }

  /// Whether this is a part of `||--o{` and its variants.
  var isRelationshipMark: Bool {
    leftCardinality != nil || identification != nil || rightCardinality != nil
  }
}

private extension ERCardinality {
  /// The words for each cardinality. One that starts like another comes before it.
  static let words: [(words: String, value: ERCardinality)] = [
    ("one or more", .oneOrMore), ("one or many", .oneOrMore), ("many ( 1 )", .oneOrMore), ("1 +", .oneOrMore),
    ("zero or more", .zeroOrMore), ("zero or many", .zeroOrMore), ("many ( 0 )", .zeroOrMore), ("0 +", .zeroOrMore),
    ("one or zero", .zeroOrOne), ("zero or one", .zeroOrOne), ("only one", .exactlyOne),
    ("many", .zeroOrMore), ("one", .exactlyOne), ("1", .exactlyOne),
  ]
}
