import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into a `FlowchartDiagram` AST.
///
/// The parser expects tokens produced by `MermaidLexer` for a `flowchart` or `graph`
/// diagram. It recognises node definitions, edges (solid/dotted/thick), subgraphs,
/// chaining (`A --> B --> C`), and produces structured diagnostics for invalid input.
public struct FlowchartParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into a `FlowchartDiagram`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic ranges).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (FlowchartDiagram?, DiagnosticCollection) {
    var parser = FlowchartParserState(tokens: tokens, source: source)
    let diagram = parser.parseDiagram()
    if parser.subgraphIds.isDisjoint(with: parser.allNodes.keys) { return (diagram, parser.diagnostics) }

    // An edge names a subgraph that comes later in the text, and it was taken for a node. Now the subgraphs are known.
    var secondParser = FlowchartParserState(tokens: tokens, source: source, subgraphIds: parser.subgraphIds)
    return (secondParser.parseDiagram(), secondParser.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct FlowchartParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()
  let stack = StackLimit()

  // Flat collection of all nodes keyed by ID.
  var allNodes: [String: FlowchartNode] = [:]
  var allNodeIds = NodeIDs()

  /// The IDs of all subgraphs found so far. An edge that names one goes to the subgraph.
  var subgraphIds: Set<String>
  /// The IDs of all edges found so far. An `@{ … }` behind one is about the edge.
  var edgeIds: Set<String> = []

  /// Where the last search for the end of an arrow text stopped without a result, for each kind of line.
  var noArrowEndBefore: [FlowchartEdgeStyle: Int] = [:]

  // Collected styling/interaction statements.
  var styleDefinitions: [StyleDefinition] = []
  var classApplications: [ClassApplication] = []
  var linkStyles: [LinkStyle] = []
  var clickActions: [ClickAction] = []

  var accessibilityTitle: String?
  var accessibilityDescription: String?

  init(tokens: [MermaidToken], source: String, subgraphIds: Set<String> = []) {
    self.tokens = tokens.endingWithEOF
    self.source = source
    self.subgraphIds = subgraphIds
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

  // MARK: - Top-level diagram

  mutating func parseDiagram() -> FlowchartDiagram? {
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

    // Expect flowchart/graph keyword
    let isFlowchartKeyword: Bool
    switch current.kind {
    case .kwFlowchart, .kwGraph:
      isFlowchartKeyword = true
    default:
      isFlowchartKeyword = false
    }
    guard isFlowchartKeyword else {
      diagnostics.append(.error(
        "Expected 'flowchart' or 'graph' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance() // consume keyword
    skipTrivia()

    // Parse direction
    let direction = parseDirection()
    skipUnrecognized()
    skipTriviaAndNewlines()

    // Parse body
    var nodeIds = NodeIDs()
    var edges: [FlowchartEdge] = []
    var subgraphs: [FlowchartSubgraph] = []
    var ownDirection: FlowchartDirection? // has no effect outside of a subgraph

    parseBody(nodeIds: &nodeIds, edges: &edges, subgraphs: &subgraphs, direction: &ownDirection, terminator: nil)

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return FlowchartDiagram(
      direction: direction,
      nodes: allNodeIds.inOrder.compactMap { allNodes[$0] },
      edges: edges,
      subgraphs: subgraphs,
      styleDefinitions: styleDefinitions,
      classApplications: classApplications,
      linkStyles: linkStyles,
      clickActions: clickActions,
      range: diagramRange,
      accessibilityTitle: accessibilityTitle,
      accessibilityDescription: accessibilityDescription
    )
  }

  // MARK: - Direction

  mutating func parseDirection() -> FlowchartDirection {
    if case .identifier(let text) = current.kind {
      if let dir = FlowchartDirection(rawValue: text.uppercased()) {
        advance()
        return dir
      } else if let dir = FlowchartDirection(rawValue: text) {
        advance()
        return dir
      }
    }
    // Default direction
    return .TB
  }

  // MARK: - Body parsing

  mutating func parseBody(
    nodeIds: inout NodeIDs,
    edges: inout [FlowchartEdge],
    subgraphs: inout [FlowchartSubgraph],
    direction: inout FlowchartDirection?,
    terminator: MermaidTokenKind?
  ) {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Check for terminator (end keyword for subgraphs)
      if let terminator, current.kind == terminator { break }

      // Check for subgraph
      if case .kwSubgraph = current.kind {
        if let sg = parseSubgraph() {
          subgraphs.append(sg)
        }
        continue
      }

      // Check for end keyword outside subgraph (stray end)
      if case .kwEnd = current.kind {
        if terminator == nil {
          // Stray end at top level
          skipUnrecognized()
          continue
        }
        break
      }

      // Parse style/classDef/class/click/linkStyle statements
      if parseStyleStatement() {
        continue
      }

      if parseAccessibilityStatement() || parseDirectionStatement(&direction) {
        continue
      }

      // Try to parse a statement (node definition or edge chain)
      parseStatement(nodeIds: &nodeIds, edges: &edges)
    }
  }

  /// `accTitle: …`, `accDescr: …` or `accDescr { … }`
  mutating func parseAccessibilityStatement() -> Bool {
    guard let (text, end) = tokens[position...].accessibilityStatement else { return false }
    if current.kind == .kwAccTitle { accessibilityTitle = text } else { accessibilityDescription = text }
    position = end
    return true
  }

  /// `direction LR`
  mutating func parseDirectionStatement(_ direction: inout FlowchartDirection?) -> Bool {
    guard case .kwDirection = current.kind else { return false }
    let start = position
    advance()
    skipTrivia()
    if let text = parseName(), let newDirection = FlowchartDirection(rawValue: text.uppercased()) {
      direction = newDirection
    } else {
      position = start
    }
    skipUnrecognized()
    return true
  }

  // MARK: - Statement parsing (node/edge chains)

  mutating func parseStatement(
    nodeIds: inout NodeIDs,
    edges: inout [FlowchartEdge]
  ) {
    let reported = diagnostics.count

    // Parse left-hand side node(s)
    var leftNodes = parseNodeGroup()
    if leftNodes.isEmpty {
      skipUnrecognized()
      return
    }

    register(leftNodes, in: &nodeIds)

    // Check for arrow → chain
    while !isAtEnd && !isEndOfStatement() {
      skipTrivia()
      if isAtEnd || isEndOfStatement() { break }

      guard let arrow = tryParseArrow() else {
        // Not an arrow — done with this statement
        break
      }

      skipTrivia()

      // Parse right-hand side node(s)
      let rightNodes = parseNodeGroup()
      if rightNodes.isEmpty {
        // Dangling arrow
        diagnostics.append(.error(
          "Expected target node after arrow",
          at: arrow.range,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
        break
      }

      register(rightNodes, in: &nodeIds)
      if let id = arrow.id { edgeIds.insert(id) }

      // Create edges for all left × right combinations. An ID belongs to one of them only.
      for left in leftNodes {
        for right in rightNodes {
          let isNamed = left == leftNodes.last && right == rightNodes.first
          let edgeRange = SourceRange(start: left.range.start, end: right.range.end)
          let edge = FlowchartEdge(
            from: left.id,
            to: right.id,
            label: arrow.label,
            style: arrow.style,
            startMarker: arrow.startMarker,
            endMarker: arrow.endMarker,
            edgeId: isNamed ? arrow.id : nil,
            range: edgeRange
          )
          edges.append(edge)
        }
      }

      // For chaining: the right side becomes the left side for the next arrow
      leftNodes = rightNodes
    }

    // Consume rest of line. An error covers the whole statement.
    if diagnostics.all[reported...].contains(where: { $0.severity == .error }) { skipToEndOfLine() } else { skipUnrecognized() }
  }

  // MARK: - Node group (handles & operator)

  mutating func parseNodeGroup() -> [FlowchartNode] {
    var nodes: [FlowchartNode] = []

    guard let first = tryParseNode() else { return [] }
    nodes.append(first)

    while !isAtEnd {
      skipTrivia()
      if case .ampersand = current.kind {
        advance()
        skipTrivia()
        if let node = tryParseNode() {
          nodes.append(node)
        } else {
          break
        }
      } else {
        break
      }
    }

    return nodes
  }

  // MARK: - Node parsing

  /// Nil if there is no node, and also for `id@{ … }` with the ID of an edge.
  mutating func tryParseNode() -> FlowchartNode? {
    skipTrivia()
    let startPos = current.range.start
    guard let id = parseName() else { return nil }

    var (shape, label) = parseShape(ofNode: id)
    var styleClasses = parseStyleClasses()
    if case .at = current.kind, peek(ahead: 1)?.kind == .braceOpen {
      let properties = parseProperties(ofNode: id)
      if edgeIds.contains(id) { return nil }
      shape = properties.shape ?? shape
      label = properties.label ?? label
      styleClasses += parseStyleClasses()
    }
    let range = SourceRange(start: startPos, end: tokens[position - 1].range.end)
    return FlowchartNode(id: id, label: label, shape: shape, styleClasses: styleClasses, range: range)
  }

  /// A name reaches up to a blank, a bracket, an arrow or `:::`. So `A`, `1`, `a.b`, `src/main` and `std::string` are names.
  mutating func parseName() -> String? {
    switch current.kind {
    case .identifier, .integerLiteral, .floatLiteral, .kwDefault: break
    default: return nil
    }
    var name = advance().lexeme
    while continuesName { name += advance().lexeme }
    return name
  }

  /// Whether the current token, directly behind a part of a name, belongs to the name too.
  var continuesName: Bool {
    switch current.kind {
    case .colon: !isAtStyleSeparator
    case .ampersand: peek(ahead: 1)?.isPartOfName ?? false // `R&D` is a name, `R & D` are two
    default: current.isPartOfName
    }
  }

  /// `:::`
  var isAtStyleSeparator: Bool { (0..<3).allSatisfy { peek(ahead: $0)?.kind == .colon } }

  /// Any number of `:::name` directly behind a node.
  mutating func parseStyleClasses() -> [String] {
    var names: [String] = []
    while isAtStyleSeparator {
      let start = position
      position += 3
      guard let name = parseName() else {
        position = start
        break
      }
      names.append(name)
    }
    return names
  }

  /// The shapes that the bracket at the current position can open, each with the text that closes it.
  var openedShapes: [(close: String, shape: FlowchartNodeShape)] {
    switch current.kind {
    case .bracketOpen: [("]", .rectangle)]
    case .parenOpen: [(")", .roundedRect)]
    case .braceOpen: [("}", .rhombus)]
    case .parenBracketOpen: [("])", .stadium)]
    case .doubleBracketOpen: [("]]", .subroutine)]
    case .bracketParenOpen: [(")]", .cylinder)]
    case .doubleParenOpen: [("))", .circle)]
    case .tripleParenOpen: [(")))", .doubleCircle)]
    case .doubleBraceOpen: [("}}", .hexagon)]
    case .angleBracketOpen: [("]", .asymmetric)]
    case .slashBracketOpen: [("/]", .parallelogram), ("\\]", .trapezoid)]
    case .backslashBracketOpen: [("\\]", .parallelogramAlt), ("/]", .trapezoidAlt)]
    case .ellipseOpen: [("-)", .ellipse)]
    default: []
    }
  }

  mutating func parseShape(ofNode id: String) -> (FlowchartNodeShape, String?) {
    let shapes = openedShapes
    guard let first = shapes.first, let closer = first.close.last else { return (.default, nil) }
    let opener: Character = closer == "]" ? "[" : closer == ")" ? "(" : "{"
    let opening = advance()

    var label = ""
    var openBrackets = 0
    // Where the label ends if a bracket in it has no partner.
    var firstEnd: (position: Int, shape: FlowchartNodeShape, label: String)?

    while !isAtEnd, current.kind != .newline {
      if firstEnd != nil, current.separatesNodes { break }
      let token = advance()
      label += token.lexeme
      if token.isString { continue }
      for character in token.lexeme { openBrackets += character == opener ? 1 : character == closer ? -1 : 0 }
      // The lexer joins brackets, so `)]` can end a rectangle whose text ends with `)`.
      guard let match = shapes.first(where: { label.hasSuffix($0.close) }) else { continue }
      let isLast = openBrackets + match.close.count(where: { $0 == closer }) <= 0
      guard isLast || firstEnd == nil else { continue }
      let text = String(label.dropLast(match.close.count))
      if isLast { return (match.shape, text) }
      firstEnd = (position, match.shape, text)
    }

    if let firstEnd {
      position = firstEnd.position
      return (firstEnd.shape, firstEnd.label)
    }
    diagnostics.append(.error(
      "The label of '\(id)' is not closed; expected '\(first.close)'",
      at: opening.range,
      code: MermaidDiagnosticCode.syntaxError.rawValue
    ))
    return (first.shape, label.isEmpty ? nil : label)
  }

  /// `@{ shape: name, label: "Text" }`. A comma or a line break ends an entry.
  mutating func parseProperties(ofNode id: String) -> (shape: FlowchartNodeShape?, label: String?) {
    let opening = advance()
    advance() // consume {
    var shape: FlowchartNodeShape?
    var label: String?

    while !isAtEnd, current.kind != .braceClose {
      let start = position
      while !isAtEnd, ![.comma, .newline, .braceClose].contains(current.kind) { advance() }
      let entry = tokens[start..<position]
      if current.kind != .braceClose { advance() }

      let parts = entry.map(\.lexeme).joined().split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      switch (parts.first, parts.last) {
      case ("label", let text?):
        label = stripQuotes(text)
      case ("shape", let name?):
        shape = FlowchartNodeShape(name: name)
        if shape == nil {
          shape = .rectangle
          diagnostics.append(.warning(
            "Shape '\(name)' is not supported; a rectangle takes its place",
            at: entry.content?.range ?? opening.range,
            code: MermaidDiagnosticCode.unexpectedToken.rawValue
          ))
        }
      default:
        diagnostics.warnUnrecognized(entry)
      }
    }

    if isAtEnd {
      diagnostics.append(.error(
        "The '@{' of '\(id)' is not closed; expected '}'",
        at: opening.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    } else {
      advance() // consume }
    }
    return (shape, label)
  }

  // MARK: - Arrow parsing

  struct Arrow {
    let style: FlowchartEdgeStyle
    var startMarker: FlowchartEdgeMarker
    var endMarker: FlowchartEdgeMarker
    /// True for `--`, `==` and `-.`: a text comes next, and then a second arrow that ends it.
    let opensText: Bool
    var id: String?
    var label: String?
    var range: SourceRange

    init?(_ token: MermaidToken) {
      guard case .arrow(let lexeme) = token.kind else { return nil }
      func marker(_ head: Character?) -> FlowchartEdgeMarker {
        switch head {
        case "<", ">": .arrow
        case "o": .circle
        case "x": .cross
        default: .none
        }
      }
      style = lexeme.contains(".") ? .dotted : lexeme.contains("=") ? .thick : lexeme.contains("~") ? .invisible : .solid
      startMarker = marker(lexeme.first)
      endMarker = marker(lexeme.last)
      let line = startMarker == .none ? lexeme[...] : lexeme.dropFirst()
      opensText = line == "--" || line == "==" || line.last == "."
      range = token.range
    }
  }

  /// An arrow with its text, which stands inside of it or behind it: `-- text -->` or `-->|text|`.
  mutating func tryParseArrow() -> Arrow? {
    let id = parseEdgeId()
    guard var arrow = Arrow(current) else { return nil }
    let opening = advance()
    arrow.id = id

    if arrow.opensText {
      if let end = endOfArrowText(arrow.style), let closing = Arrow(tokens[end]) {
        let text = tokens[position..<end].map(\.lexeme).joined().trimmingCharacters(in: .whitespaces)
        arrow.label = text.isEmpty ? nil : text
        if arrow.startMarker == .none { arrow.startMarker = closing.startMarker }
        arrow.endMarker = closing.endMarker
        arrow.range = SourceRange(start: opening.range.start, end: closing.range.end)
        position = end + 1
      } else {
        let missing = arrow.style == .thick ? "==>" : arrow.style == .dotted ? ".->" : "-->"
        diagnostics.append(.error(
          "'\(opening.lexeme)' starts an arrow with a text, but no '\(missing)' ends it",
          at: opening.range,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
      }
    }

    arrow.label = tryParsePipeLabel() ?? arrow.label
    return arrow
  }

  /// `id@` directly before an arrow.
  mutating func parseEdgeId() -> String? {
    let start = position
    guard let id = parseName(), current.kind == .at, let next = peek(ahead: 1), Arrow(next) != nil else {
      position = start
      return nil
    }
    advance()
    return id
  }

  /// The position of the next complete arrow of this kind on the line. Everything before it is text.
  mutating func endOfArrowText(_ style: FlowchartEdgeStyle) -> Int? {
    guard position >= noArrowEndBefore[style, default: 0] else { return nil }
    var next = position
    while next < tokens.count, tokens[next].kind != .newline {
      if let arrow = Arrow(tokens[next]), arrow.style == style, !arrow.opensText { return next }
      next += 1
    }
    noArrowEndBefore[style] = next
    return nil
  }

  mutating func tryParsePipeLabel() -> String? {
    skipTrivia()
    guard case .pipe = current.kind else { return nil }
    advance() // consume opening |

    var labelParts: [String] = []
    while !isAtEnd {
      if case .pipe = current.kind {
        advance() // consume closing |
        skipTrivia()
        return labelParts.joined().trimmingCharacters(in: .whitespaces)
      }
      if case .newline = current.kind { break }
      labelParts.append(current.lexeme)
      advance()
    }

    return labelParts.isEmpty ? nil : labelParts.joined()
  }

  // MARK: - Subgraph parsing

  mutating func parseSubgraph() -> FlowchartSubgraph? {
    guard !stack.isReached else {
      position = tokens.skipOverlyDeepBlock(
        at: position, opens: { $0 == .kwSubgraph }, closes: { $0 == .kwEnd }, diagnostics: &diagnostics
      )
      return nil
    }
    let startPos = current.range.start
    advance() // consume 'subgraph'
    skipTrivia()

    let (id, label) = parseSubgraphName(offset: startPos.offset)
    subgraphIds.insert(id)
    skipUnrecognized()

    // Parse subgraph body
    var nodeIds = NodeIDs()
    var edges: [FlowchartEdge] = []
    var subgraphs: [FlowchartSubgraph] = []
    var direction: FlowchartDirection?

    parseBody(nodeIds: &nodeIds, edges: &edges, subgraphs: &subgraphs, direction: &direction, terminator: .kwEnd)

    // Expect end
    if case .kwEnd = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed subgraph '\(id)' started at line \(startPos.line + 1); implicitly closed",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endPos = position > 0 ? tokens[position - 1].range.end : startPos
    let range = SourceRange(start: startPos, end: endPos)

    return FlowchartSubgraph(
      id: id,
      label: label,
      direction: direction,
      nodeIds: nodeIds.inOrder,
      edges: edges,
      subgraphs: subgraphs,
      range: range
    )
  }

  /// `id`, `id [Title]` or `"Title"`. The ID can contain blanks.
  mutating func parseSubgraphName(offset: Int) -> (id: String, label: String?) {
    var name = ""
    while !isEndOfHeader, current.kind != .bracketOpen { name += advance().lexeme }
    name = name.trimmingCharacters(in: .whitespaces)

    let title = stripQuotes(name)
    var label = title == name ? nil : title
    if case .bracketOpen = current.kind { label = parseShape(ofNode: title).1 }
    return title.isEmpty ? ("subgraph_\(offset)", label ?? "") : (title, label)
  }

  var isEndOfHeader: Bool {
    switch current.kind {
    case .newline, .semicolon, .lineComment, .eof: true
    default: false
    }
  }

  // MARK: - Style statement parsing

  /// Returns true if the current token starts a style-related statement that was consumed.
  mutating func parseStyleStatement() -> Bool {
    switch current.kind {
    case .kwClassDef:
      parseClassDefStatement()
      return true
    case .kwStyle:
      parseStyleKeywordStatement()
      return true
    case .kwClass:
      parseClassStatement()
      return true
    case .kwLinkStyle:
      parseLinkStyleStatement()
      return true
    case .kwClick:
      parseClickStatement()
      return true
    default:
      return false
    }
  }

  /// Parse `classDef className fill:#f9f,stroke:#333`
  mutating func parseClassDefStatement() {
    let startPos = current.range.start
    advance() // consume 'classDef'
    skipTrivia()

    // Parse class name
    guard let name = parseName() else {
      skipToEndOfLine()
      return
    }
    skipTrivia()

    // Parse CSS properties
    let properties = parseCSSProperties()

    let endPos = position > 0 ? tokens[position - 1].range.end : startPos
    let range = SourceRange(start: startPos, end: endPos)

    styleDefinitions.append(StyleDefinition(
      name: name,
      properties: properties,
      range: range
    ))

    skipToEndOfLine()
  }

  /// Parse `style nodeId fill:#f9f,stroke:#333`
  mutating func parseStyleKeywordStatement() {
    // We skip the style statement contents for now (best-effort)
    // The AC doc mentions InlineStyle but FlowchartDiagram doesn't have an inlineStyles field.
    // We just skip it.
    skipToEndOfLine()
  }

  /// Parse `class A,B className`
  mutating func parseClassStatement() {
    let startPos = current.range.start
    advance() // consume 'class'
    skipTrivia()

    // Parse comma-separated node IDs followed by a space-separated class name.
    // Format: class nodeId1,nodeId2,...,nodeIdN className
    // The comma-separated list is the node IDs, and the final identifier (after space) is the class name.
    var nodeIdList: [String] = []

    // First, consume the comma-separated node IDs
    while !isAtEnd && !isEndOfStatement() {
      skipTrivia()
      if let id = parseName() {
        nodeIdList.append(id)
        // Check for comma (no space allowed between IDs in the comma list)
        if case .comma = current.kind {
          advance()
        } else {
          // No comma -- we may have more identifiers space-separated
          break
        }
      } else {
        break
      }
    }

    // Try to consume one more identifier as the class name
    skipTrivia()
    if !isAtEnd && !isEndOfStatement() {
      if let className = parseName() {
        nodeIdList.append(className)
      }
    }

    // The last identifier we parsed is the class name
    guard nodeIdList.count >= 2 else {
      skipToEndOfLine()
      return
    }

    let className = nodeIdList.removeLast()

    let endPos = position > 0 ? tokens[position - 1].range.end : startPos
    let range = SourceRange(start: startPos, end: endPos)

    classApplications.append(ClassApplication(
      nodeIds: nodeIdList,
      className: className,
      range: range
    ))

    skipToEndOfLine()
  }

  /// Parse `linkStyle 0 stroke:#ff3,stroke-width:4px`
  /// Also: `linkStyle default stroke:#ff3` and `linkStyle 0,1,2 stroke:#ff3`
  mutating func parseLinkStyleStatement() {
    let startPos = current.range.start
    advance() // consume 'linkStyle'
    skipTrivia()

    // Parse target: integer index, comma-separated indices, or 'default'
    var targets: [LinkStyleTarget] = []

    if case .kwDefault = current.kind {
      targets.append(.defaultStyle)
      advance()
    } else if case .identifier(let text) = current.kind, text == "default" {
      targets.append(.defaultStyle)
      advance()
    } else {
      // Parse comma-separated integer indices
      while !isAtEnd && !isEndOfStatement() {
        skipTrivia()
        if case .integerLiteral(let numStr) = current.kind, let idx = Int(numStr) {
          targets.append(.index(idx))
          advance()
          skipTrivia()
          if case .comma = current.kind {
            advance()
          } else {
            break
          }
        } else {
          break
        }
      }
    }

    skipTrivia()

    // Parse CSS properties
    let properties = parseCSSProperties()

    let endPos = position > 0 ? tokens[position - 1].range.end : startPos
    let range = SourceRange(start: startPos, end: endPos)

    // Create a LinkStyle for each target
    for target in targets {
      linkStyles.append(LinkStyle(
        target: target,
        properties: properties,
        range: range
      ))
    }

    skipToEndOfLine()
  }

  /// Parse `click A "https://example.com" "Tooltip text"`
  /// or `click A callback "Tooltip text"`
  mutating func parseClickStatement() {
    let startPos = current.range.start
    advance() // consume 'click'
    skipTrivia()

    // Parse node ID
    guard let nodeId = parseName() else {
      skipToEndOfLine()
      return
    }
    skipTrivia()

    // Parse action: either a quoted URL or a callback identifier
    var action: ClickActionType?
    var tooltip: String?

    if case .stringLiteral(let text) = current.kind {
      // URL
      action = .url(stripQuotes(text))
      advance()
      skipTrivia()
      // Optional tooltip
      if case .stringLiteral(let ttText) = current.kind {
        tooltip = stripQuotes(ttText)
        advance()
      }
    } else if let callbackName = parseName() {
      // Callback
      action = .callback(callbackName)
      skipTrivia()
      // Optional tooltip
      if case .stringLiteral(let ttText) = current.kind {
        tooltip = stripQuotes(ttText)
        advance()
      }
    }

    if let action = action {
      let endPos = position > 0 ? tokens[position - 1].range.end : startPos
      let range = SourceRange(start: startPos, end: endPos)

      clickActions.append(ClickAction(
        nodeId: nodeId,
        action: action,
        tooltip: tooltip,
        range: range
      ))
    }

    skipToEndOfLine()
  }

  /// Parse CSS property pairs like `fill:#f9f,stroke:#333`.
  /// Returns a dictionary of property key-value pairs.
  mutating func parseCSSProperties() -> [String: String] {
    var properties: [String: String] = [:]

    // Collect the rest of the line as property text
    var propertyText = ""
    while !isAtEnd {
      switch current.kind {
      case .newline, .semicolon, .eof:
        break
      default:
        propertyText += current.lexeme
        advance()
        continue
      }
      break
    }

    // Parse "key:value,key:value" format
    let trimmed = propertyText.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return properties }

    let pairs = trimmed.split(separator: ",")
    for pair in pairs {
      let parts = pair.split(separator: ":", maxSplits: 1)
      if parts.count == 2 {
        let key = parts[0].trimmingCharacters(in: .whitespaces)
        let value = parts[1].trimmingCharacters(in: .whitespaces)
        properties[key] = value
      }
    }

    return properties
  }

  // MARK: - Helpers

  /// Adds nodes to the diagram and to the subgraph around them. The name of a subgraph is not a node.
  mutating func register(_ nodes: [FlowchartNode], in nodeIds: inout NodeIDs) {
    for node in nodes {
      if subgraphIds.contains(node.id) {
        classApplications += node.styleClasses.map { ClassApplication(nodeIds: [node.id], className: $0, range: node.range) }
        continue
      }
      registerNode(node)
      nodeIds.insert(node.id)
    }
  }

  mutating func registerNode(_ node: FlowchartNode) {
    guard let known = allNodes[node.id] else {
      allNodes[node.id] = node
      allNodeIds.insert(node.id)
      return
    }
    // The last shape and the last label win. A bare name, as in an edge, has neither.
    allNodes[node.id] = FlowchartNode(
      id: node.id,
      label: node.label ?? known.label,
      shape: node.shape == .default ? known.shape : node.shape,
      styleClasses: known.styleClasses + node.styleClasses.filter { !known.styleClasses.contains($0) },
      range: node.shape == .default && node.label == nil ? known.range : node.range
    )
  }

  func isEndOfStatement() -> Bool {
    switch current.kind {
    case .newline, .semicolon, .eof:
      return true
    case .kwEnd, .kwSubgraph:
      return true
    default:
      return false
    }
  }

  /// Skips the rest of the statement, and warns if that leaves something out.
  mutating func skipUnrecognized() {
    let first = position
    skipToEndOfLine()
    diagnostics.warnUnrecognized(tokens[first..<position])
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

  /// The text of `"text"` or `"`text`"`.
  func stripQuotes(_ s: String) -> String {
    for quote in ["\"`", "\""] where s.count >= 2 * quote.count {
      if s.hasPrefix(quote), s.hasSuffix(String(quote.reversed())) {
        return String(s.dropFirst(quote.count).dropLast(quote.count))
      }
    }
    return s
  }
}

/// The IDs of nodes, each once, in the order of their first use.
private struct NodeIDs {
  private(set) var inOrder: [String] = []
  private var known: Set<String> = []

  mutating func insert(_ id: String) {
    if known.insert(id).inserted { inOrder.append(id) }
  }
}

private extension MermaidToken {
  var isString: Bool {
    switch kind {
    case .stringLiteral, .markdownStringLiteral: true
    default: false
    }
  }

  /// Whether another node can come next.
  var separatesNodes: Bool {
    switch kind {
    case .arrow, .ampersand, .semicolon: true
    default: false
    }
  }

  /// Whether this token can be a part of a name.
  var isPartOfName: Bool {
    switch kind {
    case .integerLiteral, .floatLiteral, .colorLiteral, .minus, .plus, .asterisk, .hash, .dollar: true
    case .unknown: lexeme != "<"
    case .arrow: false
    default: lexeme.unicodeScalars.first.map { $0 == "_" || $0.properties.isAlphabetic } ?? false // a word, also a keyword
    }
  }
}
