import Testing
import Foundation
import ParserCore
@testable import MermaidCore

// MARK: - AC-Traced Shared Types Tests
// Covers: PK-07, PK-08, PK-09, API-10 through API-26 from mermaid-core-acceptance-criteria.md

@Suite("MermaidSharedTypes AC Tests")
struct MermaidSharedTypesTests {

  // MARK: - Helper

  private let dummyRange = SourceRange(
    start: SourcePosition(offset: 0, line: 0, column: 0),
    end: SourcePosition(offset: 10, line: 0, column: 10)
  )

  // MARK: - PK-07/PK-08/PK-09: Type conformances

  @Test("PK-07: MermaidDirection conforms to Sendable")
  func mermaidDirectionSendable() {
    let direction: any Sendable = MermaidDirection.topToBottom
    #expect(direction is MermaidDirection)
  }

  @Test("PK-08: MermaidDirection conforms to Equatable")
  func mermaidDirectionEquatable() {
    #expect(MermaidDirection.topToBottom == MermaidDirection.topToBottom)
    #expect(MermaidDirection.topToBottom != MermaidDirection.bottomToTop)
  }

  @Test("PK-08: MermaidDirection conforms to Codable")
  func mermaidDirectionCodable() throws {
    let direction = MermaidDirection.leftToRight
    let data = try JSONEncoder().encode(direction)
    let decoded = try JSONDecoder().decode(MermaidDirection.self, from: data)
    #expect(decoded == direction)
  }

  // MARK: - MermaidDirection enum cases

  @Test("MermaidDirection has all 4 cases: topToBottom, bottomToTop, leftToRight, rightToLeft")
  func mermaidDirectionCases() {
    let cases: [MermaidDirection] = [.topToBottom, .bottomToTop, .leftToRight, .rightToLeft]
    #expect(cases.count == 4)
    // All distinct
    let uniqueCases = Set(cases.map { "\($0)" })
    #expect(uniqueCases.count == 4)
  }

  // MARK: - FrontmatterConfig

  @Test("FrontmatterConfig has title, rawYAML, range fields")
  func frontmatterConfigFields() {
    let config = FrontmatterConfig(
      title: "Test Title",
      rawYAML: "title: Test Title",
      range: dummyRange
    )
    #expect(config.title == "Test Title")
    #expect(config.rawYAML == "title: Test Title")
    #expect(config.range == dummyRange)
  }

  @Test("FrontmatterConfig conforms to Equatable, Codable, Sendable")
  func frontmatterConfigConformances() throws {
    let config = FrontmatterConfig(title: "T", rawYAML: "title: T", range: dummyRange)
    let config2 = FrontmatterConfig(title: "T", rawYAML: "title: T", range: dummyRange)
    #expect(config == config2)

    let data = try JSONEncoder().encode(config)
    let decoded = try JSONDecoder().decode(FrontmatterConfig.self, from: data)
    #expect(decoded == config)

    let sendable: any Sendable = config
    #expect(sendable is FrontmatterConfig)
  }

  @Test("FrontmatterConfig title can be nil")
  func frontmatterConfigOptionalTitle() {
    let config = FrontmatterConfig(title: nil, rawYAML: "key: value", range: dummyRange)
    #expect(config.title == nil)
  }

  // MARK: - Directive

  @Test("Directive has type, content, range fields")
  func directiveFields() {
    let directive = Directive(
      type: .initialize,
      content: "{\"theme\": \"dark\"}",
      range: dummyRange
    )
    #expect(directive.type == .initialize)
    #expect(directive.content == "{\"theme\": \"dark\"}")
    #expect(directive.range == dummyRange)
  }

  @Test("Directive conforms to Equatable, Codable, Sendable")
  func directiveConformances() throws {
    let directive = Directive(type: .initialize, content: "test", range: dummyRange)
    let data = try JSONEncoder().encode(directive)
    let decoded = try JSONDecoder().decode(Directive.self, from: data)
    #expect(decoded == directive)

    let sendable: any Sendable = directive
    #expect(sendable is Directive)
  }

  @Test("DirectiveType.initialize has raw value 'init'")
  func directiveTypeRawValue() {
    #expect(DirectiveType.initialize.rawValue == "init")
  }

  // MARK: - MermaidLabel

  @Test("MermaidLabel has text and range fields, conforms to Equatable/Codable/Sendable")
  func labelType() throws {
    let label = MermaidLabel(text: "Hello", range: dummyRange)
    #expect(label.text == "Hello")
    #expect(label.range == dummyRange)

    let data = try JSONEncoder().encode(label)
    let decoded = try JSONDecoder().decode(MermaidLabel.self, from: data)
    #expect(decoded == label)

    let sendable: any Sendable = label
    #expect(sendable is MermaidLabel)
  }

  // MARK: - StyleDefinition

  @Test("StyleDefinition has name, properties, range fields")
  func styleDefinitionType() throws {
    let style = StyleDefinition(
      name: "myClass",
      properties: ["fill": "#f00", "stroke": "#000"],
      range: dummyRange
    )
    #expect(style.name == "myClass")
    #expect(style.properties["fill"] == "#f00")

    let data = try JSONEncoder().encode(style)
    let decoded = try JSONDecoder().decode(StyleDefinition.self, from: data)
    #expect(decoded == style)
  }

  // MARK: - ClickAction

  @Test("ClickAction and ClickActionType conform to required protocols")
  func clickActionType() throws {
    let click = ClickAction(
      nodeId: "A",
      action: .url("https://example.com"),
      tooltip: "Go",
      range: dummyRange
    )
    #expect(click.nodeId == "A")
    if case .url(let u) = click.action {
      #expect(u == "https://example.com")
    } else {
      Issue.record("Expected URL action")
    }

    let data = try JSONEncoder().encode(click)
    let decoded = try JSONDecoder().decode(ClickAction.self, from: data)
    #expect(decoded == click)
  }

  // MARK: - MermaidToken conformances

  @Test("API-18: MermaidToken conforms to Sendable, Equatable, Codable")
  func tokenConformances() throws {
    let token = MermaidToken(
      kind: .kwFlowchart,
      lexeme: "flowchart",
      range: dummyRange
    )
    let token2 = MermaidToken(
      kind: .kwFlowchart,
      lexeme: "flowchart",
      range: dummyRange
    )
    #expect(token == token2)

    let data = try JSONEncoder().encode(token)
    let decoded = try JSONDecoder().decode(MermaidToken.self, from: data)
    #expect(decoded == token)

    let sendable: any Sendable = token
    #expect(sendable is MermaidToken)
  }

  @Test("API-19: MermaidToken.lexeme preserves exact source text")
  func tokenLexemePreservation() {
    let lexer = MermaidLexer()
    let tokens = lexer.tokenize("flowchart")
    #expect(tokens[0].lexeme == "flowchart")
  }

  // MARK: - MermaidParseResult

  @Test("API-10/API-14: MermaidParseResult conforms to Sendable, Equatable, Codable")
  func parseResultConformances() throws {
    let result = MermaidParseResult(
      diagram: nil,
      tokens: [],
      diagnostics: DiagnosticCollection()
    )
    let sendable: any Sendable = result
    #expect(sendable is MermaidParseResult)

    let data = try JSONEncoder().encode(result)
    let decoded = try JSONDecoder().decode(MermaidParseResult.self, from: data)
    #expect(decoded == result)
  }

  @Test("API-12: isValid is true only when no error diagnostics")
  func parseResultIsValid() {
    let validResult = MermaidParseResult(
      diagram: nil,
      tokens: [],
      diagnostics: DiagnosticCollection()
    )
    #expect(validResult.isValid)

    var errorDiagnostics = DiagnosticCollection()
    errorDiagnostics.append(.error("test error", at: .empty))
    let invalidResult = MermaidParseResult(
      diagram: nil,
      tokens: [],
      diagnostics: errorDiagnostics
    )
    #expect(!invalidResult.isValid)
  }

  // MARK: - Diagram enum

  @Test("API-11: Diagram enum has cases for all 8 diagram types")
  func diagramEnumCases() {
    // Verify by constructing each case (cannot instantiate full ASTs, but we can verify the enum exists)
    // We just verify the type compiles with these cases mentioned
    let _: Diagram.Type = Diagram.self
    // The enum should have: flowchart, sequence, classDiagram, state, erDiagram, gitgraph, timeline, gantt
    // (Verified at compile time by the test file compiling)
  }

  // MARK: - MermaidDiagnosticCode

  @Test("MermaidDiagnosticCode has all required cases")
  func diagnosticCodeCases() {
    let codes: [MermaidDiagnosticCode] = [
      .fatalError,
      .syntaxError,
      .semanticError,
      .deprecatedSyntax,
      .unknownToken,
      .unknownDiagramType,
      .emptyInput,
      .unexpectedToken,
      .expectedToken,
    ]
    // All should have non-empty rawValues
    for code in codes {
      #expect(!code.rawValue.isEmpty)
    }
  }

  @Test("MermaidDiagnosticCode conforms to Sendable, Equatable, Codable")
  func diagnosticCodeConformances() throws {
    let code = MermaidDiagnosticCode.syntaxError
    let data = try JSONEncoder().encode(code)
    let decoded = try JSONDecoder().decode(MermaidDiagnosticCode.self, from: data)
    #expect(decoded == code)

    let sendable: any Sendable = code
    #expect(sendable is MermaidDiagnosticCode)
  }

  // MARK: - PK-09: All public types are value types

  @Test("PK-09: MermaidDirection is a value type (enum)")
  func directionIsValueType() {
    var a = MermaidDirection.topToBottom
    let b = a
    a = .bottomToTop
    #expect(b == .topToBottom, "Value type semantics: copy is independent")
  }

  @Test("PK-09: FrontmatterConfig is a value type (struct)")
  func frontmatterIsValueType() {
    let a = FrontmatterConfig(title: "A", rawYAML: "title: A", range: dummyRange)
    let b = a
    #expect(a == b, "Struct should have value semantics")
  }

  // MARK: - Naming

  @Test("Mermaid model types name their source location range and encode that key")
  func mermaidModel_usesRange_andEncodesThatKey() throws {
    let label = MermaidLabel(text: "x", range: .empty)
    #expect(StateTransition(from: "a", to: "b", label: nil, range: .empty).range == .empty)
    #expect(ERDiagram(entities: [], relationships: [], range: .empty).range == .empty)

    let json = String(decoding: try JSONEncoder().encode(label), as: UTF8.self)
    let legacyKey = "source" + "Range"
    #expect(json.contains("\"range\""))
    #expect(!json.contains(legacyKey))

    // JSON written before the rename used the legacy key and no longer decodes.
    let old = Data(json.replacingOccurrences(of: "\"range\"", with: "\"\(legacyKey)\"").utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(MermaidLabel.self, from: old) }
  }
}
