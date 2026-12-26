import ParserCore

/// Goes through the tokens of a text, and collects its mistakes.
struct ParserState {
  private let tokens: [JsonToken]
  private var position = -1
  /// Where the signs in front of the current token begin that the lexer could not read. Without any, it is the place of the token.
  private(set) var first = 0
  private(set) var diagnostics: DiagnosticCollection
  /// The last token with a mistake
  private var lastMistake = -1
  /// How many of the open brackets are those of objects
  var openObjects = 0

  init(tokens: [JsonToken], diagnostics: DiagnosticCollection) {
    self.tokens = tokens
    self.diagnostics = diagnostics
    advance()
  }

  var currentToken: JsonToken { tokens[position] }
  var currentKind: JsonTokenKind { tokens[position].kind }

  /// Whether something stands in front of the current token that the lexer could not read
  var hasGap: Bool { first < position }

  /// Whether no item can begin here
  var isBracketOrEnd: Bool { currentKind == .rightBrace || currentKind == .rightBracket || currentKind == .eof }

  /// Goes on to the next token that the lexer could read.
  mutating func advance() {
    guard position < tokens.count - 1 else { return }
    position += 1
    first = position
    while isUnreadable { position += 1 }
  }

  /// Whether the current token is a mistake in itself: an unknown word or sign, or a number without its digits, as `-` or `3e`.
  private var isUnreadable: Bool {
    switch currentKind {
    case .unknown: return true
    case .number: return currentToken.literal.utf8.last.map("eE+-".utf8.contains) ?? true
    default: return false
    }
  }

  /// Goes on to the comma behind an item, or to the bracket at the end of the object or array around it.
  mutating func skipItem() {
    var depth = 0
    while currentKind != .eof {
      switch currentKind {
      case .comma where depth == 0, .rightBrace where depth == 0, .rightBracket where depth == 0: return
      case .leftBrace, .leftBracket: depth += 1
      case .rightBrace, .rightBracket: depth -= 1
      default: break
      }
      advance()
    }
  }

  /// The place of an item that begins at `first`, and ends in front of the current token.
  func range(from first: Int) -> SourceRange {
    SourceRange(start: tokens[first].range.start, end: tokens[max(first, position - 1)].range.end)
  }

  /// Reports a mistake at the current token, but only one for each token.
  mutating func report(_ message: String, _ code: JsonDiagnosticCode) {
    guard position != lastMistake else { return }
    lastMistake = position
    diagnostics.append(.error(message, at: currentToken.range, code: code.rawValue))
  }

  /// Reports that something else is expected here, unless there is a gap: then this is what the lexer could not read, and has reported.
  mutating func expected(_ message: String, _ code: JsonDiagnosticCode) {
    if !hasGap { report(message, code) }
  }

  /// Reports something that is allowed, but may not be meant.
  mutating func hint(_ message: String, _ code: JsonDiagnosticCode, at range: SourceRange, severity: Severity = .warning) {
    diagnostics.append(Diagnostic(severity: severity, message: message, range: range, code: code.rawValue))
  }
}

// MARK: - Values, Objects and Arrays

extension JsonParser {
  typealias Parsed = (value: JsonValue, node: JsonASTNode)

  /// An object or array whose closing bracket has not been read yet.
  private struct OpenContainer {
    let start: SourcePosition
    let isObject: Bool
    var elements: [JsonValue] = []
    var members: [(key: String, value: JsonValue)] = []
    var nodes: [JsonASTNode] = []
    /// The key of the member whose value comes next
    var key: (name: String, range: SourceRange)?
    /// Where the last member with each key stands in `members`
    var places: [String: Int] = [:]
    /// Where the members stand whose key comes again
    var replaced: Set<Int> = []

    var closingBracket: JsonTokenKind { isObject ? .rightBrace : .rightBracket }

    /// Takes in the value of an item. Returns the key, if there was a member with it before.
    mutating func add(_ value: consuming JsonValue, _ node: consuming JsonASTNode) -> (name: String, range: SourceRange)? {
      guard let key else {
        elements.append(value)
        nodes.append(node)
        return nil
      }
      let previous = places.updateValue(members.count, forKey: key.name), range = SourceRange(start: key.range.start, end: node.range.end)
      members.append((key.name, value))
      nodes.append(JsonASTNode(kind: .member(key: key.name), range: range, children: [node]))
      guard let previous else { return nil }
      replaced.insert(previous)
      return key
    }

    /// The object or array, once its end is known. Of several members with the same key, the last one counts.
    consuming func finished(at end: SourcePosition) -> Parsed {
      if !replaced.isEmpty {
        members = members.indices.filter { !replaced.contains($0) }.map { members[$0] }
        var place = -1
        nodes = nodes.filter { node in
          if node.kind != .error { place += 1 }
          return node.kind == .error || !replaced.contains(place)
        }
      }
      let node = JsonASTNode(kind: isObject ? .object : .array, range: SourceRange(start: start, end: end), children: nodes)
      return (isObject ? .object(members) : .array(elements), node)
    }
  }

  /// Reads one value with everything in it. The objects and arrays that are open stand in a list instead of on the call stack,
  /// so `maxDepth` levels fit on any thread.
  func parseValue(_ state: inout ParserState) -> Parsed? {
    var open: [OpenContainer] = []
    var finished = beginValue(&state, &open)
    while true {
      while let (value, node) = consume finished {
        guard !open.isEmpty else { return (value, node) }
        if let key = open[open.count - 1].add(value, node) { state.hint("Duplicate key '\(key.name)'", .duplicateKey, at: key.range) }
        finished = endItem(&state, &open)
      }
      if open.isEmpty { return nil }
      finished = readItem(&state, &open)
    }
  }

  /// Reads a string, number, `true`, `false` or `null`, or opens an object or array. Returns nil if its items come next, or if there is
  /// no value here.
  private func beginValue(_ state: inout ParserState, _ open: inout [OpenContainer]) -> Parsed? {
    guard state.currentKind == .leftBrace || state.currentKind == .leftBracket else { return scalar(&state) }
    let isObject = state.currentKind == .leftBrace
    open.append(OpenContainer(start: state.currentToken.range.start, isObject: isObject))
    if isObject { state.openObjects += 1 }
    state.advance()
    return nil
  }

  /// Reads the next item of the innermost object or array. If it has no value, an error node stands for it.
  ///
  /// - Returns: The value that ends here: that of the item, or the object or array itself. Nil if another item comes next.
  private func readItem(_ state: inout ParserState, _ open: inout [OpenContainer]) -> Parsed? {
    if state.isBracketOrEnd && !state.hasGap { return close(&state, &open) }
    let first = state.first, isObject = open[open.count - 1].isObject
    if !isObject || readKey(&state, &open[open.count - 1]) {
      switch state.currentKind {
      case .leftBrace, .leftBracket:
        if open.count < JsonParser.maxDepth { return beginValue(&state, &open) }
        state.report("Exceeded maximum nesting depth of \(JsonParser.maxDepth)", .depthLimitExceeded)
      case .string, .number, .boolTrue, .boolFalse, .null: return scalar(&state)
      default: state.expected(isObject ? "Expected value after ':'" : "Expected value in array", .expectedValue)
      }
    }
    state.skipItem()
    open[open.count - 1].nodes.append(JsonASTNode(kind: .error, range: state.range(from: first)))
    return endItem(&state, &open)
  }

  /// Goes on behind an item. Returns the object or array if it ends here, and nil if another item comes next.
  private func endItem(_ state: inout ParserState, _ open: inout [OpenContainer]) -> Parsed? {
    if state.isBracketOrEnd { return close(&state, &open) }
    let isObject = open[open.count - 1].isObject
    guard state.currentKind == .comma else {
      state.expected(isObject ? "Expected ',' or '}' after object member" : "Expected ',' or ']' after array element", .expectedComma)
      return nil
    }
    let comma = state.currentToken.range
    state.advance()
    guard state.currentKind == open[open.count - 1].closingBracket, !state.hasGap else { return nil }
    state.hint(isObject ? "Trailing comma in object" : "Trailing comma in array", .trailingComma, at: comma)
    return close(&state, &open)
  }

  /// Ends the innermost object or array at a bracket, or at the end of the text.
  private func close(_ state: inout ParserState, _ open: inout [OpenContainer]) -> Parsed {
    let container = open.removeLast(), token = state.currentToken
    if container.isObject { state.openObjects -= 1 }
    if token.kind != container.closingBracket {
      if container.isObject {
        state.report("Expected '}' to close object", .expectedClosingBrace)
      } else {
        state.report("Expected ']' to close array", .expectedClosingBracket)
      }
      // A wrong bracket is meant for this one, if it does not end an object or array around it
      let others = container.isObject ? open.count - state.openObjects : state.openObjects
      if others > 0 { return container.finished(at: token.range.start) }
    }
    state.advance()
    return container.finished(at: token.range.end)
  }

  /// Reads the key of a member and the colon behind it. Returns false if one of them is missing.
  private func readKey(_ state: inout ParserState, _ object: inout OpenContainer) -> Bool {
    let key = state.currentToken
    switch key.kind {
    case .string: break
    case .number, .boolTrue, .boolFalse, .null:
      state.expected("Object key must be a string, found '\(key.literal)'", .nonStringKey)
      return false
    default:
      state.expected("Expected string key in object", .expectedValue)
      return false
    }
    state.advance()
    guard state.currentKind == .colon else {
      state.expected("Expected ':' after object key", .expectedColon)
      return false
    }
    state.advance()
    object.key = (key.stringValue ?? key.literal, key.range)
    return true
  }

  // MARK: - Strings, Numbers and Words

  /// Reads a value that is no object or array. Returns nil if there is none.
  private func scalar(_ state: inout ParserState) -> Parsed? {
    let token = state.currentToken, value: JsonValue, kind: JsonASTNodeKind
    switch token.kind {
    case .string: (value, kind) = (.string(token.stringValue ?? token.literal), .string)
    case .number: (value, kind) = (.number(number(token, &state)), .number)
    case .boolTrue, .boolFalse: (value, kind) = (.bool(token.kind == .boolTrue), .bool)
    case .null: (value, kind) = (.null, .null)
    default: return nil
    }
    state.advance()
    return (value, JsonASTNode(kind: kind, range: token.range))
  }

  /// The value of a number. If it is too large or too small for a Double, this is said.
  private func number(_ token: JsonToken, _ state: inout ParserState) -> Double {
    let number = Double(token.literal) ?? 0
    let isTooSmall = number == 0 && token.literal.prefix { $0 != "e" && $0 != "E" }.contains { ("1"..."9").contains($0) }
    if number.isInfinite || isTooSmall {
      let reason = isTooSmall ? "underflow" : "overflow"
      state.hint("Number '\(token.literal)' loses precision when stored as Double (\(reason))", .precisionLoss, at: token.range, severity: .info)
    }
    return number
  }
}
