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
      value: documents,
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
  /// Where a value stands: at the top of a document, behind a `-` or behind a `key:`.
  enum Context { case document, entry, value }

  /// All tokens but blanks, line breaks and comments, and whether each is the first one in its line.
  /// The last token is the end of the text.
  private let tokens: [(token: YamlToken, isFirst: Bool)]
  private(set) var position = 0
  private(set) var diagnostics: DiagnosticCollection
  /// The anchored values, with the number of levels nested in each.
  var anchors: [String: (value: YamlValue, levels: Int)] = [:]
  var depth = 0 {
    didSet { deepest = max(deepest, depth) }
  }
  /// The deepest level so far, with everything that aliases bring in.
  var deepest = 0
  /// The closing brackets of the flow collections around this place.
  var brackets: [YamlTokenKind] = []

  init(tokens: [YamlToken], diagnostics: DiagnosticCollection) {
    var kept: [(token: YamlToken, isFirst: Bool)] = []
    var isFirst = true
    for token in tokens {
      switch token.kind {
      case .whitespace, .comment: break
      case .newline: isFirst = true
      default:
        kept.append((token, isFirst))
        // A block text ends with its line.
        isFirst = token.kind == .literalBlockScalar || token.kind == .foldedBlockScalar
      }
    }
    self.tokens = kept
    self.diagnostics = diagnostics
  }

  var token: YamlToken { tokens[position].token }
  var kind: YamlTokenKind { tokens[position].token.kind }
  var column: Int { tokens[position].token.range.start.column }
  /// Whether the token is the first one in its line.
  var isFirst: Bool { tokens[position].isFirst }
  var isAtDocumentEnd: Bool { kind == .eof || kind == .documentStart || kind == .documentEnd }

  /// Whether the token belongs to the value of the key or list entry at `column`. In a line of its own it has to stand
  /// farther to the right. Only a list may begin right below its key.
  func hasValue(at column: Int, _ context: Context) -> Bool {
    guard !isAtDocumentEnd else { return false }
    return !isFirst || self.column > column || context == .value && self.column == column && kind == .sequenceEntry
  }

  /// Only in braces, a key and what belongs to it can go over several lines.
  private var isInBraces: Bool { brackets.last == .flowMappingEnd }

  /// The place of a text or an alias that can be a key. Anchors may stand before it.
  private var keyPosition: Int? {
    var i = position
    while tokens[i].token.kind == .anchor {
      i += 1
      if tokens[i].isFirst && !isInBraces { return nil }
    }
    switch tokens[i].token.kind {
    case .plainScalar, .singleQuotedScalar, .doubleQuotedScalar, .alias: return i
    default: return nil
    }
  }

  var canBeKey: Bool { keyPosition != nil }

  var canBeginValue: Bool {
    switch kind {
    case .mappingValue, .comma, .flowMappingEnd, .flowSequenceEnd: false
    default: !isAtDocumentEnd
    }
  }

  /// Whether a key with its colon stands here.
  var isAtKey: Bool {
    guard let i = keyPosition, tokens[i + 1].token.kind == .mappingValue else { return false }
    let range = tokens[i].token.range
    return isInBraces || !tokens[i + 1].isFirst && range.start.line == range.end.line
  }

  /// The range from the token at `first` to the last one that was read.
  func range(from first: Int) -> SourceRange {
    let end = tokens[position - 1].token.range.end
    return SourceRange(start: position > first ? tokens[first].token.range.start : end, end: end)
  }

  mutating func report(_ code: YamlDiagnosticCode, _ message: String, at range: SourceRange? = nil) {
    diagnostics.append(.error(message, at: range ?? token.range, code: code.rawValue))
  }

  mutating func warn(_ code: YamlDiagnosticCode, _ message: String) {
    diagnostics.append(.warning(message, at: token.range, code: code.rawValue))
  }

  mutating func reportUnexpected(_ place: String) {
    let name = kind == .eof ? "end of input" : "'\(token.literal.prefix(30).prefix { !$0.isNewline })'"
    report(.unexpectedToken, "Unexpected \(name) \(place)")
  }

  mutating func advance() { position += 1 }

  /// Goes behind the token, or behind the brackets that begin here.
  mutating func skip() {
    var open = 0
    repeat {
      if kind == .flowSequenceStart || kind == .flowMappingStart { open += 1 }
      if kind == .flowSequenceEnd || kind == .flowMappingEnd { open -= 1 }
      advance()
    } while open > 0 && !isAtDocumentEnd
  }

  /// Goes to the next line.
  mutating func skipLine() {
    repeat { skip() } while !isFirst && !isAtDocumentEnd
  }
}

// MARK: - Documents

extension YamlParser {
  private func parseDocuments(_ state: inout YamlParserState) -> [YamlDocument] {
    var documents: [YamlDocument] = []
    var isReported = false
    while state.kind != .eof {
      if state.isAtDocumentEnd { isReported = false }
      if state.kind == .documentEnd {
        state.advance()
        endLine(&state, behind: "the end of the document")
        continue
      }
      if state.kind == .directive {
        skipDirectives(&state)
        if state.kind != .documentStart { state.reportUnexpected("after a directive, expected '---'") }
        if state.kind == .documentEnd || state.kind == .eof { continue }
      }
      if state.kind == .documentStart { state.advance() }

      state.anchors = [:] // Reset anchors per document
      let first = state.position
      let value = parseValue(&state, at: -1, .document)
      documents.append(YamlDocument(value: value, range: state.range(from: first)))

      // What stands below the value becomes a document of its own. However many there are, they give one error.
      if !state.isAtDocumentEnd {
        if !isReported { state.reportUnexpected("after the document, expected '---'") }
        isReported = true
        while !state.canBeginValue && !state.isAtDocumentEnd { state.skipLine() }
      }
    }
    return documents
  }

  // MARK: - Directives

  /// Goes over the directives before a document. None of them changes how it is read.
  private func skipDirectives(_ state: inout YamlParserState) {
    var names: Set<String> = []
    while state.kind == .directive {
      if let name = checkDirective(&state), !names.insert(name).inserted {
        state.report(.invalidDirective, "'\(name.prefix(30))' can stand only once before a document")
      }
      state.advance()
    }
  }

  /// Reports what is wrong with a directive. Returns what can stand only once: `%YAML`, or `%TAG` with its handle.
  private func checkDirective(_ state: inout YamlParserState) -> String? {
    let text = state.token.stringValue ?? ""
    let words = text.split { $0 == " " || $0 == "\t" }
    guard let name = words.first, text.hasPrefix(name) else {
      state.report(.invalidDirective, "Expected the name of a directive behind '%'")
      return nil
    }
    switch name {
    case "YAML":
      let numbers = words.count == 2 ? words[1].split(separator: ".", omittingEmptySubsequences: false) : []
      if numbers.count != 2 || numbers.contains(where: { $0.isEmpty || !$0.utf8.allSatisfy((UInt8(ascii: "0")...UInt8(ascii: "9")).contains) }) {
        state.report(.invalidDirective, "Expected a version behind '%YAML', such as 1.2")
      } else if Int(numbers[0]) ?? .max > 1 {
        state.report(.unsupportedDirective, "YAML \(words[1].prefix(30)) is not supported, so it is read like YAML 1.2")
      } else if Int(numbers[0]) == 1 && Int(numbers[1]) ?? .max > 2 {
        state.warn(.unsupportedDirective, "YAML \(words[1].prefix(30)) is read like YAML 1.2")
      }
      return "%YAML"
    case "TAG":
      guard words.count == 3, words[1].hasPrefix("!"), words[1].hasSuffix("!") else {
        state.report(.invalidDirective, "Expected a handle and a prefix behind '%TAG', such as !e! tag:example.com,2000:")
        return nil
      }
      return "%TAG \(words[1])"
    default:
      state.warn(.unsupportedDirective, "Unknown directive '%\(name.prefix(30))' is left out")
      return nil
    }
  }

  // MARK: - Values

  /// The value of a document, or of the key or list entry at `column`. Null if there is none.
  private func parseValue(_ state: inout YamlParserState, at column: Int, _ context: YamlParserState.Context) -> YamlValue {
    guard state.hasValue(at: column, context) else { return .null }
    guard state.depth < Self.maxDepth else {
      reportDepth(&state)
      repeat { state.skipLine() } while state.hasValue(at: column, context)
      return .null
    }

    // Anchors in the line of a key belong to the key.
    var names: [String] = []
    while state.kind == .anchor && !state.isAtKey && state.hasValue(at: column, context) {
      repeat { names.append(parseAnchor(&state)) } while state.kind == .anchor && !state.isFirst
    }
    let value = parseAnchored(&state, as: names) { state in
      guard state.hasValue(at: column, context) else { return .null }
      if state.kind == .sequenceEntry || state.isAtKey {
        if !state.isFirst && (context != .entry || !names.isEmpty) { state.reportUnexpected("here, expected it on a line of its own") }
        return state.kind == .sequenceEntry ? parseBlockSequence(&state, in: column) : parseBlockMapping(&state, in: column)
      }
      if let value = parseInlineValue(&state) { return value }
      state.reportUnexpected("instead of a value")
      state.skipLine()
      return .null
    }

    endLine(&state, behind: "a value")
    return value
  }

  /// Reports what else stands in the line.
  private func endLine(_ state: inout YamlParserState, behind name: String) {
    guard !state.isFirst && !state.isAtDocumentEnd else { return }
    state.reportUnexpected("after \(name)")
    state.skipLine()
  }

  /// A text, an alias or a flow collection. Nil if there is none.
  private func parseInlineValue(_ state: inout YamlParserState) -> YamlValue? {
    switch state.kind {
    case .plainScalar, .singleQuotedScalar, .doubleQuotedScalar, .literalBlockScalar, .foldedBlockScalar:
      return parseScalar(&state)
    case .alias: return parseAlias(&state)
    case .flowMappingStart: return parseFlowMapping(&state)
    case .flowSequenceStart: return parseFlowSequence(&state)
    default: return nil
    }
  }

  private func parseScalar(_ state: inout YamlParserState) -> YamlValue {
    let token = state.token
    let text = token.stringValue ?? token.literal
    state.advance()
    switch token.kind {
    case .singleQuotedScalar: return .scalar(text, .singleQuoted)
    case .doubleQuotedScalar: return .scalar(text, .doubleQuoted)
    case .literalBlockScalar: return .scalar(text, .literal)
    case .foldedBlockScalar: return .scalar(text, .folded)
    default:
      if isReserved(token) {
        let start = token.range.start
        let end = SourcePosition(offset: start.offset + 1, line: start.line, column: start.column + 1)
        state.report(.unexpectedCharacter, "A plain text cannot begin with '\(text.prefix(1))'", at: SourceRange(start: start, end: end))
      }
      return ["~", "null", "Null", "NULL"].contains(text) ? .null : .scalar(text, .plain)
    }
  }

  /// Whether a plain text begins with a sign that YAML keeps for something else.
  private func isReserved(_ token: YamlToken) -> Bool {
    switch token.literal.utf8.first {
    case UInt8(ascii: "|"), UInt8(ascii: ">"), UInt8(ascii: "&"), UInt8(ascii: "*"), UInt8(ascii: "@"), UInt8(ascii: "`"), UInt8(ascii: ","): true
    // At the beginning of a line it is allowed. The lexer looks whether it begins a directive.
    case UInt8(ascii: "%"): token.range.start.column > 0
    // A list with "-" cannot stand in brackets.
    case UInt8(ascii: "-"): token.literal.utf8.dropFirst().first.map { " \t\r\n".utf8.contains($0) } == true
    default: false
    }
  }

  private func reportDepth(_ state: inout YamlParserState) {
    state.report(.depthLimitExceeded, "Nesting depth exceeds maximum of \(Self.maxDepth)")
  }

  // MARK: - Block collections

  /// `parent` is the column of the collection around this one.
  private func parseBlockMapping(_ state: inout YamlParserState, in parent: Int) -> YamlValue {
    state.depth += 1
    defer { state.depth -= 1 }

    var pairs: [(key: String, value: YamlValue)] = []
    let column = state.column
    repeat {
      if !state.isAtKey { state.report(.expectedMappingValue, "Expected ':' after a key") }
      let key = parseKey(&state)
      if state.kind == .mappingValue { state.advance() }
      pairs.append((key: key, value: parseValue(&state, at: column, .value)))
    } while goToEntry(&state, at: column, in: parent, of: "block mapping") { $0.canBeKey }
    return .mapping(pairs)
  }

  private func parseBlockSequence(_ state: inout YamlParserState, in parent: Int) -> YamlValue {
    state.depth += 1
    defer { state.depth -= 1 }

    var items: [YamlValue] = []
    let column = state.column
    repeat {
      state.advance() // skip -
      items.append(parseValue(&state, at: column, .entry))
    } while goToEntry(&state, at: column, in: parent, of: "block sequence") { $0.kind == .sequenceEntry }
    return .sequence(items)
  }

  /// Goes to the next entry of the collection at `column`. False if there is none.
  /// Lines that do not fit are left out. However many there are, they give one error.
  private func goToEntry(
    _ state: inout YamlParserState, at column: Int, in parent: Int, of name: String, isEntry: (YamlParserState) -> Bool
  ) -> Bool {
    var isReported = false
    while !state.isAtDocumentEnd && state.column >= column {
      if state.column == column {
        if isEntry(state) { return true }
        // A list right below its key ends with the next key.
        if parent == column { return false }
      }
      if !isReported {
        if state.column > column {
          state.report(.invalidIndentation, "Unexpected indentation in \(name)")
        } else {
          state.reportUnexpected("in \(name)")
        }
      }
      isReported = true
      state.skipLine()
    }
    return false
  }

  /// The text of the key that stands here.
  private func parseKey(_ state: inout YamlParserState) -> String {
    var names: [String] = []
    while state.kind == .anchor { names.append(parseAnchor(&state)) }

    let token = state.token
    var text = token.stringValue ?? token.literal
    _ = parseAnchored(&state, as: names) { state in
      guard token.kind == .alias else { return parseScalar(&state) }
      let value = parseAlias(&state)
      if case .alias(_, .scalar(let resolved, _)) = value {
        text = resolved
      } else {
        text = token.literal
        if case .alias = value { state.report(.unexpectedToken, "Alias \(token.literal) is no text, so it cannot be a key", at: token.range) }
      }
      return value
    }
    return text
  }

  // MARK: - Flow collections

  private func parseFlowMapping(_ state: inout YamlParserState) -> YamlValue {
    var pairs: [(key: String, value: YamlValue)] = []
    parseFlowCollection(&state, until: .flowMappingEnd, of: "flow mapping") { state in
      guard state.canBeKey else { return false }
      pairs.append(parseFlowPair(&state))
      return true
    }
    return .mapping(pairs)
  }

  private func parseFlowSequence(_ state: inout YamlParserState) -> YamlValue {
    var items: [YamlValue] = []
    parseFlowCollection(&state, until: .flowSequenceEnd, of: "flow sequence") { state in
      if state.isAtKey {
        // In [a: 1], the pair is a mapping of its own.
        state.depth += 1
        items.append(.mapping([parseFlowPair(&state)]))
        state.depth -= 1
      } else if let item = parseFlowValue(&state) {
        items.append(item)
      } else {
        return false
      }
      return true
    }
    return .sequence(items)
  }

  /// Reads a flow collection. `parseEntry` reads one entry, and returns false if none can begin there.
  /// Only the first mistake gives an error, as the next ones can come from it.
  private func parseFlowCollection(
    _ state: inout YamlParserState, until end: YamlTokenKind, of name: String, parseEntry: (inout YamlParserState) -> Bool
  ) {
    state.depth += 1
    state.brackets.append(end)
    defer {
      state.depth -= 1
      state.brackets.removeLast()
    }
    var isReported = false
    func report(_ state: inout YamlParserState) {
      if !isReported { state.reportUnexpected("in \(name)") }
      isReported = true
    }

    state.advance() // skip the opening bracket
    var isBehindEntry = false
    while state.kind != end {
      if state.isAtDocumentEnd || state.brackets.contains(state.kind) {
        report(&state) // The closing bracket is missing.
        return
      }
      if state.kind == .comma {
        if !isBehindEntry { report(&state) }
        isBehindEntry = false
        state.advance()
        continue
      }
      if isBehindEntry { report(&state) } // The comma is missing.
      isBehindEntry = parseEntry(&state)
      if !isBehindEntry {
        report(&state)
        repeat { state.skip() } while !state.isAtDocumentEnd && ![.comma, .flowMappingEnd, .flowSequenceEnd].contains(state.kind)
      }
    }
    state.advance()
  }

  private func parseFlowPair(_ state: inout YamlParserState) -> (key: String, value: YamlValue) {
    let key = parseKey(&state)
    guard state.kind == .mappingValue else { return (key, .null) }
    state.advance()
    return (key, parseFlowValue(&state) ?? .null)
  }

  /// A value in brackets. Nil if none can begin here.
  private func parseFlowValue(_ state: inout YamlParserState) -> YamlValue? {
    guard state.canBeginValue else { return nil }
    guard state.depth < Self.maxDepth else {
      reportDepth(&state)
      state.skip()
      return .null
    }
    var names: [String] = []
    while state.kind == .anchor { names.append(parseAnchor(&state)) }
    return parseAnchored(&state, as: names) { parseInlineValue(&$0) ?? .null }
  }

  // MARK: - Anchors and Aliases

  private func parseAnchor(_ state: inout YamlParserState) -> String {
    defer { state.advance() }
    return state.token.stringValue ?? ""
  }

  /// Reads a value, and keeps it for its anchors. There can be any number of them.
  private func parseAnchored(_ state: inout YamlParserState, as names: [String], parse: (inout YamlParserState) -> YamlValue) -> YamlValue {
    let outerDeepest = state.deepest
    state.deepest = state.depth
    let value = parse(&state)
    for name in names { state.anchors[name] = (value, levels: state.deepest - state.depth) }
    state.deepest = max(state.deepest, outerDeepest)
    return value
  }

  private func parseAlias(_ state: inout YamlParserState) -> YamlValue {
    let name = state.token.stringValue ?? ""
    let range = state.token.range
    state.advance()
    guard let (resolved, levels) = state.anchors[name] else {
      state.report(.undefinedAlias, "Undefined alias: *\(name)", at: range)
      return .null
    }
    let depth = state.depth + 1 + levels
    guard depth <= Self.maxResolvedDepth else {
      state.report(.depthLimitExceeded, "Alias *\(name) makes the document more than \(Self.maxResolvedDepth) levels deep", at: range)
      return .null
    }
    state.deepest = depth
    return .alias(name: name, resolved: resolved)
  }
}
