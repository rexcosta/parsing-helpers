import ParserCore

// MARK: - Values, Objects and Arrays

extension JsonParser {

  /// What reading a value yields. Both parts are `nil` when there was no usable value.
  private typealias Parsed = (value: JsonValue?, node: JsonASTNode?)

  /// An object or array whose closing bracket has not been read yet.
  private struct OpenContainer {
    let start: SourcePosition
    let isObject: Bool
    var elements: [JsonValue] = []
    var members: [(key: String, value: JsonValue)] = []
    var nodes: [JsonASTNode] = []
    var seenKeys = Set<String>()
    /// The key of the member whose value comes next.
    var key: (name: String, start: SourcePosition)?

    mutating func add(_ value: consuming JsonValue, _ node: consuming JsonASTNode) {
      guard let key else {
        elements.append(value)
        nodes.append(node)
        return
      }
      if let previous = members.firstIndex(where: { $0.key == key.name }) { // the last one wins
        members.remove(at: previous)
        nodes.remove(at: previous)
      }
      members.append((key: key.name, value: value))
      let range = SourceRange(start: key.start, end: node.range.end)
      nodes.append(JsonASTNode(kind: .member(key: key.name), range: range, children: [node]))
    }
  }

  /// Parses one value with everything in it. Open containers are kept in an array instead of on the
  /// call stack, so `maxDepth` levels fit on any thread.
  func parseValue(_ state: inout ParserState) -> (JsonValue?, JsonASTNode?) {
    var open: [OpenContainer] = []
    var finished = startValue(&state, &open)
    while true {
      // Give a finished value to the container around it, which may finish that container too.
      while let (value, node) = consume finished {
        guard let last = open.indices.last else { return (value, node) }
        if let value, let node { open[last].add(value, node) }
        finished = hasNextItem(&state, inObject: open[last].isObject) ? nil : close(open.removeLast(), &state)
      }
      finished = readItem(&state, &open)
    }
  }

  /// Reads a scalar, or opens a container. Returns `nil` when the container has items to read first.
  private func startValue(_ state: inout ParserState, _ open: inout [OpenContainer]) -> Parsed? {
    switch state.currentKind {
    case .leftBrace, .leftBracket: return openContainer(&state, &open)
    case .string: return parseString(&state)
    case .number: return parseNumber(&state)
    case .boolTrue: return parseBool(&state, value: true)
    case .boolFalse: return parseBool(&state, value: false)
    case .null: return parseNull(&state)
    default: return (nil, nil)
    }
  }

  private func openContainer(_ state: inout ParserState, _ open: inout [OpenContainer]) -> Parsed? {
    let range = state.currentToken.range
    let container = OpenContainer(start: range.start, isObject: state.currentKind == .leftBrace)
    state.advance() // consume { or [
    guard state.depth < JsonParser.maxDepth else {
      state.diagnostics.append(Diagnostic.error(
        "Exceeded maximum nesting depth of \(JsonParser.maxDepth)",
        at: range,
        code: JsonDiagnosticCode.depthLimitExceeded.rawValue
      ))
      return (nil, nil)
    }
    state.depth += 1
    if state.currentKind == (container.isObject ? .rightBrace : .rightBracket) {
      return close(container, &state)
    }
    open.append(container)
    return nil
  }

  /// Reads the next item of the innermost container, up to the point where its value starts a container.
  private func readItem(_ state: inout ParserState, _ open: inout [OpenContainer]) -> Parsed? {
    let last = open.count - 1
    let isObject = open[last].isObject
    if isObject, !readKey(&state, &open[last]) { return (nil, nil) }
    guard isValueStart(state.currentKind) else {
      state.diagnostics.append(Diagnostic.error(
        isObject ? "Expected value after ':'" : "Expected value in array",
        at: state.currentToken.range,
        code: JsonDiagnosticCode.expectedValue.rawValue
      ))
      return (nil, nil)
    }
    return startValue(&state, &open)
  }

  /// Consumes the comma before another item. Returns `false` when the container ends here.
  private func hasNextItem(_ state: inout ParserState, inObject isObject: Bool) -> Bool {
    guard state.currentKind == .comma else { return false }
    let comma = state.currentToken
    state.advance()
    guard state.currentKind == (isObject ? .rightBrace : .rightBracket) else { return true }
    state.diagnostics.append(Diagnostic.warning(
      isObject ? "Trailing comma in object" : "Trailing comma in array",
      at: comma.range,
      code: JsonDiagnosticCode.trailingComma.rawValue
    ))
    return false
  }

  private func close(_ container: consuming OpenContainer, _ state: inout ParserState) -> Parsed {
    let isObject = container.isObject
    let end: SourcePosition
    if state.currentKind == (isObject ? .rightBrace : .rightBracket) {
      end = state.currentToken.range.end
      state.advance()
    } else {
      end = state.currentToken.range.start
      state.diagnostics.append(Diagnostic.error(
        isObject ? "Expected '}' to close object" : "Expected ']' to close array",
        at: state.currentToken.range,
        code: (isObject ? JsonDiagnosticCode.expectedClosingBrace : .expectedClosingBracket).rawValue
      ))
    }
    state.depth -= 1
    let range = SourceRange(start: container.start, end: end)
    let node = JsonASTNode(kind: isObject ? .object : .array, range: range, children: container.nodes)
    return (isObject ? .object(container.members) : .array(container.elements), node)
  }

  // MARK: - Keys

  /// Reads a key and its colon. Returns `false`, after reporting why, when there is no usable key.
  private func readKey(_ state: inout ParserState, _ container: inout OpenContainer) -> Bool {
    guard state.currentKind == .string else {
      handleNonStringKey(&state)
      return false
    }
    let key = state.currentToken
    let name = key.stringValue ?? key.literal
    state.advance() // consume key string

    if !container.seenKeys.insert(name).inserted {
      state.diagnostics.append(Diagnostic.warning(
        "Duplicate key '\(name)'",
        at: key.range,
        code: JsonDiagnosticCode.duplicateKey.rawValue
      ))
    }
    guard state.currentKind == .colon else {
      state.diagnostics.append(Diagnostic.error(
        "Expected ':' after object key",
        at: state.currentToken.range,
        code: JsonDiagnosticCode.expectedColon.rawValue
      ))
      skipToRecovery(&state)
      return false
    }
    state.advance() // consume :
    container.key = (name, key.range.start)
    return true
  }

  private func handleNonStringKey(_ state: inout ParserState) {
    if state.currentKind == .number || state.currentKind == .boolTrue
      || state.currentKind == .boolFalse || state.currentKind == .null {
      state.diagnostics.append(Diagnostic.error(
        "Object key must be a string, found '\(state.currentToken.literal)'",
        at: state.currentToken.range,
        code: JsonDiagnosticCode.nonStringKey.rawValue
      ))
      skipToRecovery(&state)
      return
    }
    // Missing value / unexpected token in member position
    if state.currentKind != .rightBrace && state.currentKind != .eof {
      state.diagnostics.append(Diagnostic.error(
        "Expected string key in object",
        at: state.currentToken.range,
        code: JsonDiagnosticCode.expectedValue.rawValue
      ))
      skipToRecovery(&state)
    }
  }

  // MARK: - Primitives

  func parseString(
    _ state: inout ParserState
  ) -> (JsonValue?, JsonASTNode?) {
    let token = state.currentToken
    state.advance()
    let value = token.stringValue ?? token.literal
    let ast = JsonASTNode(kind: .string, range: token.range)
    return (.string(value), ast)
  }

  func parseNumber(
    _ state: inout ParserState
  ) -> (JsonValue?, JsonASTNode?) {
    let token = state.currentToken
    state.advance()
    let literal = token.literal
    let doubleValue = Double(literal) ?? 0.0

    // Precision loss checks (P-18)
    checkPrecisionLoss(
      literal: literal, doubleValue: doubleValue,
      range: token.range, state: &state
    )

    let ast = JsonASTNode(kind: .number, range: token.range)
    return (.number(doubleValue), ast)
  }

  func parseBool(
    _ state: inout ParserState, value: Bool
  ) -> (JsonValue?, JsonASTNode?) {
    let token = state.currentToken
    state.advance()
    let ast = JsonASTNode(kind: .bool, range: token.range)
    return (.bool(value), ast)
  }

  func parseNull(
    _ state: inout ParserState
  ) -> (JsonValue?, JsonASTNode?) {
    let token = state.currentToken
    state.advance()
    let ast = JsonASTNode(kind: .null, range: token.range)
    return (.null, ast)
  }

  // MARK: - Precision Loss

  private func checkPrecisionLoss(
    literal: String, doubleValue: Double,
    range: SourceRange, state: inout ParserState
  ) {
    // Check overflow
    if doubleValue == .infinity || doubleValue == -.infinity {
      state.diagnostics.append(Diagnostic.info(
        "Number '\(literal)' loses precision when stored as Double (overflow)",
        at: range,
        code: JsonDiagnosticCode.precisionLoss.rawValue
      ))
      return
    }

    // Check underflow - result is 0 but literal is not a zero representation
    if doubleValue == 0.0 && !isZeroLiteral(literal) {
      state.diagnostics.append(Diagnostic.info(
        "Number '\(literal)' loses precision when stored as Double (underflow)",
        at: range,
        code: JsonDiagnosticCode.precisionLoss.rawValue
      ))
    }
  }

  private func isZeroLiteral(_ literal: String) -> Bool {
    // Strip leading minus if present
    var stripped = literal
    if stripped.hasPrefix("-") {
      stripped = String(stripped.dropFirst())
    }
    // Remove exponent part
    if let eIndex = stripped.firstIndex(where: { $0 == "e" || $0 == "E" }) {
      stripped = String(stripped[stripped.startIndex..<eIndex])
    }
    // All characters should be '0' or '.'
    return stripped.allSatisfy { $0 == "0" || $0 == "." }
      && stripped.contains("0")
  }

  // MARK: - Helpers

  func isValueStart(_ kind: JsonTokenKind) -> Bool {
    switch kind {
    case .leftBrace, .leftBracket, .string, .number,
      .boolTrue, .boolFalse, .null:
      return true
    default:
      return false
    }
  }

  func skipToRecovery(_ state: inout ParserState) {
    while state.currentKind != .comma
      && state.currentKind != .rightBrace
      && state.currentKind != .rightBracket
      && state.currentKind != .eof {
      state.advance()
    }
  }
}
