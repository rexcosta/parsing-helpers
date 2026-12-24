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

  /// Entities keyed by id for deduplication and auto-creation.
  var entityMap: [String: Int] = [:]
  var entities: [EREntity] = []
  var relationships: [ERRelationship] = []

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
    skipToEndOfLine()
    skipTriviaAndNewlines()

    // Parse body
    parseBody()

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return ERDiagram(
      entities: entities,
      relationships: relationships,
      range: diagramRange
    )
  }

  // MARK: - Body Parsing

  mutating func parseBody() {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Try to parse entity with attributes (name followed by '{')
      // or relationship (name followed by cardinality)
      // or bare entity reference (name on its own)

      if tryParseStatement() {
        continue
      }

      // Skip unrecognized line
      diagnostics.append(.error(
        "Unexpected token '\(current.lexeme)'",
        at: current.range,
        code: MermaidDiagnosticCode.unexpectedToken.rawValue
      ))
      skipToEndOfLine()
    }
  }

  // MARK: - Statement Parsing

  /// Try to parse an entity definition, relationship, or bare entity reference.
  /// Returns true if something was consumed.
  mutating func tryParseStatement() -> Bool {
    let savedPosition = position

    // Try to get entity name
    guard let entityName = consumeEntityName() else {
      return false
    }

    skipTrivia()

    // Check for entity alias: entityName["alias"]
    var entityAlias: String?
    if case .bracketOpen = current.kind {
      // Look for ["..."]
      let bracketPos = position
      advance() // consume '['
      if case .stringLiteral(let str) = current.kind {
        advance() // consume string
        if case .bracketClose = current.kind {
          advance() // consume ']'
          entityAlias = unquoteString(str)
        } else {
          // Rewind if pattern doesn't match
          position = bracketPos
        }
      } else {
        // Rewind
        position = bracketPos
      }
      skipTrivia()
    }

    // Check for attribute block: entityName { ... }
    if case .braceOpen = current.kind {
      parseEntityAttributes(id: entityName, alias: entityAlias, startPosition: savedPosition)
      return true
    }

    // Check for symbol-based relationship: entityName <cardinality>--<cardinality> entityName : label
    if let leftCard = tryParseLeftCardinality() {
      return parseRelationship(
        fromEntity: entityName,
        fromAlias: entityAlias,
        fromCardinality: leftCard,
        startPosition: savedPosition
      )
    }

    // Detect malformed cardinality: a right-side cardinality token appearing on the left side
    if isERCardinalityToken(current.kind) {
      diagnostics.append(.error(
        "Invalid cardinality marker",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
      skipToEndOfLine()
      return true
    }

    // Check for text alias relationship: entityName <text-cardinality> <identification> <text-cardinality> entityName : label
    if let textResult = tryParseTextAliasRelationship(fromEntity: entityName, fromAlias: entityAlias, startPosition: savedPosition) {
      return textResult
    }

    // Bare entity reference
    let startRange = tokens[savedPosition].range
    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    ensureEntity(id: entityName, alias: entityAlias, range: range)
    skipToEndOfLine()
    return true
  }

  // MARK: - Entity Attribute Parsing

  mutating func parseEntityAttributes(id: String, alias: String?, startPosition: Int) {
    let startRange = tokens[startPosition].range
    advance() // consume '{'
    skipTriviaAndNewlines()

    var attributes: [ERAttribute] = []

    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Check for closing brace
      if case .braceClose = current.kind {
        advance()
        break
      }

      if let attr = parseAttribute() {
        attributes.append(attr)
      } else {
        skipToEndOfLine()
      }
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    let entity = EREntity(
      id: id,
      alias: alias,
      attributes: attributes,
      range: range
    )

    if let existingIdx = entityMap[id] {
      // Merge attributes
      let existing = entities[existingIdx]
      let mergedAlias = existing.alias ?? alias
      let merged = EREntity(
        id: id,
        alias: mergedAlias,
        attributes: existing.attributes + attributes,
        range: SourceRange(start: existing.range.start, end: range.end)
      )
      entities[existingIdx] = merged
    } else {
      entityMap[id] = entities.count
      entities.append(entity)
    }
  }

  mutating func parseAttribute() -> ERAttribute? {
    let startRange = current.range

    // type
    guard let typeName = consumeAttributeWord() else {
      return nil
    }
    skipTrivia()

    // name
    guard let attrName = consumeAttributeWord() else {
      diagnostics.append(.error(
        "Expected attribute name",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return nil
    }
    skipTrivia()

    // Parse optional keys (PK, FK, UK) — may be comma-separated
    var keys: [ERKey] = []
    if let parsedKeys = tryParseKeys() {
      keys = parsedKeys
      skipTrivia()
    }

    // Parse optional comment (string literal)
    var comment: String?
    if case .stringLiteral(let str) = current.kind {
      comment = unquoteString(str)
      advance()
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    // Skip rest of the attribute line
    skipToEndOfLine()

    return ERAttribute(
      type: typeName,
      name: attrName,
      keys: keys,
      comment: comment,
      range: range
    )
  }

  mutating func consumeAttributeWord() -> String? {
    switch current.kind {
    case .identifier(let text):
      advance()
      return text
    case .text(let text):
      advance()
      return text
    default:
      // Also accept keywords that might look like type names
      let lexeme = current.lexeme
      if !lexeme.isEmpty && isAlphanumericWord(lexeme) {
        advance()
        return lexeme
      }
      return nil
    }
  }

  func isAlphanumericWord(_ s: String) -> Bool {
    !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "~" }
  }

  mutating func tryParseKeys() -> [ERKey]? {
    var keys: [ERKey] = []

    // Look at the current token: check if it's a key identifier like "PK", "FK", "UK"
    // or a combined "PK,FK" etc.
    guard case .identifier(let text) = current.kind else {
      // Could be text token
      if case .text(let text) = current.kind {
        let parsed = parseKeyString(text)
        if !parsed.isEmpty {
          advance()
          return parsed
        }
      }
      return nil
    }

    let parsed = parseKeyString(text)
    if !parsed.isEmpty {
      advance()

      // Check for comma-separated additional keys
      while case .comma = current.kind {
        advance() // consume comma
        skipTrivia()
        if case .identifier(let nextKey) = current.kind {
          let more = parseKeyString(nextKey)
          if !more.isEmpty {
            keys.append(contentsOf: more)
            advance()
          } else {
            break
          }
        } else {
          break
        }
      }

      return parsed + keys
    }

    return nil
  }

  func parseKeyString(_ text: String) -> [ERKey] {
    // Handle comma-separated keys in a single token: "PK,FK,UK"
    let parts = text.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    var keys: [ERKey] = []
    for part in parts {
      switch part.uppercased() {
      case "PK":
        keys.append(.primaryKey)
      case "FK":
        keys.append(.foreignKey)
      case "UK":
        keys.append(.uniqueKey)
      default:
        return [] // Not a key designation
      }
    }
    return keys
  }

  // MARK: - Relationship Parsing

  mutating func tryParseLeftCardinality() -> ERCardinality? {
    switch current.kind {
    case .erCardExactlyOne:
      advance()
      return .exactlyOne
    case .erCardZeroOrOneLeft:
      advance()
      return .zeroOrOne
    case .erCardOneOrMoreLeft:
      advance()
      return .oneOrMore
    case .erCardZeroOrMoreLeft:
      advance()
      return .zeroOrMore
    default:
      return nil
    }
  }

  mutating func tryParseRightCardinality() -> ERCardinality? {
    switch current.kind {
    case .erCardExactlyOne:
      advance()
      return .exactlyOne
    case .erCardZeroOrOneRight:
      advance()
      return .zeroOrOne
    case .erCardOneOrMoreRight:
      advance()
      return .oneOrMore
    case .erCardZeroOrMoreRight:
      advance()
      return .zeroOrMore
    default:
      return nil
    }
  }

  mutating func parseRelationship(
    fromEntity: String,
    fromAlias: String?,
    fromCardinality: ERCardinality,
    startPosition: Int
  ) -> Bool {
    // Parse identifying/non-identifying
    let identification: ERIdentification
    switch current.kind {
    case .erIdentifying:
      identification = .identifying
      advance()
    case .erNonIdentifying:
      identification = .nonIdentifying
      advance()
    default:
      diagnostics.append(.error(
        "Expected '--' or '..' in relationship",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
      skipToEndOfLine()
      return true
    }

    // Parse right cardinality
    guard let toCardinality = tryParseRightCardinality() else {
      diagnostics.append(.error(
        "Invalid cardinality marker",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
      skipToEndOfLine()
      return true
    }

    skipTrivia()

    // Parse target entity name
    guard let toEntity = consumeEntityName() else {
      diagnostics.append(.error(
        "Expected entity name after cardinality",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return true
    }

    skipTrivia()

    // Parse label after ':'
    var label = ""
    if case .colon = current.kind {
      advance() // consume ':'
      skipTrivia()

      label = consumeRelationshipLabel()

      if label.isEmpty {
        diagnostics.append(.warning(
          "Missing relationship label",
          at: current.range,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
      }
    } else {
      diagnostics.append(.warning(
        "Missing relationship label",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    }

    let startRange = tokens[startPosition].range
    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    let relationship = ERRelationship(
      from: fromEntity,
      fromCardinality: fromCardinality,
      to: toEntity,
      toCardinality: toCardinality,
      identification: identification,
      label: label,
      range: range
    )
    relationships.append(relationship)

    // Auto-create entities if not defined
    ensureEntity(id: fromEntity, alias: fromAlias, range: range)
    ensureEntity(id: toEntity, alias: nil, range: range)

    skipToEndOfLine()
    return true
  }

  // MARK: - Text Alias Relationship Parsing

  /// Try to parse a text-alias relationship starting after the from-entity name.
  ///
  /// Text aliases use multi-word sequences like:
  ///   `A only one to one or more B : label`
  ///   `C zero or more optionally to zero or one D : label`
  ///
  /// Returns `true` if a text-alias relationship was parsed, `false` if not.
  /// Returns `nil` if this is not a text alias pattern (caller should try other things).
  mutating func tryParseTextAliasRelationship(
    fromEntity: String,
    fromAlias: String?,
    startPosition: Int
  ) -> Bool? {
    let savedPos = position

    // Try to match a text cardinality alias for the left side
    guard let fromCardinality = tryMatchTextCardinality() else {
      position = savedPos
      return nil
    }

    skipTrivia()

    // Parse identification: "to" (.identifying) or "optionally to" (.nonIdentifying)
    guard let identification = tryMatchTextIdentification() else {
      position = savedPos
      return nil
    }

    skipTrivia()

    // Parse right cardinality
    guard let toCardinality = tryMatchTextCardinality() else {
      position = savedPos
      return nil
    }

    skipTrivia()

    // Parse target entity name
    guard let toEntity = consumeEntityName() else {
      diagnostics.append(.error(
        "Expected entity name after text cardinality",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return true
    }

    skipTrivia()

    // Parse label after ':'
    var label = ""
    if case .colon = current.kind {
      advance()
      skipTrivia()

      label = consumeRelationshipLabel()

      if label.isEmpty {
        diagnostics.append(.warning(
          "Missing relationship label",
          at: current.range,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
      }
    } else {
      diagnostics.append(.warning(
        "Missing relationship label",
        at: current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    }

    let startRange = tokens[startPosition].range
    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    let relationship = ERRelationship(
      from: fromEntity,
      fromCardinality: fromCardinality,
      to: toEntity,
      toCardinality: toCardinality,
      identification: identification,
      label: label,
      range: range
    )
    relationships.append(relationship)

    ensureEntity(id: fromEntity, alias: fromAlias, range: range)
    ensureEntity(id: toEntity, alias: nil, range: range)

    skipToEndOfLine()
    return true
  }

  /// Try to match a text cardinality alias at the current position.
  /// Tries longest match first.
  ///
  /// Recognized aliases (EP-27):
  ///   "one or more", "zero or one", "one or many", "zero or many",
  ///   "many(0)", "many(1)", "0+", "1+", "only one", "1"
  mutating func tryMatchTextCardinality() -> ERCardinality? {
    // Collect upcoming identifier/text lexemes for multi-word matching
    let saved = position
    var words: [String] = []
    var positions: [Int] = []

    // Collect up to 4 words (longest alias is 3 words: "one or more")
    while words.count < 4 {
      let beforeSkip = position
      if !words.isEmpty { skipTrivia() }
      guard let word = currentIdentifierText() else {
        position = beforeSkip
        break
      }
      positions.append(position)
      words.append(word.lowercased())
      advance()
    }

    // Try longest match first
    // 3-word aliases
    if words.count >= 3 {
      let threeWord = words[0...2].joined(separator: " ")
      switch threeWord {
      case "one or more", "one or many":
        position = positions[2] + 1
        adjustPositionPastToken(at: positions[2])
        return .oneOrMore
      case "zero or one":
        position = positions[2] + 1
        adjustPositionPastToken(at: positions[2])
        return .zeroOrOne
      case "zero or more", "zero or many":
        position = positions[2] + 1
        adjustPositionPastToken(at: positions[2])
        return .zeroOrMore
      default:
        break
      }
    }

    // 2-word aliases
    if words.count >= 2 {
      let twoWord = words[0...1].joined(separator: " ")
      switch twoWord {
      case "only one":
        position = positions[1] + 1
        adjustPositionPastToken(at: positions[1])
        return .exactlyOne
      default:
        break
      }
    }

    // 1-word aliases
    if words.count >= 1 {
      switch words[0] {
      case "1+":
        position = positions[0] + 1
        adjustPositionPastToken(at: positions[0])
        return .oneOrMore
      case "0+":
        position = positions[0] + 1
        adjustPositionPastToken(at: positions[0])
        return .zeroOrMore
      case "1":
        position = positions[0] + 1
        adjustPositionPastToken(at: positions[0])
        return .exactlyOne
      default:
        break
      }
    }

    // Check for many(0) and many(1) - special compound tokens
    if words.count >= 1 && words[0] == "many" {
      let afterMany = positions[0] + 1
      let savedMany = position
      position = afterMany
      skipTrivia()
      if case .parenOpen = current.kind {
        advance()
        if let numTok = currentIdentifierText(), (numTok == "0" || numTok == "1") {
          let num = numTok
          advance()
          if case .parenClose = current.kind {
            advance()
            return num == "0" ? .zeroOrMore : .oneOrMore
          }
        }
      }
      position = savedMany
    }

    position = saved
    return nil
  }

  /// Adjust position to be just past the token at the given index.
  private mutating func adjustPositionPastToken(at _: Int) {
    // Position is already advanced past the token via the +1 above.
    // This is a no-op hook for future adjustments.
  }

  /// Try to match text identification at the current position.
  /// "to" -> .identifying, "optionally to" -> .nonIdentifying
  mutating func tryMatchTextIdentification() -> ERIdentification? {
    let saved = position

    guard let word = currentIdentifierText()?.lowercased() else {
      return nil
    }

    if word == "to" {
      advance()
      return .identifying
    }

    if word == "optionally" {
      advance()
      skipTrivia()
      if let next = currentIdentifierText()?.lowercased(), next == "to" {
        advance()
        return .nonIdentifying
      }
      position = saved
      return nil
    }

    return nil
  }

  /// Get the text of the current token if it's an identifier or text token.
  func currentIdentifierText() -> String? {
    switch current.kind {
    case .identifier(let text):
      return text
    case .text(let text):
      return text
    default:
      let lexeme = current.lexeme
      if !lexeme.isEmpty && isAlphanumericWord(lexeme) {
        return lexeme
      }
      return nil
    }
  }

  mutating func consumeRelationshipLabel() -> String {
    var label = ""
    // Check for string literal
    if case .stringLiteral(let str) = current.kind {
      advance()
      return unquoteString(str)
    }
    // Otherwise, consume rest of line as label
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      label += current.lexeme
      advance()
    }
    return label.trimmingCharacters(in: .whitespaces)
  }

  // MARK: - Entity Name Parsing

  mutating func consumeEntityName() -> String? {
    switch current.kind {
    case .identifier(let text):
      advance()
      return text
    case .text(let text):
      advance()
      return text
    case .stringLiteral(let text):
      advance()
      return unquoteString(text)
    default:
      return nil
    }
  }

  // MARK: - Helpers

  /// Check if a token kind is any ER cardinality or relationship token.
  func isERCardinalityToken(_ kind: MermaidTokenKind) -> Bool {
    switch kind {
    case .erCardExactlyOne, .erCardZeroOrOneLeft, .erCardZeroOrOneRight,
         .erCardOneOrMoreLeft, .erCardOneOrMoreRight,
         .erCardZeroOrMoreLeft, .erCardZeroOrMoreRight,
         .erIdentifying, .erNonIdentifying:
      return true
    default:
      return false
    }
  }

  mutating func ensureEntity(id: String, alias: String?, range: SourceRange) {
    if entityMap[id] == nil {
      let entity = EREntity(
        id: id,
        alias: alias,
        attributes: [],
        range: range
      )
      entityMap[id] = entities.count
      entities.append(entity)
    } else if let alias = alias, let idx = entityMap[id] {
      // Update alias if provided and entity already exists without one
      let existing = entities[idx]
      if existing.alias == nil {
        entities[idx] = EREntity(
          id: id,
          alias: alias,
          attributes: existing.attributes,
          range: existing.range
        )
      }
    }
  }

  func unquoteString(_ str: String) -> String {
    var result = str
    if result.hasPrefix("\"") { result = String(result.dropFirst()) }
    if result.hasSuffix("\"") { result = String(result.dropLast()) }
    return result
  }
}
