import MermaidCore
import ParserCore

/// Parses a stream of `MermaidToken`s into a `ClassDiagramAST`.
///
/// The parser expects tokens produced by `MermaidLexer` for a `classDiagram` or
/// `classDiagram-v2` diagram. It recognises class definitions with members,
/// relationships (9 types), annotations, namespace blocks, notes, direction,
/// cardinality, generics, and produces structured diagnostics for invalid input.
public struct ClassDiagramParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a token stream into a `ClassDiagramAST`.
  ///
  /// - Parameters:
  ///   - tokens: The tokens produced by `MermaidLexer.tokenize(_:)`.
  ///   - source: The original source text (used for diagnostic ranges).
  /// - Returns: A tuple of the diagram (nil on fatal failure) and diagnostics.
  public func parse(tokens: [MermaidToken], source: String) -> (ClassDiagramAST?, DiagnosticCollection) {
    var state = ClassParserState(tokens: tokens, source: source)
    let diagram = state.parseDiagram()
    return (diagram, state.diagnostics)
  }
}

// MARK: - Internal Parser State

private struct ClassParserState {
  let tokens: [MermaidToken]
  let source: String
  var position: Int = 0
  var diagnostics = DiagnosticCollection()
  let stack = StackLimit()

  /// All known classes keyed by id.
  var classMap: [String: ClassDefinition] = [:]
  /// All relationships.
  var relationships: [ClassRelationship] = []
  /// All annotations.
  var annotations: [ClassAnnotation] = []
  /// All namespaces.
  var namespaces: [ClassNamespace] = []
  /// All notes.
  var notes: [ClassNote] = []
  /// Style definitions.
  var styleDefinitions: [StyleDefinition] = []
  /// Class applications.
  var classApplications: [ClassApplication] = []
  /// Click actions.
  var clickActions: [ClickAction] = []
  /// Parsed direction.
  var direction: MermaidDirection?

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

  mutating func parseDiagram() -> ClassDiagramAST? {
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

    // Expect classDiagram keyword
    let isClassKeyword: Bool
    switch current.kind {
    case .kwClassDiagram, .kwClassDiagramV2:
      isClassKeyword = true
    default:
      isClassKeyword = false
    }
    guard isClassKeyword else {
      diagnostics.append(.error(
        "Expected 'classDiagram' keyword",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      return nil
    }
    advance()
    skipToEndOfLine()
    skipTriviaAndNewlines()

    // Parse body
    parseBody(insideNamespace: false, insideClass: false)

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    let classes = Array(classMap.values).sorted { $0.range.start.offset < $1.range.start.offset }

    return ClassDiagramAST(
      direction: direction,
      classes: classes,
      relationships: relationships,
      annotations: annotations,
      namespaces: namespaces,
      notes: notes,
      styleDefinitions: styleDefinitions,
      classApplications: classApplications,
      clickActions: clickActions,
      range: diagramRange
    )
  }

  // MARK: - Body Parsing

  mutating func parseBody(insideNamespace: Bool, insideClass: Bool) {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd { break }

      // Check for closing brace (terminates namespace or class body)
      if case .braceClose = current.kind {
        break
      }

      // direction keyword
      if case .kwDirection = current.kind {
        parseDirection()
        continue
      }

      // class keyword -> class declaration
      if case .kwClass = current.kind {
        parseClassDeclaration()
        continue
      }

      // namespace keyword
      if case .kwNamespace = current.kind {
        parseNamespace()
        continue
      }

      // note keyword
      if case .kwNote = current.kind {
        parseNote()
        continue
      }

      // classDef keyword
      if case .kwClassDef = current.kind {
        parseClassDef()
        continue
      }

      // style keyword
      if case .kwStyle = current.kind {
        parseStyleStatement()
        continue
      }

      // click keyword
      if case .kwClick = current.kind {
        parseClick()
        continue
      }

      // Annotation: <<text>>
      if case .chevronOpen = current.kind {
        parseStandaloneAnnotation()
        continue
      }

      // Try relationship or member-via-colon
      if tryParseRelationshipOrColonMember() {
        continue
      }

      // Skip unrecognized tokens
      skipToEndOfLine()
    }
  }

  // MARK: - Direction Parsing

  mutating func parseDirection() {
    advance() // consume 'direction'
    skipTrivia()

    if case .identifier(let dirText) = current.kind {
      switch dirText {
      case "TB", "td", "TD":
        direction = .topToBottom
      case "BT":
        direction = .bottomToTop
      case "LR":
        direction = .leftToRight
      case "RL":
        direction = .rightToLeft
      default:
        diagnostics.append(.error(
          "Invalid direction '\(dirText)'",
          at: current.range,
          code: MermaidDiagnosticCode.invalidDirection.rawValue
        ))
      }
      advance()
    }
    skipToEndOfLine()
  }

  // MARK: - Class Declaration

  mutating func parseClassDeclaration() {
    let startRange = current.range
    advance() // consume 'class'
    skipTrivia()

    // Parse class name
    guard let className = consumeIdentifierText() else {
      diagnostics.append(.error(
        "Expected class name",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return
    }
    skipTrivia()

    // Check for generic: ~T~
    var generic: String?
    if case .tilde = current.kind {
      advance() // skip opening ~
      var genericText = ""
      var depth = 1
      while !isAtEnd {
        if case .tilde = current.kind {
          // Check if this is a nested generic or closing tilde
          // We count tildes — each opens a level, matching close reduces
          depth -= 1
          if depth <= 0 {
            advance()
            break
          }
          genericText += current.lexeme
          advance()
          depth += 1 // re-open for nested
        } else if case .newline = current.kind {
          break
        } else if current.isEOF {
          break
        } else {
          genericText += current.lexeme
          advance()
        }
      }
      generic = genericText.trimmingCharacters(in: .whitespaces)
      if generic?.isEmpty == true { generic = nil }
      skipTrivia()
    }

    // Check for display label: ["Display Label"]
    var label: String?
    if case .bracketOpen = current.kind {
      advance() // consume [
      if case .stringLiteral(let str) = current.kind {
        label = extractStringContent(str)
        advance()
      }
      if case .bracketClose = current.kind {
        advance() // consume ]
      }
      skipTrivia()
    }

    // Check for style class via :::
    var styleClasses: [String] = []
    if case .colon = current.kind,
       peek(ahead: 1)?.kind == .some(.colon),
       peek(ahead: 2)?.kind == .some(.colon) {
      advance(); advance(); advance() // consume :::
      skipTrivia()
      if let sc = consumeIdentifierText() {
        styleClasses.append(sc)
      }
      skipTrivia()
    }

    // Check for annotation inside class body or inline annotation
    var classAnnotation: String?
    var members: [ClassMember] = []

    // Check for body { ... }
    if case .braceOpen = current.kind {
      advance() // consume {
      skipTriviaAndNewlines()

      // Parse annotation at top of body
      if case .chevronOpen = current.kind {
        classAnnotation = parseAnnotationText()
        skipTriviaAndNewlines()
      }

      // Parse members
      while !isAtEnd {
        skipTriviaAndNewlines()
        if isAtEnd { break }

        if case .braceClose = current.kind {
          advance()
          break
        }

        // Try to parse annotation inside body
        if case .chevronOpen = current.kind {
          classAnnotation = parseAnnotationText()
          skipTriviaAndNewlines()
          continue
        }

        if let member = parseMember() {
          members.append(member)
        } else {
          // Error recovery: skip bad line
          diagnostics.append(.error(
            "Invalid class member syntax",
            at: current.range,
            code: MermaidDiagnosticCode.syntaxError.rawValue
          ))
          skipToEndOfLine()
        }
      }
    } else {
      // No body -- just a declaration
      skipToEndOfLine()
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    if let existing = classMap[className] {
      // Merge members
      let merged = ClassDefinition(
        id: className,
        label: label ?? existing.label,
        generic: generic ?? existing.generic,
        members: existing.members + members,
        annotation: classAnnotation ?? existing.annotation,
        styleClasses: existing.styleClasses + styleClasses,
        range: existing.range
      )
      classMap[className] = merged
    } else {
      let classDef = ClassDefinition(
        id: className,
        label: label,
        generic: generic,
        members: members,
        annotation: classAnnotation,
        styleClasses: styleClasses,
        range: range
      )
      classMap[className] = classDef
    }

    // If we have an annotation, also add to annotations list
    if let ann = classAnnotation {
      let annRange = range
      annotations.append(ClassAnnotation(
        className: className,
        annotation: ann,
        range: annRange
      ))
    }
  }

  // MARK: - Member Parsing

  mutating func parseMember() -> ClassMember? {
    let startRange = current.range
    var visibility: ClassVisibility?
    var isStatic = false
    var isAbstract = false

    // Parse visibility prefix
    switch current.kind {
    case .plus:
      visibility = .public
      advance()
    case .minus:
      visibility = .private
      advance()
    case .hash:
      visibility = .protected
      advance()
    case .tilde:
      visibility = .packagePrivate
      advance()
    default:
      break
    }

    skipTrivia()

    // Collect the rest of the line as member text
    var memberText = ""
    while !isAtEnd {
      if case .newline = current.kind { break }
      if case .braceClose = current.kind { break }
      if current.isEOF { break }
      memberText += current.lexeme
      advance()
    }

    memberText = memberText.trimmingCharacters(in: .whitespaces)

    if memberText.isEmpty && visibility == nil {
      return nil
    }

    // Resolve tilde-based generic syntax to angle brackets
    memberText = resolveTildeGenerics(memberText)

    // Extract classifiers ($, *) from the text
    func extractClassifiers(_ text: inout String) {
      var changed = true
      while changed {
        changed = false
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("$") {
          isStatic = true
          text = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
          changed = true
        } else if trimmed.hasSuffix("*") {
          isAbstract = true
          text = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
          changed = true
        } else if trimmed.hasPrefix("$") {
          isStatic = true
          text = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
          changed = true
        } else if trimmed.hasPrefix("*") {
          isAbstract = true
          text = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
          changed = true
        }
      }
    }

    let isMethod: Bool
    var name: String
    var type: String?
    var parameters: [MethodParameter]?

    if let parenStart = memberText.firstIndex(of: "("),
       let parenEnd = memberText.lastIndex(of: ")"), parenStart < parenEnd {
      isMethod = true
      let beforeParen = String(memberText[memberText.startIndex..<parenStart])
      let paramStr = String(memberText[memberText.index(after: parenStart)..<parenEnd])
      var afterParen = String(memberText[memberText.index(after: parenEnd)...]).trimmingCharacters(in: .whitespaces)

      // Extract classifiers from the after-paren portion
      extractClassifiers(&afterParen)

      name = beforeParen.trimmingCharacters(in: .whitespaces)
      parameters = parseMethodParameters(paramStr)
      type = afterParen.isEmpty ? nil : afterParen
    } else {
      isMethod = false
      // Check suffix classifiers on the whole text
      extractClassifiers(&memberText)

      // Parse field: Type name OR just name
      let parts = memberText.split(separator: " ", maxSplits: 1).map(String.init)
      if parts.count == 2 {
        type = parts[0]
        name = parts[1]
      } else if parts.count == 1 {
        name = parts[0]
        type = nil
      } else {
        name = memberText
        type = nil
      }
    }

    if name.isEmpty && (visibility != nil || !memberText.isEmpty) {
      name = memberText
    }

    guard !name.isEmpty || visibility != nil else {
      return nil
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    return ClassMember(
      name: name,
      type: type,
      visibility: visibility,
      isStatic: isStatic,
      isAbstract: isAbstract,
      isMethod: isMethod,
      parameters: parameters,
      range: range
    )
  }

  /// Parse method parameter string into structured `[MethodParameter]`.
  ///
  /// For two-word parameters like `String name`, the first is the type and the
  /// second is the name.  A single-word parameter like `food` is stored as
  /// `MethodParameter(name: "food", type: "")` (name only, no explicit type).
  func parseMethodParameters(_ paramStr: String) -> [MethodParameter]? {
    let trimmed = paramStr.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return nil }

    let params = splitParameters(trimmed)
    let result: [MethodParameter] = params.compactMap { param in
      let p = param.trimmingCharacters(in: .whitespaces)
      if p.isEmpty { return nil }

      // Try "Type name" pattern
      let parts = p.split(separator: " ", maxSplits: 1).map(String.init)
      if parts.count == 2 {
        return MethodParameter(name: parts[1], type: parts[0])
      } else {
        // Single token - treat as name with no explicit type
        return MethodParameter(name: parts[0], type: "")
      }
    }
    return result.isEmpty ? nil : result
  }

  /// Split parameter string by commas, respecting nested angle/tilde brackets.
  func splitParameters(_ text: String) -> [String] {
    var result: [String] = []
    var current = ""
    var depth = 0

    for ch in text {
      if ch == "<" || ch == "~" {
        depth += 1
        current.append(ch)
      } else if (ch == ">" || ch == "~") && depth > 0 {
        depth -= 1
        current.append(ch)
      } else if ch == "," && depth == 0 {
        result.append(current)
        current = ""
      } else {
        current.append(ch)
      }
    }

    if !current.isEmpty {
      result.append(current)
    }

    return result
  }

  /// Replace `~...~` generic syntax with `<...>` angle bracket syntax.
  func resolveTildeGenerics(_ text: String) -> String {
    var result = ""
    var chars = Array(text)
    var i = 0

    while i < chars.count {
      if chars[i] == "~" {
        // Find matching closing ~
        var depth = 1
        var j = i + 1
        while j < chars.count {
          if chars[j] == "~" {
            depth -= 1
            if depth == 0 {
              break
            }
            depth += 1
          }
          j += 1
        }
        if j < chars.count && depth == 0 {
          let inner = String(chars[(i + 1)..<j])
          result += "<" + resolveTildeGenerics(inner) + ">"
          i = j + 1
        } else {
          result.append(chars[i])
          i += 1
        }
      } else {
        result.append(chars[i])
        i += 1
      }
    }

    return result
  }

  // MARK: - Annotation Parsing

  mutating func parseAnnotationText() -> String? {
    guard case .chevronOpen = current.kind else { return nil }
    advance() // consume <<
    skipTrivia()

    var text = ""
    while !isAtEnd {
      if case .chevronClose = current.kind {
        advance()
        break
      }
      if case .newline = current.kind { break }
      if current.isEOF { break }
      text += current.lexeme
      advance()
    }

    return text.trimmingCharacters(in: .whitespaces)
  }

  mutating func parseStandaloneAnnotation() {
    let startRange = current.range
    guard let text = parseAnnotationText() else {
      skipToEndOfLine()
      return
    }

    skipTriviaAndNewlines()

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    // Check if next statement is a class
    if case .kwClass = current.kind {
      // Will be handled when class is parsed
    } else {
      diagnostics.append(.warning(
        "Annotation has no associated class",
        at: range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    }

    // Store as standalone annotation with empty className (will be resolved)
    annotations.append(ClassAnnotation(
      className: "",
      annotation: text,
      range: range
    ))
  }

  // MARK: - Namespace Parsing

  mutating func parseNamespace() {
    let startRange = current.range
    advance() // consume 'namespace'
    skipTrivia()

    // Parse namespace name
    var namespaceName = ""
    while !isAtEnd {
      if case .braceOpen = current.kind { break }
      if case .newline = current.kind { break }
      if current.isEOF { break }
      if case .whitespace = current.kind {
        // Check if next non-whitespace is brace
        let saved = position
        skipTrivia()
        if case .braceOpen = current.kind {
          break
        }
        // Not brace, include the dot or other separator in the name
        position = saved
        advance()
        continue
      }
      namespaceName += current.lexeme
      advance()
    }

    namespaceName = namespaceName.trimmingCharacters(in: .whitespaces)
    skipTrivia()

    // Expect opening brace
    guard case .braceOpen = current.kind else {
      diagnostics.append(.error(
        "Expected '{' after namespace name",
        at: current.range,
        code: MermaidDiagnosticCode.expectedToken.rawValue
      ))
      skipToEndOfLine()
      return
    }
    guard !stack.isReached else {
      position = tokens.skipOverlyDeepBlock(
        at: position, opens: { $0 == .braceOpen }, closes: { $0 == .braceClose }, diagnostics: &diagnostics
      )
      return
    }
    advance() // consume {
    skipTriviaAndNewlines()

    // Record which classes existed before parsing the namespace body
    let classesBefore = Set(classMap.keys)

    // Parse body (classes within namespace)
    parseBody(insideNamespace: true, insideClass: false)

    // Consume closing brace
    if case .braceClose = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed namespace block",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let nsRange = SourceRange(start: startRange.start, end: endRange.end)

    // Collect classes that were added during namespace body parsing
    let namespaceClasses = classMap.values
      .filter { !classesBefore.contains($0.id) }
      .sorted { $0.range.start.offset < $1.range.start.offset }

    namespaces.append(ClassNamespace(
      name: namespaceName,
      classes: namespaceClasses,
      range: nsRange
    ))
  }

  // MARK: - Note Parsing

  mutating func parseNote() {
    let startRange = current.range
    advance() // consume 'note'
    skipTrivia()

    var forClass: String?

    // Check for "for ClassName"
    if case .identifier(let ident) = current.kind, ident == "for" {
      advance() // consume 'for'
      skipTrivia()
      forClass = consumeIdentifierText()
      skipTrivia()

      // Ensure referenced class exists
      if let fc = forClass {
        ensureClass(fc, at: current.range)
      }
    }

    // Parse note text -- should be a string literal
    var noteText = ""
    if case .stringLiteral(let str) = current.kind {
      noteText = extractStringContent(str)
      advance()
    } else {
      // Consume rest of line as note text
      noteText = consumeRestOfLine()
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    notes.append(ClassNote(
      text: noteText,
      forClass: forClass,
      range: range
    ))
    skipToEndOfLine()
  }

  // MARK: - Style Parsing (classDef, style, click)

  mutating func parseClassDef() {
    let startRange = current.range
    advance() // consume 'classDef'
    skipTrivia()

    guard let name = consumeIdentifierText() else {
      skipToEndOfLine()
      return
    }
    skipTrivia()

    let propsText = consumeRestOfLine()
    let properties = parseCSSProperties(propsText)

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    styleDefinitions.append(StyleDefinition(
      name: name,
      properties: properties,
      range: range
    ))
  }

  mutating func parseStyleStatement() {
    let startRange = current.range
    advance() // consume 'style'
    skipTrivia()

    guard let nodeId = consumeIdentifierText() else {
      skipToEndOfLine()
      return
    }
    skipTrivia()

    let propsText = consumeRestOfLine()
    let properties = parseCSSProperties(propsText)

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    styleDefinitions.append(StyleDefinition(
      name: nodeId,
      properties: properties,
      range: range
    ))
  }

  mutating func parseClick() {
    let startRange = current.range
    advance() // consume 'click'
    skipTrivia()

    guard let nodeId = consumeIdentifierText() else {
      skipToEndOfLine()
      return
    }
    skipTrivia()

    var action: ClickActionType?
    var tooltip: String?

    if case .stringLiteral(let str) = current.kind {
      action = .url(extractStringContent(str))
      advance()
      skipTrivia()
      if case .stringLiteral(let tip) = current.kind {
        tooltip = extractStringContent(tip)
        advance()
      }
    } else if case .identifier(let callbackName) = current.kind {
      if callbackName == "href" {
        advance()
        skipTrivia()
        if case .stringLiteral(let str) = current.kind {
          action = .url(extractStringContent(str))
          advance()
          skipTrivia()
          if case .stringLiteral(let tip) = current.kind {
            tooltip = extractStringContent(tip)
            advance()
          }
        }
      } else {
        action = .callback(callbackName)
        advance()
        skipTrivia()
        if case .stringLiteral(let tip) = current.kind {
          tooltip = extractStringContent(tip)
          advance()
        }
      }
    }

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let range = SourceRange(start: startRange.start, end: endRange.end)

    if let act = action {
      clickActions.append(ClickAction(
        nodeId: nodeId,
        action: act,
        tooltip: tooltip,
        range: range
      ))
    }
    skipToEndOfLine()
  }

  func parseCSSProperties(_ text: String) -> [String: String] {
    var props: [String: String] = [:]
    let pairs = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    for pair in pairs {
      let kv = pair.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      if kv.count == 2 {
        props[kv[0]] = kv[1]
      }
    }
    return props
  }

  // MARK: - Relationship or Colon-Member Parsing

  @discardableResult
  mutating func tryParseRelationshipOrColonMember() -> Bool {
    // Save position for backtracking
    let savedPosition = position

    // Try to parse an identifier (left side)
    guard let leftName = consumeIdentifierText() else {
      return false
    }
    skipTrivia()

    // Check for colon syntax (member definition): ClassName : member
    if case .colon = current.kind {
      advance() // consume :
      skipTrivia()

      // Parse member
      if let member = parseMember() {
        ensureClass(leftName, at: tokens[savedPosition].range)
        if let existing = classMap[leftName] {
          let updated = ClassDefinition(
            id: existing.id,
            label: existing.label,
            generic: existing.generic,
            members: existing.members + [member],
            annotation: existing.annotation,
            styleClasses: existing.styleClasses,
            range: existing.range
          )
          classMap[leftName] = updated
        }
        return true
      }
      skipToEndOfLine()
      return true
    }

    // Check for cardinality before arrow: ClassName "1" --> "*" OtherClass
    var fromCardinality: String?
    if case .stringLiteral(let str) = current.kind {
      fromCardinality = extractStringContent(str)
      advance()
      skipTrivia()
    }

    // Check for relationship arrow
    if let (relType, relDir, arrowRange) = tryConsumeRelationshipArrow() {
      skipTrivia()

      // Check for cardinality after arrow
      var toCardinality: String?
      if case .stringLiteral(let str) = current.kind {
        toCardinality = extractStringContent(str)
        advance()
        skipTrivia()
      }

      // Parse right side identifier
      guard let rightName = consumeIdentifierText() else {
        diagnostics.append(.error(
          "Expected class name after relationship arrow",
          at: arrowRange,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
        skipToEndOfLine()
        return true
      }
      skipTrivia()

      // Check for label
      var label: String?
      if case .colon = current.kind {
        advance() // consume :
        skipTrivia()
        label = consumeRestOfLine()
      }

      let startPos = tokens[savedPosition].range.start
      let endPos = position > 0 ? tokens[position - 1].range.end : startPos
      let range = SourceRange(start: startPos, end: endPos)

      // Ensure both classes exist
      ensureClass(leftName, at: tokens[savedPosition].range)
      ensureClass(rightName, at: range)

      let relationship = ClassRelationship(
        from: leftName,
        to: rightName,
        type: relType,
        direction: relDir,
        label: label?.trimmingCharacters(in: .whitespaces),
        fromCardinality: fromCardinality,
        toCardinality: toCardinality,
        range: range
      )
      relationships.append(relationship)
      skipToEndOfLine()
      return true
    }

    // If we had a cardinality but no arrow, backtrack
    if fromCardinality != nil {
      position = savedPosition
      skipToEndOfLine()
      return true
    }

    // Not a relationship -- backtrack
    position = savedPosition
    skipToEndOfLine()
    return true // consumed the line even if not understood
  }

  // MARK: - Relationship Arrow Parsing

  mutating func tryConsumeRelationshipArrow() -> (ClassRelationshipType, RelationshipDirection, SourceRange)? {
    let arrowRange = current.range
    let lexeme = current.lexeme
    let isBidirectional = lexeme.hasPrefix("<") && lexeme.hasSuffix(">")

    switch current.kind {
    case .classArrowInherit:
      advance()
      let dir: RelationshipDirection
      if isBidirectional {
        dir = .bidirectional
      } else if lexeme.hasPrefix("<") {
        dir = .rightToLeft
      } else {
        dir = .leftToRight
      }
      return (.inheritance, dir, arrowRange)
    case .classArrowComposition:
      advance()
      let dir: RelationshipDirection = lexeme.hasPrefix("*") ? .rightToLeft : .leftToRight
      return (.composition, dir, arrowRange)
    case .classArrowAggregation:
      advance()
      let dir: RelationshipDirection = lexeme.hasPrefix("o") ? .rightToLeft : .leftToRight
      return (.aggregation, dir, arrowRange)
    case .classArrowAssociation:
      advance()
      let dir: RelationshipDirection
      if lexeme.hasPrefix("<") && lexeme.hasSuffix(">") {
        dir = .bidirectional
      } else if lexeme.hasPrefix("<") {
        dir = .rightToLeft
      } else {
        dir = .leftToRight
      }
      return (.association, dir, arrowRange)
    case .classArrowLink:
      advance()
      return (.link, .leftToRight, arrowRange)
    case .classArrowDependency:
      advance()
      let dir: RelationshipDirection
      if lexeme.hasPrefix("<") && lexeme.hasSuffix(">") {
        dir = .bidirectional
      } else if lexeme.hasPrefix("<") {
        dir = .rightToLeft
      } else {
        dir = .leftToRight
      }
      return (.dependency, dir, arrowRange)
    case .classArrowRealization:
      advance()
      let dir: RelationshipDirection
      if isBidirectional {
        dir = .bidirectional
      } else if lexeme.hasPrefix("<") {
        dir = .rightToLeft
      } else {
        dir = .leftToRight
      }
      return (.realization, dir, arrowRange)
    case .classArrowDashedLink:
      advance()
      return (.dashed, .leftToRight, arrowRange)
    case .classLollipopLeft:
      advance()
      return (.lollipop, .rightToLeft, arrowRange)
    case .classLollipopRight:
      advance()
      return (.lollipop, .leftToRight, arrowRange)
    default:
      return nil
    }
  }

  // MARK: - Helpers

  mutating func consumeIdentifierText() -> String? {
    switch current.kind {
    case .identifier(let text):
      advance()
      return text
    case .text(let text):
      advance()
      return text
    default:
      return nil
    }
  }

  mutating func consumeRestOfLine() -> String {
    var text = ""
    while !isAtEnd {
      if case .newline = current.kind { break }
      if current.isEOF { break }
      text += current.lexeme
      advance()
    }
    return text.trimmingCharacters(in: .whitespaces)
  }

  mutating func ensureClass(_ name: String, at range: SourceRange) {
    if classMap[name] == nil {
      classMap[name] = ClassDefinition(
        id: name,
        members: [],
        annotation: nil,
        range: range
      )
    }
  }

  /// Extract content from a string literal (removing surrounding quotes).
  func extractStringContent(_ literal: String) -> String {
    var result = literal
    if result.hasPrefix("\"") { result = String(result.dropFirst()) }
    if result.hasSuffix("\"") { result = String(result.dropLast()) }
    return result
  }
}
