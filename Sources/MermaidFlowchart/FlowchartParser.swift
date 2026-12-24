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
    return (diagram, parser.diagnostics)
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

  /// Where the last search for the end of an arrow text stopped without a result, for each kind of line.
  var noArrowEndBefore: [FlowchartEdgeStyle: Int] = [:]

  // Collected styling/interaction statements.
  var styleDefinitions: [StyleDefinition] = []
  var classApplications: [ClassApplication] = []
  var linkStyles: [LinkStyle] = []
  var clickActions: [ClickAction] = []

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

    // Skip to next newline
    skipToEndOfLine()
    skipTriviaAndNewlines()

    // Parse body
    var nodeIds: [String] = []
    var edges: [FlowchartEdge] = []
    var subgraphs: [FlowchartSubgraph] = []

    parseBody(nodeIds: &nodeIds, edges: &edges, subgraphs: &subgraphs, terminator: nil)

    // Collect all nodes (flat model)
    let allNodesList = Array(allNodes.values).sorted { $0.range.start.offset < $1.range.start.offset }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return FlowchartDiagram(
      direction: direction,
      nodes: allNodesList,
      edges: edges,
      subgraphs: subgraphs,
      styleDefinitions: styleDefinitions,
      classApplications: classApplications,
      linkStyles: linkStyles,
      clickActions: clickActions,
      range: diagramRange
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
    nodeIds: inout [String],
    edges: inout [FlowchartEdge],
    subgraphs: inout [FlowchartSubgraph],
    terminator: MermaidTokenKind?
  ) {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Check for terminator (end keyword for subgraphs)
      if let term = terminator {
        if tokenKindMatches(current.kind, term) {
          break
        }
      }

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
          // Stray end at top level — skip
          advance()
          continue
        }
        break
      }

      // Parse style/classDef/class/click/linkStyle statements
      if parseStyleStatement() {
        continue
      }

      // Skip accTitle/accDescr statements
      if isAccessibilityStatement() {
        skipToEndOfLine()
        continue
      }

      // Skip direction statement inside body
      if case .kwDirection = current.kind {
        advance()
        skipTrivia()
        // consume direction value
        if case .identifier = current.kind { advance() }
        skipToEndOfLine()
        continue
      }

      // Try to parse a statement (node definition or edge chain)
      parseStatement(nodeIds: &nodeIds, edges: &edges)
    }
  }

  // MARK: - Statement parsing (node/edge chains)

  mutating func parseStatement(
    nodeIds: inout [String],
    edges: inout [FlowchartEdge]
  ) {
    let stmtStart = position

    // Parse left-hand side node(s)
    var leftNodes = parseNodeGroup()
    if leftNodes.isEmpty {
      // Could not parse anything meaningful — skip to next line for error recovery
      if position == stmtStart {
        skipToEndOfLine()
      }
      return
    }

    // Register nodes
    for node in leftNodes {
      registerNode(node)
      if !nodeIds.contains(node.id) {
        nodeIds.append(node.id)
      }
    }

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

      for node in rightNodes {
        registerNode(node)
        if !nodeIds.contains(node.id) {
          nodeIds.append(node.id)
        }
      }

      // Create edges for all left × right combinations
      for left in leftNodes {
        for right in rightNodes {
          let edgeRange = SourceRange(start: left.range.start, end: right.range.end)
          let edge = FlowchartEdge(
            from: left.id,
            to: right.id,
            label: arrow.label,
            style: arrow.style,
            startMarker: arrow.startMarker,
            endMarker: arrow.endMarker,
            range: edgeRange
          )
          edges.append(edge)
        }
      }

      // For chaining: the right side becomes the left side for the next arrow
      leftNodes = rightNodes
    }

    // Consume rest of line
    skipToEndOfLine()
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

  mutating func tryParseNode() -> FlowchartNode? {
    skipTrivia()
    guard !isAtEnd else { return nil }

    // Must start with an identifier
    guard case .identifier(let id) = current.kind else { return nil }

    let startPos = current.range.start
    advance()

    // Check for shape bracket
    let (shape, label) = parseNodeShape()

    let endPos = position > 0 ? tokens[position - 1].range.end : startPos
    let range = SourceRange(start: startPos, end: endPos)

    return FlowchartNode(id: id, label: label, shape: shape, range: range)
  }

  mutating func parseNodeShape() -> (FlowchartNodeShape, String?) {
    guard !isAtEnd else { return (.default, nil) }

    switch current.kind {
      // [Label] → rectangle
    case .bracketOpen:
      return parseDelimitedLabel(.bracketClose, shape: .rectangle)

      // (Label) → rounded rect
    case .parenOpen:
      return parseDelimitedLabel(.parenClose, shape: .roundedRect)

      // {Label} → rhombus/diamond
    case .braceOpen:
      return parseDelimitedLabel(.braceClose, shape: .rhombus)

      // ([Label]) → stadium
    case .parenBracketOpen:
      return parseDelimitedLabel(.parenBracketClose, shape: .stadium)

      // [[Label]] → subroutine
    case .doubleBracketOpen:
      return parseDelimitedLabel(.doubleBracketClose, shape: .subroutine)

      // [(Label)] → cylinder
    case .bracketParenOpen:
      return parseDelimitedLabel(.bracketParenClose, shape: .cylinder)

      // ((Label)) → circle
    case .doubleParenOpen:
      return parseDelimitedLabel(.doubleParenClose, shape: .circle)

      // (((Label))) → double circle
    case .tripleParenOpen:
      return parseDelimitedLabel(.tripleParenClose, shape: .doubleCircle)

      // {{Label}} → hexagon
    case .doubleBraceOpen:
      return parseDelimitedLabel(.doubleBraceClose, shape: .hexagon)

      // >Label] → asymmetric
    case .angleBracketOpen:
      return parseDelimitedLabel(.bracketClose, shape: .asymmetric)

      // [/Label/] → parallelogram
    case .slashBracketOpen:
      return parseDelimitedLabel(.slashBracketClose, shape: .parallelogram)

      // [\Label\] → parallelogram alt
    case .backslashBracketOpen:
      return parseDelimitedLabel(.backslashBracketClose, shape: .parallelogramAlt)

      // [/Label\] → trapezoid
      // [\Label/] → trapezoid alt
      // These are tricky because the lexer produces slashBracketOpen + ... + backslashBracketClose
      // and backslashBracketOpen + ... + slashBracketClose respectively.
      // We handle them in the same branch as parallelogram since they use the same open tokens.

      // (-Label-) → ellipse
      // The lexer produces ellipseOpen but may not produce ellipseClose.
      // The close is `-)`  which may appear as .minus + .parenClose.
    case .ellipseOpen:
      return parseEllipseLabel()

    default:
      return (.default, nil)
    }
  }

  /// Parse ellipse label: consumes tokens after `(-` until `-)`  is found.
  /// The closing sequence may be either a single `.ellipseClose` token or `.minus` + `.parenClose`.
  mutating func parseEllipseLabel() -> (FlowchartNodeShape, String?) {
    advance() // consume opening `(-`

    var labelParts: [String] = []

    while !isAtEnd {
      // Check for ellipseClose token first
      if case .ellipseClose = current.kind {
        advance()
        let label = labelParts.joined()
        return (.ellipse, label)
      }
      // Check for `-)`  as two tokens: .minus followed by .parenClose
      if case .minus = current.kind {
        if let next = peek(ahead: 1), case .parenClose = next.kind {
          advance() // consume minus
          advance() // consume parenClose
          let label = labelParts.joined()
          return (.ellipse, label)
        }
      }
      if case .newline = current.kind { break }
      labelParts.append(current.lexeme)
      advance()
    }

    let label = labelParts.joined()
    return (.ellipse, label.isEmpty ? nil : label)
  }

  mutating func parseDelimitedLabel(_ closeKind: MermaidTokenKind, shape: FlowchartNodeShape) -> (FlowchartNodeShape, String?) {
    advance() // consume opening delimiter

    var labelParts: [String] = []

    while !isAtEnd {
      if tokenKindMatches(current.kind, closeKind) {
        advance() // consume closing delimiter
        let label = labelParts.joined()
        return (shape, label)
      }
      if case .newline = current.kind {
        // Unclosed — break out
        break
      }
      labelParts.append(current.lexeme)
      advance()
    }

    // Unclosed bracket — best effort
    let label = labelParts.joined()
    return (shape, label.isEmpty ? nil : label)
  }

  // MARK: - Arrow parsing

  struct Arrow {
    let style: FlowchartEdgeStyle
    var startMarker: FlowchartEdgeMarker
    var endMarker: FlowchartEdgeMarker
    /// True for `--`, `==` and `-.`: a text comes next, and then a second arrow that ends it.
    let opensText: Bool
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
    guard var arrow = Arrow(current) else { return nil }
    let opening = advance()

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

    // Parse subgraph ID and optional title
    var id = "subgraph_\(startPos.offset)"
    var label: String?

    // The next identifier is the subgraph ID
    if case .identifier(let text) = current.kind {
      id = text
      advance()
      skipTrivia()

      // Check for [Title]
      if case .bracketOpen = current.kind {
        advance()
        var titleParts: [String] = []
        while !isAtEnd {
          if case .bracketClose = current.kind {
            advance()
            break
          }
          if case .newline = current.kind { break }
          titleParts.append(current.lexeme)
          advance()
        }
        label = titleParts.joined()
      }
    } else if case .stringLiteral(let text) = current.kind {
      // subgraph "Title"
      id = stripQuotes(text)
      label = id
      advance()
    }

    skipToEndOfLine()
    skipTriviaAndNewlines()

    // Check for direction inside subgraph
    var direction: FlowchartDirection?
    if case .kwDirection = current.kind {
      advance()
      skipTrivia()
      if case .identifier(let dirText) = current.kind {
        direction = FlowchartDirection(rawValue: dirText.uppercased()) ?? FlowchartDirection(rawValue: dirText)
        advance()
      }
      skipToEndOfLine()
      skipTriviaAndNewlines()
    }

    // Parse subgraph body
    var nodeIds: [String] = []
    var edges: [FlowchartEdge] = []
    var subgraphs: [FlowchartSubgraph] = []

    parseBody(nodeIds: &nodeIds, edges: &edges, subgraphs: &subgraphs, terminator: .kwEnd)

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
      nodeIds: nodeIds,
      edges: edges,
      subgraphs: subgraphs,
      range: range
    )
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
    guard let name = consumeIdentifierText() else {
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
      if let id = consumeIdentifierText() {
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
      if let className = consumeIdentifierText() {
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
    guard let nodeId = consumeIdentifierText() else {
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
    } else if let callbackName = consumeIdentifierText() {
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

  /// Consume an identifier token and return its text, or return nil.
  mutating func consumeIdentifierText() -> String? {
    if case .identifier(let text) = current.kind {
      advance()
      return text
    }
    return nil
  }

  // MARK: - Helpers

  mutating func registerNode(_ node: FlowchartNode) {
    // Last-wins: if the new node has a shape or label, it overrides the existing one.
    if allNodes[node.id] != nil {
      if node.shape != .default || node.label != nil {
        // New declaration has explicit shape/label — override
        allNodes[node.id] = node
      }
      // Otherwise keep existing (implicit reference from edge)
    } else {
      allNodes[node.id] = node
    }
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

  func isAccessibilityStatement() -> Bool {
    switch current.kind {
    case .kwAccTitle, .kwAccDescr, .kwAccDescrMultiline:
      return true
    default:
      return false
    }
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

  func tokenKindMatches(_ a: MermaidTokenKind, _ b: MermaidTokenKind) -> Bool {
    switch (a, b) {
    case (.kwEnd, .kwEnd): return true
    case (.bracketClose, .bracketClose): return true
    case (.parenClose, .parenClose): return true
    case (.braceClose, .braceClose): return true
    case (.parenBracketClose, .parenBracketClose): return true
    case (.doubleBracketClose, .doubleBracketClose): return true
    case (.bracketParenClose, .bracketParenClose): return true
    case (.doubleParenClose, .doubleParenClose): return true
    case (.tripleParenClose, .tripleParenClose): return true
    case (.doubleBraceClose, .doubleBraceClose): return true
    case (.slashBracketClose, .slashBracketClose): return true
    case (.backslashBracketClose, .backslashBracketClose): return true
    case (.ellipseClose, .ellipseClose): return true
    case (.pipe, .pipe): return true
    case (.newline, .newline): return true
    case (.eof, .eof): return true
    default: return false
    }
  }

  func stripQuotes(_ s: String) -> String {
    if s.hasPrefix("\"") && s.hasSuffix("\"") && s.count >= 2 {
      return String(s.dropFirst().dropLast())
    }
    return s
  }
}
