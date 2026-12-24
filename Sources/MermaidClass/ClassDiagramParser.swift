import Foundation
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

  /// What the text has said about each class so far, and the names in the order of their first use.
  var classes: [String: ClassDraft] = [:]
  var classNames: [String] = []
  /// The classes of each namespace, and the names in the order in which the blocks end.
  var namespaces: [String: NamespaceDraft] = [:]
  var namespaceNames: [String] = []
  /// The names of the classes in each block that is being read, from the outside to the inside.
  var openNamespaces: [[String]] = []
  var relationships: [ClassRelationship] = []
  var annotations: [ClassAnnotation] = []
  /// An annotation on a line of its own, for the class on the next line, and where it starts.
  var pendingAnnotation: (text: String, start: Int)?
  var notes: [ClassNote] = []
  var styleDefinitions: [StyleDefinition] = []
  var clickActions: [ClickAction] = []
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

  /// Goes past the next line break or `;`, or up to a `}`, which closes the namespace around the statement.
  mutating func skipToEndOfLine() {
    while !isAtEnd, current.kind != .braceClose {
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
    skipUnrecognized()
    parseBody(insideNamespace: false)

    let endRange = position > 0 ? tokens[position - 1].range : startRange
    let diagramRange = SourceRange(start: startRange.start, end: endRange.end)

    return ClassDiagramAST(
      direction: direction,
      classes: definitions(of: classNames),
      relationships: relationships,
      annotations: annotations,
      namespaces: namespaceNames.compactMap { name in
        namespaces[name].map { ClassNamespace(name: name, classes: definitions(of: $0.classNames), range: $0.range) }
      },
      notes: notes,
      styleDefinitions: styleDefinitions,
      clickActions: clickActions,
      range: diagramRange,
      accessibilityTitle: accessibilityTitle,
      accessibilityDescription: accessibilityDescription
    )
  }

  func definitions(of names: [String]) -> [ClassDefinition] {
    names.compactMap { name in classes[name].map { $0.definition(id: name) } }
  }

  // MARK: - Body Parsing

  mutating func parseBody(insideNamespace: Bool) {
    while !isAtEnd {
      skipTriviaAndNewlines()
      if isAtEnd || (insideNamespace && current.kind == .braceClose) { break }

      if case .kwNamespace = current.kind {
        parseNamespace()
      } else {
        parseFlatStatement()
      }
    }
  }

  /// Parses a statement that contains no others. Stays out of `parseBody`, which calls itself through
  /// `parseNamespace`: every byte that those two keep on the stack costs nesting depth.
  @inline(never)
  mutating func parseFlatStatement() {
    switch current.kind {
    case .braceClose:
      let start = position
      advance()
      reportSkipped(from: start, "'}' closes no namespace", code: .syntaxError)
    case .kwDirection:
      parseDirection()
    case .kwClass:
      parseClassDeclaration()
    case .kwNote:
      parseNote()
    case .kwClassDef:
      parseClassDef()
    case .kwStyle:
      parseStyleStatement()
    case .kwClick:
      parseClick()
    case .kwAccTitle, .kwAccDescr:
      guard let (text, end) = tokens[position...].accessibilityStatement else { return skipUnrecognized() }
      if current.kind == .kwAccTitle { accessibilityTitle = text } else { accessibilityDescription = text }
      position = end
    case .chevronOpen:
      parseStandaloneAnnotation()
    default:
      parseRelationshipOrMember()
    }
  }

  // MARK: - Direction Parsing

  mutating func parseDirection() {
    let start = position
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
    } else {
      position = start
    }
    skipUnrecognized()
  }

  // MARK: - Class Declaration

  mutating func parseClassDeclaration() {
    let start = position
    advance() // consume 'class'
    skipTrivia()
    guard let reference = parseClassReference() else {
      skipToEndOfLine()
      return reportSkipped(from: start, "Expected class name", code: .expectedToken)
    }
    let name = reference.name
    keep(reference, isDeclaration: true)
    if let annotation = pendingAnnotation { annotate(name, with: annotation.text, from: annotation.start) }
    pendingAnnotation = nil

    if case .braceOpen = current.kind {
      parseClassBody(of: name, from: start)
    } else {
      skipUnrecognized()
    }
    let range = range(from: start)
    classes[name]?.declare(at: range)
  }

  /// The members and annotations between the braces.
  mutating func parseClassBody(of name: String, from start: Int) {
    advance() // consume {
    while true {
      skipTriviaAndNewlines()
      switch current.kind {
      case .eof:
        diagnostics.append(.error(
          "Unclosed body of class '\(name)' started at line \(tokens[start].range.start.line + 1); insert '}' to close it",
          at: tokens[start].range,
          code: MermaidDiagnosticCode.unclosedBlock.rawValue
        ))
        return
      case .braceClose:
        advance()
        return
      case .chevronOpen:
        let annotation = position
        annotate(name, with: parseAnnotationText(), from: annotation)
      default:
        if let member = parseMember(endsAtSemicolon: false) { classes[name]?.members.append(member) }
      }
    }
  }

  // MARK: - Names

  mutating func parseClassReference() -> ClassReference? {
    let start = position
    guard let name = consumeName() else { return nil }
    let generic = parseGeneric()
    let label = parseLabel()
    let styleClasses = parseStyleClasses()
    let reference = ClassReference(name: name, generic: generic, label: label, styleClasses: styleClasses, range: range(from: start))
    skipTrivia()
    return reference
  }

  /// Adds the class to the diagram, with what stands beside its name. Only for a statement that is understood.
  /// The namespace around the statement has the classes that it declares, and those that it names first.
  mutating func keep(_ reference: ClassReference, isDeclaration: Bool = false) {
    let isNew = classes[reference.name] == nil
    if isNew { classNames.append(reference.name) }
    if isNew || isDeclaration, let innermost = openNamespaces.indices.last { openNamespaces[innermost].append(reference.name) }
    classes[reference.name, default: ClassDraft(range: reference.range)].add(reference)
  }

  /// A class name reaches up to a blank, a bracket, a `:` or an arrow: `A`, `1`, `a-b` or `a.b`. Between backticks
  /// it can be any text.
  mutating func consumeName() -> String? {
    switch current.kind {
    case .identifier(let name) where current.lexeme.hasPrefix("`"):
      advance()
      return name
    case .integerLiteral, .floatLiteral, .text:
      break
    default:
      if !current.isWord { return nil }
    }
    var name = advance().lexeme
    while current.isPartOfName { name += advance().lexeme }
    return name
  }

  /// `~T~` after a name. The type reaches up to the last `~` in front of a bracket, a `:`, a text or an arrow.
  mutating func parseGeneric() -> String? {
    guard case .tilde = current.kind else { return nil }
    let rest = tokens[position...].prefix { token in
      switch token.kind {
      case .newline, .semicolon, .braceOpen, .bracketOpen, .colon, .stringLiteral, .eof: false
      default: token.kind.relationship == nil
      }
    }
    guard let end = rest.lastIndex(where: { $0.kind == .tilde }), end > position else { return nil }
    let type = resolveTildeGenerics(tokens[(position + 1)..<end].map(\.lexeme).joined()).trimmingCharacters(in: .whitespaces)
    position = end + 1
    return type.isEmpty ? nil : type
  }

  /// `["label"]` after a name.
  mutating func parseLabel() -> String? {
    let start = position
    skipTrivia()
    if case .bracketOpen = current.kind {
      advance()
      skipTrivia()
      if case .stringLiteral(let text) = current.kind {
        advance()
        skipTrivia()
        if case .bracketClose = current.kind {
          advance()
          return extractStringContent(text)
        }
      }
    }
    position = start
    return nil
  }

  /// Any number of `:::name` after a name.
  mutating func parseStyleClasses() -> [String] {
    var names: [String] = []
    while true {
      let start = position
      skipTrivia()
      guard (0..<3).allSatisfy({ peek(ahead: $0)?.kind == .colon }) else {
        position = start
        return names
      }
      position += 3
      skipTrivia()
      guard let name = consumeName() else {
        position = start
        return names
      }
      names.append(name)
    }
  }

  // MARK: - Member Parsing

  /// `+int x`, `#run(int a)* String` or `name$`, up to the end of the line. Nil if there is no name.
  mutating func parseMember(endsAtSemicolon: Bool) -> ClassMember? {
    let start = position
    var isStatic = false
    var isAbstract = false

    var memberText = ""
    while !isAtEnd, current.kind != .newline, current.kind != .braceClose, !(endsAtSemicolon && current.kind == .semicolon) {
      memberText += advance().lexeme
    }
    memberText = memberText.trimmingCharacters(in: .whitespaces)
    guard let first = memberText.first else { return nil }

    // The sign comes from the text: the lexer reads the `#d` of `#deposit()` as a colour
    let visibility = ClassVisibility(rawValue: String(first))
    if visibility != nil { memberText = memberText.dropFirst().trimmingCharacters(in: .whitespaces) }

    // Resolve tilde-based generic syntax to angle brackets
    memberText = resolveTildeGenerics(memberText)

    // `$` and `*` can stand at both ends
    func extractClassifiers(_ text: inout String) {
      func isSign(_ character: Character) -> Bool { character == "$" || character == "*" || character == " " }
      let signs = text.prefix(while: isSign) + String(text.reversed().prefix(while: isSign))
      isStatic = signs.contains("$")
      isAbstract = signs.contains("*")
      text = text.trimmingCharacters(in: CharacterSet(charactersIn: "$* "))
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
      if afterParen.hasPrefix(":") { afterParen = afterParen.dropFirst().trimmingCharacters(in: .whitespaces) }

      name = beforeParen.trimmingCharacters(in: .whitespaces)
      parameters = parseMethodParameters(paramStr)
      type = afterParen.isEmpty ? nil : afterParen
    } else {
      isMethod = false
      // Check suffix classifiers on the whole text
      extractClassifiers(&memberText)

      (type, name) = splitTypeAndName(memberText)
    }

    if name.isEmpty { name = memberText }
    guard !name.isEmpty else {
      diagnostics.warnUnrecognized(tokens[start..<position])
      return nil
    }

    return ClassMember(
      name: name,
      type: type,
      visibility: visibility,
      isStatic: isStatic,
      isAbstract: isAbstract,
      isMethod: isMethod,
      parameters: parameters,
      range: range(from: start)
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

      let (type, name) = splitTypeAndName(p)
      return MethodParameter(name: name, type: type ?? "")
    }
    return result.isEmpty ? nil : result
  }

  /// Splits `Map<K, V> name` at the first blank that is not in angle brackets. Without one the text is a name.
  func splitTypeAndName(_ text: String) -> (type: String?, name: String) {
    var depth = 0
    for index in text.indices {
      switch text[index] {
      case "<": depth += 1
      case ">": depth -= 1
      case " " where depth <= 0: return (String(text[..<index]), text[index...].trimmingCharacters(in: .whitespaces))
      default: break
      }
    }
    return (nil, text)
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

  /// Writes `List~List~int~~` as `List<List<int>>`. A `~` opens a type if a letter or digit follows, and else closes
  /// one. If only as many are left as are open, each of them closes one.
  func resolveTildeGenerics(_ text: String) -> String {
    var parts = text.split(separator: "~", omittingEmptySubsequences: false)
    var result = String(parts.removeFirst())
    var open = 0
    for (index, part) in parts.enumerated() {
      let left = parts.count - index // this `~` and those behind it
      let opensType = left > open + 1 && part.first.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false
      if opensType {
        open += 1
        result += "<"
      } else if open > 0 {
        open -= 1
        result += ">"
      } else {
        result += "~"
      }
      result += part
    }
    return result
  }

  // MARK: - Annotation Parsing

  /// The text of `<<text>>`.
  mutating func parseAnnotationText() -> String {
    advance() // consume <<
    var text = ""
    while !isAtEnd, current.kind != .chevronClose, current.kind != .newline { text += advance().lexeme }
    if case .chevronClose = current.kind { advance() }
    return text.trimmingCharacters(in: .whitespaces)
  }

  mutating func annotate(_ name: String, with text: String, from start: Int) {
    classes[name]?.annotation = text
    annotations.append(ClassAnnotation(className: name, annotation: text, range: range(from: start)))
  }

  /// `<<interface>> Shape`, or `<<interface>>` on the line before `class Shape`.
  mutating func parseStandaloneAnnotation() {
    let start = position
    let text = parseAnnotationText()
    let end = position
    skipTrivia()
    if current.kind != .kwClass, let reference = parseClassReference() {
      keep(reference)
      annotate(reference.name, with: text, from: start)
      return skipUnrecognized()
    }

    skipTriviaAndNewlines()
    if case .kwClass = current.kind {
      pendingAnnotation = (text, start)
    } else {
      diagnostics.append(.warning(
        "Annotation has no associated class",
        at: tokens[start..<end].content?.range ?? current.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    }
  }

  // MARK: - Namespace Parsing

  mutating func parseNamespace() {
    let start = position
    advance() // consume 'namespace'
    var name = ""
    while !isAtEnd, current.kind != .braceOpen, current.kind != .newline {
      let token = advance()
      if token.isContent { name += token.lexeme }
    }

    guard case .braceOpen = current.kind else {
      reportSkipped(from: start, "Expected '{' after namespace name", code: .expectedToken)
      return
    }
    guard !stack.isReached else {
      position = tokens.skipOverlyDeepBlock(
        at: position, opens: { $0 == .braceOpen }, closes: { $0 == .braceClose }, diagnostics: &diagnostics
      )
      return
    }
    advance() // consume {

    openNamespaces.append([])
    parseBody(insideNamespace: true)
    if case .braceClose = current.kind {
      advance()
    } else {
      diagnostics.append(.error(
        "Unclosed namespace block",
        at: current.range,
        code: MermaidDiagnosticCode.unclosedBlock.rawValue
      ))
    }
    closeNamespace(name, from: start)
  }

  /// A namespace has the classes that are declared in it, or named in it for the first time. The namespaces around it
  /// have them too.
  @inline(never)
  mutating func closeNamespace(_ name: String, from start: Int) {
    let names = openNamespaces.removeLast()
    if let outer = openNamespaces.indices.last { openNamespaces[outer] += names }
    if namespaces[name] == nil { namespaceNames.append(name) }
    let range = range(from: start)
    namespaces[name, default: NamespaceDraft(range: range)].add(names, range: range)
  }

  // MARK: - Note Parsing

  mutating func parseNote() {
    let start = position
    advance() // consume 'note'
    skipTrivia()

    var reference: ClassReference?
    if current.kind == .identifier("for") {
      advance()
      skipTrivia()
      reference = parseClassReference()
    }

    let text: String
    if case .stringLiteral(let str) = current.kind {
      text = extractStringContent(str)
      advance()
    } else {
      text = consumeRestOfLine(isLabel: true)
    }
    if text.isEmpty {
      position = start
    } else {
      if let reference { keep(reference) }
      notes.append(ClassNote(text: text, forClass: reference?.name, range: range(from: start)))
    }
    skipUnrecognized()
  }

  // MARK: - Style Parsing (classDef, style, click)

  mutating func parseClassDef() {
    let startRange = current.range
    advance() // consume 'classDef'
    skipTrivia()

    guard let name = consumeName() else {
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

    guard let nodeId = consumeName() else {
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

    guard let nodeId = consumeName() else {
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

  /// `fill:#f9f,stroke:#333`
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

  /// `A "1" --> "2" B : text` or `A : +int x`
  mutating func parseRelationshipOrMember() {
    let start = position
    if current.kind.relationship != nil {
      skipToEndOfLine()
      return reportSkipped(from: start, "Expected class name before relationship arrow", code: .syntaxError)
    }
    guard let from = parseClassReference() else { return skipUnrecognized() }

    if case .colon = current.kind {
      advance()
      skipTrivia()
      keep(from)
      if case .chevronOpen = current.kind {
        annotate(from.name, with: parseAnnotationText(), from: start)
      } else if let member = parseMember(endsAtSemicolon: true) {
        classes[from.name]?.members.append(member)
      }
      return skipUnrecognized()
    }

    let fromCardinality = parseCardinality()
    guard let (type, marker) = current.kind.relationship else {
      position = start
      return skipUnrecognized()
    }
    let arrow = advance()
    skipTrivia()
    let toCardinality = parseCardinality()
    guard let to = parseClassReference() else {
      skipToEndOfLine()
      return reportSkipped(from: start, "Expected class name after relationship arrow", code: .syntaxError)
    }
    keep(from)
    keep(to)

    var label: String?
    if case .colon = current.kind {
      advance()
      label = consumeRestOfLine(isLabel: true)
    }

    let isDashed = !arrow.lexeme.contains("--")
    let ends = arrow.lexeme.components(separatedBy: isDashed ? ".." : "--").map(ClassRelationshipMarker.init(symbol:))
    let direction: RelationshipDirection =
      switch (ends[0] == marker, ends[1] == marker) {
      case (true, true) where marker != .none: .bidirectional
      case (true, false): .rightToLeft
      default: .leftToRight
      }
    relationships.append(ClassRelationship(
      from: from.name,
      to: to.name,
      type: type,
      direction: direction,
      startMarker: ends[0],
      endMarker: ends[1],
      isDashed: isDashed,
      label: label,
      fromCardinality: fromCardinality,
      toCardinality: toCardinality,
      range: range(from: start)
    ))
    skipUnrecognized()
  }

  /// `"1"` or `"0..*"` beside an arrow.
  mutating func parseCardinality() -> String? {
    guard case .stringLiteral(let text) = current.kind else { return nil }
    advance()
    skipTrivia()
    return extractStringContent(text)
  }

  // MARK: - Helpers

  /// The text up to the end of the line or up to a `;`. In a label the `;` of an entity code such as `#lt;` ends nothing.
  mutating func consumeRestOfLine(isLabel: Bool = false) -> String {
    var text = ""
    while !isAtEnd, current.kind != .newline {
      if current.kind == .semicolon, !(isLabel && endsWithEntityName(text)) { break }
      text += advance().lexeme
    }
    return text.trimmingCharacters(in: .whitespaces)
  }

  /// Whether `text` ends like `a #lt`.
  func endsWithEntityName(_ text: String) -> Bool {
    let name = text.reversed().prefix { $0.isLetter || $0.isNumber }
    return !name.isEmpty && text.dropLast(name.count).last == "#"
  }

  /// Extract content from a string literal (removing surrounding quotes).
  func extractStringContent(_ literal: String) -> String {
    var result = literal
    if result.hasPrefix("\"") { result = String(result.dropFirst()) }
    if result.hasSuffix("\"") { result = String(result.dropLast()) }
    return result
  }
}

// MARK: - Drafts

/// A class as a statement names it: `A`, `A~T~`, `A["label"]` or `A:::red`.
private struct ClassReference {
  let name: String
  let generic: String?
  let label: String?
  let styleClasses: [String]
  let range: SourceRange
}

/// What the text has said about a class so far.
private struct ClassDraft {
  var label: String?
  var generic: String?
  var members: [ClassMember] = []
  var annotation: String?
  var styleClasses: [String] = []
  /// The `class` statement, or else the first use.
  var range: SourceRange
  var isDeclared = false

  init(range: SourceRange) {
    self.range = range
  }

  mutating func add(_ reference: ClassReference) {
    generic = reference.generic ?? generic
    label = reference.label ?? label
    for name in reference.styleClasses where !styleClasses.contains(name) { styleClasses.append(name) }
  }

  mutating func declare(at range: SourceRange) {
    if !isDeclared { self.range = range }
    isDeclared = true
  }

  func definition(id: String) -> ClassDefinition {
    ClassDefinition(
      id: id, label: label, generic: generic, members: members, annotation: annotation, styleClasses: styleClasses, range: range
    )
  }
}

/// The classes of a namespace, each once, from all of its blocks. The range is that of the last block.
private struct NamespaceDraft {
  private(set) var classNames: [String] = []
  private(set) var range: SourceRange
  private var known: Set<String> = []

  init(range: SourceRange) {
    self.range = range
  }

  mutating func add(_ names: [String], range: SourceRange) {
    self.range = range
    for name in names where known.insert(name).inserted { classNames.append(name) }
  }
}

// MARK: - Arrows

private extension MermaidTokenKind {
  /// The relationship that an arrow stands for, and the marker that tells so. Nil for any other token.
  var relationship: (type: ClassRelationshipType, marker: ClassRelationshipMarker)? {
    switch self {
    case .classArrowInherit: (.inheritance, .hollowTriangle)
    case .classArrowRealization: (.realization, .hollowTriangle)
    case .classArrowComposition: (.composition, .filledDiamond)
    case .classArrowAggregation: (.aggregation, .hollowDiamond)
    case .classLollipopLeft, .classLollipopRight: (.lollipop, .circle)
    case .classArrowAssociation: (.association, .arrow)
    case .classArrowDependency: (.dependency, .arrow)
    case .classArrowLink: (.link, .none)
    case .classArrowDashedLink: (.dashed, .none)
    default: nil
    }
  }
}

private extension ClassRelationshipMarker {
  /// What stands on one side of the line in an arrow.
  init(symbol: String) {
    switch symbol {
    case "<|", "|>": self = .hollowTriangle
    case "*": self = .filledDiamond
    case "o": self = .hollowDiamond
    case "()": self = .circle
    case "<", ">": self = .arrow
    default: self = .none
    }
  }
}
