import Foundation
import ParserCore

public struct YamlParser: ParserProtocol, Sendable {
  public typealias Result = YamlParseResult

  static let maxDepth = 64
  /// The deepest a document may get through its aliases. Each one brings in the nesting of its whole value.
  static let maxResolvedDepth = 512

  public init() {}

  public func parse(_ source: String) -> YamlParseResult {
    if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      var diagnostics = DiagnosticCollection()
      diagnostics.append(.info("Empty input", at: .empty, code: YamlDiagnosticCode.emptyInput.rawValue))
      return YamlParseResult(value: [], ast: nil, tokens: [], diagnostics: diagnostics)
    }

    var lexer = YamlLexer(source)
    let tokens = lexer.tokenize()
    var state = YamlParserState(tokens: tokens, diagnostics: lexer.diagnostics)
    let documents = parseDocuments(&state)

    let ast = YamlASTNode(
      kind: .stream,
      range: SourceRange(
        start: tokens.first?.range.start ?? .zero,
        end: tokens.last?.range.end ?? .zero
      )
    )

    return YamlParseResult(
      value: documents.isEmpty ? nil : documents,
      ast: ast,
      tokens: tokens,
      diagnostics: state.diagnostics
    )
  }

  public func tokenize(_ source: String) -> [YamlToken] {
    var lexer = YamlLexer(source)
    return lexer.tokenize()
  }

  /// Parse a YAML file at the given URL. Throws `SourceFileError` if the file cannot be read.
  public func parseFile(at url: URL) throws -> YamlParseResult {
    let source = try SourceFileReader().read(at: url)
    return parse(source)
  }
}

// MARK: - Parser State

struct YamlParserState {
  let tokens: [YamlToken]
  var position: Int = 0
  var diagnostics: DiagnosticCollection
  /// The anchored values, with the number of levels nested in each.
  var anchors: [String: (value: YamlValue, levels: Int)] = [:]
  var depth: Int = 0 {
    didSet { deepest = max(deepest, depth) }
  }
  /// The deepest level so far, with everything that aliases bring in.
  var deepest: Int = 0

  var currentToken: YamlToken {
    position < tokens.count ? tokens[position] : tokens[tokens.count - 1]
  }

  var currentKind: YamlTokenKind {
    currentToken.kind
  }

  var isAtEnd: Bool {
    currentKind == .eof
  }

  mutating func advance() {
    if position < tokens.count - 1 {
      position += 1
    }
  }

  mutating func skipTrivia() {
    while !isAtEnd && (currentKind == .whitespace || currentKind == .newline || currentKind == .comment) {
      advance()
    }
  }

  mutating func skipWhitespace() {
    while !isAtEnd && currentKind == .whitespace {
      advance()
    }
  }

  /// Skips a flow collection with everything in it. Does nothing at any other token.
  mutating func skipFlowCollection() {
    guard currentKind == .flowSequenceStart || currentKind == .flowMappingStart else { return }
    var open = 0
    repeat {
      if currentKind == .flowSequenceStart || currentKind == .flowMappingStart { open += 1 }
      if currentKind == .flowSequenceEnd || currentKind == .flowMappingEnd { open -= 1 }
      advance()
    } while open > 0 && !isAtEnd
  }
}

// MARK: - Document Parsing

extension YamlParser {
  func parseDocuments(_ state: inout YamlParserState) -> [YamlDocument] {
    var documents: [YamlDocument] = []
    state.skipTrivia()

    while !state.isAtEnd {
      // Check for explicit document start
      if state.currentKind == .documentStart {
        state.advance()
        state.skipTrivia()
      }

      let start = state.currentToken.range.start
      state.anchors = [:] // Reset anchors per document

      let value = parseValue(&state)
      let end = state.currentToken.range.start

      documents.append(YamlDocument(
        value: value,
        range: SourceRange(start: start, end: end)
      ))

      state.skipTrivia()

      // Check for document end or next document start
      if state.currentKind == .documentEnd {
        state.advance()
        state.skipTrivia()
      }

      // If we hit another document start, continue the loop
      if state.currentKind == .documentStart {
        continue
      }

      // If nothing consumed and not at end, skip to avoid infinite loop
      if !state.isAtEnd && state.currentToken.range.start == start {
        state.advance()
        state.skipTrivia()
      }
    }

    return documents
  }

  // MARK: - Value Parsing

  func parseValue(_ state: inout YamlParserState) -> YamlValue {
    state.skipTrivia()
    guard !state.isAtEnd else { return .null }

    if state.depth >= Self.maxDepth {
      state.diagnostics.append(.error(
        "Nesting depth exceeds maximum of \(Self.maxDepth)",
        at: state.currentToken.range,
        code: YamlDiagnosticCode.depthLimitExceeded.rawValue
      ))
      state.skipFlowCollection()
      return .null
    }

    switch state.currentKind {
    case .flowMappingStart:
      return parseFlowMapping(&state)
    case .flowSequenceStart:
      return parseFlowSequence(&state)
    case .anchor:
      return parseAnchoredValue(&state)
    case .alias:
      return parseAlias(&state)
    case .sequenceEntry:
      return parseBlockSequence(&state)
    case .literalBlockScalar, .foldedBlockScalar:
      return parseBlockScalar(&state)
    case .plainScalar, .singleQuotedScalar, .doubleQuotedScalar:
      // Could be a mapping key or just a scalar
      return parseScalarOrMapping(&state)
    default:
      return .null
    }
  }

  // MARK: - Scalar or Mapping

  func parseScalarOrMapping(_ state: inout YamlParserState) -> YamlValue {
    let scalarToken = state.currentToken
    let scalarValue = resolveScalar(scalarToken)
    let keyText = scalarToken.stringValue ?? scalarToken.literal
    state.advance()

    // Skip whitespace to check for mapping value indicator
    state.skipWhitespace()

    if state.currentKind == .mappingValue {
      // This is a mapping — parse the rest as block mapping starting with this key
      return parseBlockMappingFromFirstKey(keyText, firstKeyToken: scalarToken, state: &state)
    }

    return scalarValue
  }

  func parseBlockMappingFromFirstKey(_ firstKey: String, firstKeyToken: YamlToken, state: inout YamlParserState) -> YamlValue {
    state.depth += 1
    defer { state.depth -= 1 }

    var pairs: [(key: String, value: YamlValue)] = []
    let keyColumn = firstKeyToken.range.start.column

    // Parse first key's value
    state.advance() // skip :
    state.skipWhitespace()

    let firstValue: YamlValue
    if state.currentKind == .newline || state.isAtEnd || state.currentKind == .comment {
      state.skipTrivia()
      firstValue = parseValue(state: &state)
    } else {
      firstValue = parseValue(&state)
    }
    pairs.append((key: firstKey, value: firstValue))

    // Parse remaining keys at the same indentation level
    while !state.isAtEnd {
      state.skipTrivia()

      guard !state.isAtEnd else { break }

      // Check if we're still at the same or greater indentation
      let currentCol = state.currentToken.range.start.column
      if currentCol < keyColumn { break }
      if currentCol != keyColumn { break }

      // Must be a scalar (key) followed by :
      guard state.currentKind == .plainScalar || state.currentKind == .singleQuotedScalar || state.currentKind == .doubleQuotedScalar else {
        break
      }

      let keyToken = state.currentToken
      let key = keyToken.stringValue ?? keyToken.literal
      state.advance()
      state.skipWhitespace()

      guard state.currentKind == .mappingValue else {
        // Not a mapping entry — this scalar is standalone, back out
        break
      }

      state.advance() // skip :
      state.skipWhitespace()

      let value: YamlValue
      if state.currentKind == .newline || state.isAtEnd || state.currentKind == .comment {
        state.skipTrivia()
        value = parseValue(state: &state)
      } else {
        value = parseValue(&state)
      }

      pairs.append((key: key, value: value))
    }

    return .mapping(pairs)
  }

  // MARK: - Block Sequence

  func parseBlockSequence(_ state: inout YamlParserState) -> YamlValue {
    state.depth += 1
    defer { state.depth -= 1 }

    var items: [YamlValue] = []
    let entryColumn = state.currentToken.range.start.column

    while !state.isAtEnd && state.currentKind == .sequenceEntry {
      let currentCol = state.currentToken.range.start.column
      if currentCol != entryColumn { break }

      state.advance() // skip -
      state.skipWhitespace()

      let item = parseValue(&state)
      items.append(item)

      state.skipTrivia()
    }

    return .sequence(items)
  }

  // MARK: - Flow Collections

  func parseFlowMapping(_ state: inout YamlParserState) -> YamlValue {
    state.depth += 1
    defer { state.depth -= 1 }

    state.advance() // skip {
    state.skipTrivia()

    var pairs: [(key: String, value: YamlValue)] = []

    while !state.isAtEnd && state.currentKind != .flowMappingEnd {
      // Parse key
      let keyToken = state.currentToken
      let key = keyToken.stringValue ?? keyToken.literal
      state.advance()
      state.skipTrivia()

      // Expect :
      var value: YamlValue = .null
      if state.currentKind == .mappingValue {
        state.advance()
        state.skipTrivia()
        value = parseValue(&state)
        state.skipTrivia()
      }

      pairs.append((key: key, value: value))

      if state.currentKind == .comma {
        state.advance()
        state.skipTrivia()
      }
    }

    if state.currentKind == .flowMappingEnd {
      state.advance()
    }

    return .mapping(pairs)
  }

  func parseFlowSequence(_ state: inout YamlParserState) -> YamlValue {
    state.depth += 1
    defer { state.depth -= 1 }

    state.advance() // skip [
    state.skipTrivia()

    var items: [YamlValue] = []

    while !state.isAtEnd && state.currentKind != .flowSequenceEnd {
      let start = state.position
      let item = parseValue(&state)
      state.skipTrivia()

      if state.currentKind == .comma {
        items.append(item)
        state.advance()
        state.skipTrivia()
      } else if state.position > start {
        items.append(item)
      } else {
        // Nothing here can start a value. Step over it, or this loop never ends.
        if state.depth < Self.maxDepth {
          state.diagnostics.append(.error(
            "Unexpected '\(state.currentToken.literal)' in flow sequence",
            at: state.currentToken.range,
            code: YamlDiagnosticCode.unexpectedToken.rawValue
          ))
        } else {
          items.append(item) // an over-deep value, already reported by `parseValue`
        }
        state.advance()
        state.skipTrivia()
        if state.currentKind == .comma {
          state.advance()
          state.skipTrivia()
        }
      }
    }

    if state.currentKind == .flowSequenceEnd {
      state.advance()
    }

    return .sequence(items)
  }

  // MARK: - Block Scalars

  func parseBlockScalar(_ state: inout YamlParserState) -> YamlValue {
    let token = state.currentToken
    let style: YamlValue.ScalarStyle = token.kind == .literalBlockScalar ? .literal : .folded
    let value = token.stringValue ?? ""
    state.advance()
    return .scalar(value, style)
  }

  // MARK: - Anchors and Aliases

  func parseAnchoredValue(_ state: inout YamlParserState) -> YamlValue {
    // A value may have several anchors. They are read in a loop, so their number costs no stack.
    var names: [String] = []
    while state.currentKind == .anchor {
      names.append(state.currentToken.stringValue ?? "")
      state.advance()
      state.skipTrivia()
    }

    let outerDeepest = state.deepest
    state.deepest = state.depth
    let value = parseValue(&state)
    for name in names { state.anchors[name] = (value, levels: state.deepest - state.depth) }
    state.deepest = max(state.deepest, outerDeepest)
    return value
  }

  func parseAlias(_ state: inout YamlParserState) -> YamlValue {
    let aliasName = state.currentToken.stringValue ?? ""
    let aliasRange = state.currentToken.range
    state.advance()
    if let (resolved, levels) = state.anchors[aliasName] {
      let depth = state.depth + 1 + levels
      guard depth <= Self.maxResolvedDepth else {
        state.diagnostics.append(.error(
          "Alias *\(aliasName) makes the document more than \(Self.maxResolvedDepth) levels deep",
          at: aliasRange,
          code: YamlDiagnosticCode.depthLimitExceeded.rawValue
        ))
        return .null
      }
      state.deepest = max(state.deepest, depth)
      return .alias(name: aliasName, resolved: resolved)
    }
    state.diagnostics.append(.error(
      "Undefined alias: *\(aliasName)",
      at: state.currentToken.range,
      code: YamlDiagnosticCode.undefinedAlias.rawValue
    ))
    return .null
  }

  // MARK: - Scalar Resolution

  func resolveScalar(_ token: YamlToken) -> YamlValue {
    let text = token.stringValue ?? token.literal

    switch token.kind {
    case .singleQuotedScalar:
      return .scalar(text, .singleQuoted)
    case .doubleQuotedScalar:
      return .scalar(text, .doubleQuoted)
    case .plainScalar:
      // Resolve null
      let trimmed = text.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed == "~" || trimmed == "null" || trimmed == "Null" || trimmed == "NULL" {
        return .null
      }
      return .scalar(trimmed, .plain)
    default:
      return .scalar(text, .plain)
    }
  }

  // MARK: - Indented Value

  /// Parse a value that is expected at a greater indentation level (for mapping values on the next line).
  func parseValue(state: inout YamlParserState) -> YamlValue {
    parseValue(&state)
  }
}
