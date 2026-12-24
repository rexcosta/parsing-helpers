import Testing
import Foundation
import MermaidParser
import MermaidCore
import ParserCore

// MARK: - AC-Traced Parser + Router Tests
// Covers: API-05 through API-15, GP-01 through GP-26, and FD-01, FD-08, FD-14, FD-21, FD-25 and EH-06
// from mermaid-core-acceptance-criteria.md

@Suite("MermaidParser AC Tests")
struct MermaidParserACTests {

  let parser = MermaidParser()

  // MARK: - API-05: Synchronous parse method

  @Test("API-05: parse(_:) returns MermaidParseResult synchronously")
  func api05_syncParse() {
    let result = parser.parse("flowchart TD\n  A --> B")
    #expect(result.diagram != nil)
  }

  // MARK: - API-07: Parse raw text (lexer invoked internally)

  @Test("API-07: parse(_:) invokes lexer internally from raw text")
  func api07_rawTextParse() {
    let result = parser.parse("sequenceDiagram\n  Alice->>Bob: Hello")
    #expect(result.tokens.count > 0, "Parser should internally tokenize")
    #expect(result.diagram != nil)
  }

  // MARK: - API-08: Parser is stateless

  @Test("API-08: Parser is stateless between calls")
  func api08_stateless() {
    let result1 = parser.parse("flowchart TD\n  A --> B")
    let result2 = parser.parse("sequenceDiagram\n  Alice->>Bob: Hello")
    let result3 = parser.parse("flowchart TD\n  A --> B")

    // Same input should produce same output regardless of prior calls
    if case .flowchart = result1.diagram, case .sequence = result2.diagram, case .flowchart = result3.diagram {
      // expected
    } else {
      Issue.record("Parser should produce consistent results across calls")
    }
    #expect(result1.tokens.count == result3.tokens.count)
  }

  // MARK: - API-09: Parser is Sendable

  @Test("API-09: MermaidParser conforms to Sendable")
  func api09_sendable() {
    let p = MermaidParser()
    let sendable: any Sendable = p
    #expect(sendable is MermaidParser)
  }

  @Test("API-09: MermaidParser is safe to use from concurrent tasks")
  func api09_concurrentSafety() async {
    let p = MermaidParser()
    await withTaskGroup(of: Bool.self) { group in
      for _ in 0..<10 {
        group.addTask {
          let result = p.parse("flowchart TD\n  A --> B")
          return result.diagram != nil
        }
      }
      for await success in group {
        #expect(success)
      }
    }
  }

  // MARK: - API-10: MermaidParseResult structure

  @Test("API-10: MermaidParseResult contains diagram, tokens, diagnostics, isValid")
  func api10_parseResultStructure() {
    let result = parser.parse("flowchart TD\n  A --> B")
    let _ = result.diagram      // Diagram? field
    let _ = result.tokens       // [MermaidToken] field
    let _ = result.diagnostics  // DiagnosticCollection field
    let _ = result.isValid      // Bool computed property
  }

  // MARK: - API-11: Diagram enum dispatch

  @Test("API-11: Flowchart produces .flowchart case")
  func api11_flowchartCase() {
    let result = parser.parse("flowchart TD\n  A --> B")
    if case .flowchart = result.diagram {
      // expected
    } else {
      Issue.record("Expected .flowchart case")
    }
  }

  @Test("API-11: graph keyword produces .flowchart case")
  func api11_graphAlias() {
    let result = parser.parse("graph TD\n  A --> B")
    if case .flowchart = result.diagram {
      // expected
    } else {
      Issue.record("Expected .flowchart for graph keyword")
    }
  }

  @Test("API-11: Sequence diagram produces .sequence case")
  func api11_sequenceCase() {
    let result = parser.parse("sequenceDiagram\n  Alice->>Bob: Hello")
    if case .sequence = result.diagram {
      // expected
    } else {
      Issue.record("Expected .sequence case")
    }
  }

  @Test("API-11: Class diagram produces .classDiagram case")
  func api11_classCase() {
    let result = parser.parse("classDiagram\n  class Animal")
    if case .classDiagram = result.diagram {
      // expected
    } else {
      Issue.record("Expected .classDiagram case")
    }
  }

  @Test("API-11: classDiagram-v2 produces .classDiagram case")
  func api11_classV2Case() {
    let result = parser.parse("classDiagram-v2\n  class Animal")
    if case .classDiagram = result.diagram {
      // expected
    } else {
      Issue.record("Expected .classDiagram for classDiagram-v2")
    }
  }

  @Test("API-11: State diagram produces .state case")
  func api11_stateCase() {
    let result = parser.parse("stateDiagram-v2\n  [*] --> Active")
    if case .state = result.diagram {
      // expected
    } else {
      Issue.record("Expected .state case")
    }
  }

  @Test("API-11: ER diagram produces .erDiagram case")
  func api11_erCase() {
    let result = parser.parse("erDiagram\n  CUSTOMER ||--o{ ORDER : places")
    if case .erDiagram = result.diagram {
      // expected
    } else {
      Issue.record("Expected .erDiagram case")
    }
  }

  @Test("API-11: Gitgraph produces .gitgraph case")
  func api11_gitgraphCase() {
    let result = parser.parse("gitGraph\n  commit")
    if case .gitgraph = result.diagram {
      // expected
    } else {
      Issue.record("Expected .gitgraph case")
    }
  }

  @Test("API-11: Timeline produces .timeline case")
  func api11_timelineCase() {
    let result = parser.parse("timeline\n  title History\n  section Ancient\n    3000BC : Pyramids")
    if case .timeline = result.diagram {
      // expected
    } else {
      Issue.record("Expected .timeline case")
    }
  }

  @Test("API-11: Gantt produces .gantt case")
  func api11_ganttCase() {
    let result = parser.parse("gantt\n  title Project\n  dateFormat YYYY-MM-DD\n  section Build\n  Task1 :2024-01-01, 30d")
    if case .gantt = result.diagram {
      // expected
    } else {
      Issue.record("Expected .gantt case")
    }
  }

  // MARK: - API-13: Diagnostics in source order

  @Test("API-13: Diagnostics are collected in source order")
  func api13_diagnosticsInOrder() {
    // Parse something that may produce diagnostics
    let result = parser.parse("flowchart TD\n  A --> B")
    // Even if no diagnostics, the collection should be iterable
    for diagnostic in result.diagnostics {
      #expect(diagnostic.range.start.offset >= 0)
    }
  }

  @Test("API-13, EH-02: an unterminated directive is reported in its place among the other diagnostics")
  func api13_directiveInOrder() {
    let result = parser.parse("flowchart LR\n  A -->\n  %%{init: {}\n  B -->\n")
    #expect(result.diagnostics.map(\.range.start.line) == [1, 2, 3])
  }

  // MARK: - API-15: Fatal parse produces nil diagram

  @Test("API-15: Unknown diagram type produces nil diagram and isValid=false")
  func api15_fatalParseNilDiagram() {
    let result = parser.parse("unknownDiagram\n  something")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
  }

  @Test("API-15: Empty input produces nil diagram and isValid=false")
  func api15_emptyInputNilDiagram() {
    let result = parser.parse("")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
  }

  // MARK: - Tokenize API

  @Test("MermaidParser.tokenize returns tokens without parsing")
  func tokenizeAPI() {
    let tokens = parser.tokenize("flowchart TD\n  A --> B")
    #expect(!tokens.isEmpty)
    #expect(tokens.last?.isEOF == true)
    // First token should be the flowchart keyword
    #expect(tokens[0].kind == .kwFlowchart)
  }

  // MARK: - parseFile API

  @Test("MermaidParser.parseFile reads and parses a file")
  func parseFileAPI() throws {
    let tempDir = FileManager.default.temporaryDirectory
    let fileURL = tempDir.appendingPathComponent("test_\(UUID().uuidString).mmd")
    let content = "flowchart TD\n  A --> B\n"
    try content.write(to: fileURL, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: fileURL) }

    let result = try parser.parseFile(at: fileURL)
    #expect(result.diagram != nil)
    if case .flowchart = result.diagram {
      // expected
    } else {
      Issue.record("Expected flowchart from file parse")
    }
  }

  @Test("MermaidParser.parseFile throws for nonexistent file")
  func parseFileNotFound() {
    let badURL = URL(fileURLWithPath: "/tmp/nonexistent_\(UUID().uuidString).mmd")
    #expect(throws: (any Error).self) {
      try parser.parseFile(at: badURL)
    }
  }

  // MARK: - Init

  @Test("MermaidParser init is public and takes no arguments")
  func publicInit() {
    let _ = MermaidParser()
    // Compiles = passes
  }

  // MARK: - GP-01/GP-02: Diagram detection from first significant token

  @Test("GP-01: Diagram type from first non-whitespace, non-comment token")
  func gp01_firstSignificantToken() {
    // Comments before declaration should be skipped
    let result = parser.parse("%% comment\nflowchart TD\n  A --> B")
    if case .flowchart = result.diagram {
      // expected
    } else {
      Issue.record("Expected flowchart even with leading comment")
    }
  }

  @Test("GP-01: Whitespace before declaration is fine")
  func gp01_whitespaceBeforeDecl() {
    let result = parser.parse("  \n  flowchart TD\n  A --> B")
    #expect(result.diagram != nil)
  }

  // MARK: - GP-04: Empty input handling

  @Test("GP-04: Empty input (only eof) produces error diagnostic")
  func gp04_emptyInput() {
    let result = parser.parse("")
    #expect(result.diagram == nil)
    #expect(result.diagnostics.hasErrors)
  }

  // MARK: - GP-05: Comments-only input

  @Test("GP-05: Input with only comments produces error")
  func gp05_commentsOnly() {
    let result = parser.parse("%% just a comment\n%% another comment")
    #expect(result.diagram == nil)
    #expect(result.diagnostics.hasErrors)
  }

  // MARK: - GP-06: Unrecognized keyword

  @Test("GP-06: Unrecognized declaration keyword produces error")
  func gp06_unrecognizedKeyword() {
    let result = parser.parse("pieDiagram\n  \"A\" : 30")
    #expect(result.diagram == nil)
    #expect(result.diagnostics.hasErrors)
  }

  // MARK: - Frontmatter extraction

  @Test("Frontmatter is extracted and attached to diagram AST")
  func frontmatterExtraction() {
    let source = "---\ntitle: My Diagram\n---\nflowchart LR\n  A --> B"
    let result = parser.parse(source)
    #expect(result.diagram != nil)
    if case .flowchart(let d) = result.diagram {
      #expect(d.frontmatter != nil)
      #expect(d.frontmatter?.title == "My Diagram")
      #expect(d.frontmatter?.rawYAML.contains("title") == true)
    } else {
      Issue.record("Expected flowchart with frontmatter")
    }
  }

  @Test("No frontmatter when not present")
  func noFrontmatter() {
    let result = parser.parse("flowchart TD\n  A --> B")
    if case .flowchart(let d) = result.diagram {
      #expect(d.frontmatter == nil)
    }
  }

  // MARK: - Directive extraction

  @Test("Directives are extracted and attached to diagram AST")
  func directiveExtraction() {
    let source = "%%{init: {\"theme\": \"dark\"}}%%\nflowchart LR\n  A --> B"
    let result = parser.parse(source)
    if case .flowchart(let d) = result.diagram {
      #expect(!d.directives.isEmpty)
      #expect(d.directives.first?.type == .initialize)
    } else {
      Issue.record("Expected flowchart with directives")
    }
  }

  @Test("Multiple directives are extracted")
  func multipleDirectives() {
    let source = "%%{init: {\"theme\": \"dark\"}}%%\n%%{init: {\"logLevel\": 1}}%%\nflowchart TD\n  A --> B"
    let result = parser.parse(source)
    if case .flowchart(let d) = result.diagram {
      #expect(d.directives.count >= 2)
    } else {
      Issue.record("Expected flowchart with multiple directives")
    }
  }

  // MARK: - FD-01/FD-08/FD-21/FD-25/EH-06: Frontmatter and directives in every diagram

  /// One small source per diagram type, with a nested block where the type has one.
  static let diagrams = [
    "flowchart LR\n  A --> B\n  subgraph S\n    C --> D\n  end",
    "sequenceDiagram\n  participant A\n  A->>B: hi\n  loop x\n    B->>A: yo\n  end",
    "classDiagram\n  class A {\n    +run()\n  }\n  A <|-- B",
    "stateDiagram-v2\n  [*] --> A\n  state C {\n    a --> b\n  }",
    "erDiagram\n  A ||--o{ B : has\n  A {\n    int id\n  }",
    "gitGraph\n  commit\n  branch dev\n  commit\n  checkout main\n  merge dev",
    "timeline\n  title T\n  section S\n  2024 : x",
    "gantt\n  title T\n  section S\n  a :a1, 2024-01-01, 1d",
  ]

  /// Takes the directives and the frontmatter out of a diagram. Returns what is left, and both of them.
  private func split(_ diagram: Diagram?) -> (Diagram?, [Directive], FrontmatterConfig?) {
    var rest = diagram
    var directives: [Directive] = []
    var frontmatter: FrontmatterConfig?
    func take(_ d: inout [Directive], _ f: inout FrontmatterConfig?) {
      swap(&directives, &d)
      swap(&frontmatter, &f)
    }
    switch diagram {
    case .flowchart(var d): take(&d.directives, &d.frontmatter); rest = .flowchart(d)
    case .sequence(var d): take(&d.directives, &d.frontmatter); rest = .sequence(d)
    case .classDiagram(var d): take(&d.directives, &d.frontmatter); rest = .classDiagram(d)
    case .state(var d): take(&d.directives, &d.frontmatter); rest = .state(d)
    case .erDiagram(var d): take(&d.directives, &d.frontmatter); rest = .erDiagram(d)
    case .gitgraph(var d): take(&d.directives, &d.frontmatter); rest = .gitgraph(d)
    case .timeline(var d): take(&d.directives, &d.frontmatter); rest = .timeline(d)
    case .gantt(var d): take(&d.directives, &d.frontmatter); rest = .gantt(d)
    case nil: break
    }
    return (rest, directives, frontmatter)
  }

  // A comment of the same length gives every other token the same position, so whole diagrams can be compared.

  @Test("FD-21: a directive on any line reads like a comment", arguments: diagrams)
  func fd21_directiveOnAnyLine(source: String) {
    let directive = #"%%{init: {"theme": "dark"}}%%"#
    let comment = "%% " + String(repeating: "x", count: directive.count - 3)
    let lines = source.components(separatedBy: "\n")
    for position in 0...lines.count { // the blank first line makes every diagram start at the same token
      func with(_ line: String) -> MermaidParseResult {
        var copy = lines
        copy.insert(line, at: position)
        return parser.parse("\n" + copy.joined(separator: "\n"))
      }
      let (diagram, directives, _) = split(with(directive).diagram)
      #expect(directives.map(\.content) == [#"{"theme": "dark"}"#], "line \(position)")
      #expect(diagram == with(comment).diagram, "line \(position)")
      #expect(with(directive).diagnostics == with(comment).diagnostics, "line \(position)")
    }
  }

  @Test("FD-01, FD-25: frontmatter reads like comments in every diagram", arguments: diagrams)
  func fd01_frontmatterInEveryDiagram(source: String) {
    let (diagram, _, frontmatter) = split(parser.parse("---\ntitle: T\n---\n" + source).diagram)
    #expect(frontmatter?.title == "T" && frontmatter?.rawYAML == "title: T")
    #expect(frontmatter?.range.end == SourcePosition(offset: 16, line: 2, column: 3))
    #expect(diagram == parser.parse("%%x\n%%xxxxxx\n%%x\n" + source).diagram)
  }

  @Test("FD-08: only a top-level title counts, without its quotes", arguments: [
    ("title: \"A: b\"", "A: b"), ("title: 'x'", "x"),
    ("config:\n  title: no\ntitle: yes", "yes"), ("config:\n  title: no", nil),
  ])
  func fd08_title(yaml: String, expected: String?) {
    #expect(split(parser.parse("---\n\(yaml)\n---\nflowchart LR\n  A").diagram).2?.title == expected)
  }

  @Test("FD-03, FD-17: the closing --- is indented like the opening one, or not at all", arguments: [
    ("  ---\n  title: T\n  ---\n", true), ("\t---\n\ttitle: T\n\t---\n", true), ("  ---\n  title: T\n---\n", true),
    ("\n \n  ---\n  title: T\n  ---\n", true), ("  ---\ntitle: T\n---\n", true), ("---\n# c\n\n  config:\n    title: no\n  title: T\n---\n", true),
    ("---\ntitle: T\n  ---\n", false), ("  ---\n  title: T\n    ---\n", false),
  ])
  func fd03_indentedFrontmatter(frontmatter: String, isClosed: Bool) {
    let source = frontmatter + "  flowchart LR\n  A --> B"
    let result = MermaidParser().parse(source)
    #expect((result.diagram != nil) == isClosed)
    #expect(result.tokens.map(\.lexeme).joined() == source)
    if case .flowchart(let diagram)? = result.diagram { #expect(diagram.frontmatter?.title == "T") }
  }

  @Test("EH-06, FD-14: a block without an end is reported")
  func eh06_unterminatedBlocks() {
    let directive = parser.parse("%%{init: {}\nflowchart LR\n  A --> B")
    #expect(directive.diagram != nil)
    #expect(directive.diagnostics.errors.map(\.message) == ["Unterminated directive; expected `}%%`"])
    let frontmatter = parser.parse("---\ntitle: T\nflowchart LR\n  A --> B")
    #expect(frontmatter.diagnostics.errors.first?.message == "Unterminated frontmatter; expected closing `---`")
  }

  // MARK: - GP-15 to GP-21: Directions

  /// The texts of the four diagrams that have a direction, with `keyword` as theirs.
  private static func diagrams(direction keyword: String) -> [String] {
    [
      "flowchart \(keyword)\nA --> B", "classDiagram\ndirection \(keyword)\nA --> B",
      "stateDiagram-v2\ndirection \(keyword)\nA --> B", "erDiagram\ndirection \(keyword)\nA ||--|| B : x",
    ]
  }

  private func direction(in result: MermaidParseResult) -> MermaidDirection? {
    switch result.diagram {
    case .flowchart(let diagram): diagram.direction == .LR ? .leftToRight : nil
    case .classDiagram(let diagram): diagram.direction
    case .state(let diagram): diagram.direction
    case .erDiagram(let diagram): diagram.direction
    default: nil
    }
  }

  @Test("GP-15, GP-20: a direction is read in upper and lower case", arguments: ["LR", "lr", "Lr"])
  func gp20_directionInAnyCase(keyword: String) {
    for source in Self.diagrams(direction: keyword) {
      let result = parser.parse(source)
      #expect(direction(in: result) == .leftToRight, "\(source)")
      #expect(result.diagnostics.isEmpty, "\(source)")
    }
  }

  @Test("GP-21: an unknown direction has no effect, and is reported")
  func gp21_unknownDirection() {
    for source in Self.diagrams(direction: "XY") {
      let result = parser.parse(source)
      #expect(result.diagram != nil && direction(in: result) == nil, "\(source)")
      #expect(result.diagnostics.count == 1, "\(source)")
    }
  }

  // MARK: - Tokens always present in result

  @Test("MermaidParseResult.tokens is always populated even on error")
  func tokensAlwaysPresent() {
    let errorResult = parser.parse("unknownDiagram\n  something")
    #expect(!errorResult.tokens.isEmpty, "Tokens should still be produced even on error")
    #expect(errorResult.tokens.last?.isEOF == true)
  }

  // MARK: - Whitespace-only input

  @Test("Whitespace-only input produces error")
  func whitespaceOnly() {
    let result = parser.parse("   \n  \n  \t  ")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
  }
}
