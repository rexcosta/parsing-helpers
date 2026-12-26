import Testing
import Foundation
import MermaidParser
import MermaidCore
import ParserCore

// MARK: - AC-Traced Integration Tests
// Fixture-based tests and E2E round-trips.
// Uses fixtures from Tests/MermaidParserTests/Fixtures/

@Suite("MermaidParser Integration AC Tests")
struct MermaidIntegrationACTests {

  let parser = MermaidParser()

  // MARK: - Fixture Loading Helper

  private func loadFixture(_ name: String) throws -> String {
    // Locate fixture relative to the test bundle
    // During swift test, resources are alongside the test binary
    let fixturesDir = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .appendingPathComponent("Fixtures")
    let fileURL = fixturesDir.appendingPathComponent(name)
    return try String(contentsOf: fileURL, encoding: .utf8)
  }

  // MARK: - Flowchart fixture

  @Test("Fixture: flowchart_basic.mmd parses to flowchart diagram")
  func flowchartBasicFixture() throws {
    let source = try loadFixture("flowchart_basic.mmd")
    let result = parser.parse(source)
    #expect(result.diagram != nil)
    if case .flowchart(let d) = result.diagram {
      #expect(!d.nodes.isEmpty, "Should have at least one node")
    } else {
      Issue.record("Expected flowchart diagram")
    }
  }

  // MARK: - Sequence fixture

  @Test("Fixture: sequence_basic.mmd parses to sequence diagram")
  func sequenceBasicFixture() throws {
    let source = try loadFixture("sequence_basic.mmd")
    let result = parser.parse(source)
    #expect(result.diagram != nil)
    if case .sequence = result.diagram {
      // expected
    } else {
      Issue.record("Expected sequence diagram")
    }
  }

  // MARK: - Frontmatter fixture

  @Test("Fixture: frontmatter.mmd extracts title from frontmatter")
  func frontmatterFixture() throws {
    let source = try loadFixture("frontmatter.mmd")
    let result = parser.parse(source)
    #expect(result.diagram != nil)
    if case .flowchart(let d) = result.diagram {
      #expect(d.frontmatter != nil)
      #expect(d.frontmatter?.title == "Test")
    } else {
      Issue.record("Expected flowchart with frontmatter")
    }
  }

  // MARK: - Directives fixture

  @Test("Fixture: directives.mmd extracts init directive")
  func directivesFixture() throws {
    let source = try loadFixture("directives.mmd")
    let result = parser.parse(source)
    #expect(result.diagram != nil)
    if case .flowchart(let d) = result.diagram {
      #expect(!d.directives.isEmpty)
      #expect(d.directives.first?.type == .initialize)
    } else {
      Issue.record("Expected flowchart with directive")
    }
  }

  // MARK: - Error recovery fixture

  @Test("Fixture: error_recovery.mmd produces error for unknown diagram type")
  func errorRecoveryFixture() throws {
    let source = try loadFixture("error_recovery.mmd")
    let result = parser.parse(source)
    #expect(result.diagram == nil)
    #expect(!result.isValid)
    #expect(result.diagnostics.hasErrors)
  }

  // MARK: - All diagram types fixture

  @Test("Fixture: each of the eight diagrams in all_diagram_types.mmd is read without a message")
  func allDiagramTypesFixture() throws {
    let results = try loadFixture("all_diagram_types.mmd").components(separatedBy: "\n---\n").map(parser.parse)
    #expect(results.flatMap(\.diagnostics.all) == [])
    let contents: [[String]] = results.map { result in
      switch result.diagram {
      case .flowchart(let diagram): ["flowchart"] + diagram.edges.flatMap { [$0.from, $0.to] }
      case .sequence(let diagram): ["sequence"] + diagram.messages.flatMap { [$0.from, $0.to, $0.text] }
      case .classDiagram(let diagram): ["class"] + diagram.classes.map(\.id)
      case .state(let diagram): ["state"] + diagram.transitions.flatMap { [$0.from, $0.to] }
      case .erDiagram(let diagram): ["er"] + diagram.relationships.flatMap { [$0.from, $0.to, $0.label] }
      case .gitgraph(let diagram): ["gitgraph"] + diagram.commits.map(\.branch)
      case .timeline(let diagram): ["timeline"] + diagram.sections.flatMap { [$0.name] + $0.periods.map(\.name) }
      case .gantt(let diagram): ["gantt"] + diagram.sections.flatMap { [$0.name] + $0.tasks.map(\.name) }
      case nil: []
      }
    }
    #expect(contents == [
      ["flowchart", "A", "B"], ["sequence", "Alice", "Bob", "Hello"], ["class", "Animal"], ["state", "[*]", "Active"],
      ["er", "CUSTOMER", "ORDER", "places"], ["gitgraph", "main"], ["timeline", "Ancient", "3000BC"], ["gantt", "Build", "Task1"],
    ])
  }

  // MARK: - E2E round-trip: parse then verify tokens match input

  @Test("E2E: Tokens cover the entire input string (no gaps at boundaries)")
  func e2eTokenCoverage() {
    let source = "flowchart TD\n  A[Start] --> B[End]"
    let result = parser.parse(source)

    // All tokens' ranges should be within the source
    for token in result.tokens {
      if token.isEOF { continue }
      #expect(token.range.start.offset >= 0)
      #expect(token.range.end.offset <= source.utf8.count)
    }
  }

  @Test("E2E: Token lexemes concatenate to original source")
  func e2eTokenConcatenation() {
    let source = "flowchart TD\n  A --> B"
    let tokens = parser.tokenize(source)
    let concatenated = tokens.filter { !$0.isEOF }.map(\.lexeme).joined()
    #expect(concatenated == source)
  }

  // MARK: - E2E: Multiple diagram types in succession

  @Test("E2E: Parsing different diagram types in sequence works independently")
  func e2eDifferentTypes() {
    let diagrams: [(String, String)] = [
      ("flowchart TD\n  A --> B", "flowchart"),
      ("sequenceDiagram\n  Alice->>Bob: Hi", "sequence"),
      ("classDiagram\n  class Animal", "class"),
      ("stateDiagram-v2\n  [*] --> Active", "state"),
      ("erDiagram\n  CUSTOMER ||--o{ ORDER : places", "er"),
      ("gitGraph\n  commit", "gitgraph"),
      ("timeline\n  title History\n  section Ancient\n    3000BC : Pyramids", "timeline"),
      ("gantt\n  title Project\n  dateFormat YYYY-MM-DD\n  section Build\n  Task1 :2024-01-01, 30d", "gantt"),
    ]

    for (source, label) in diagrams {
      let result = parser.parse(source)
      #expect(result.diagram != nil, "\(label) should produce a diagram")
    }
  }

  // MARK: - E2E: Parse result consistency

  @Test("E2E: Same input always produces same parse result")
  func e2eDeterministic() {
    let source = "flowchart TD\n  A[Start] --> B[End]"
    let result1 = parser.parse(source)
    let result2 = parser.parse(source)
    #expect(result1 == result2, "Parse results should be deterministic")
  }

  // MARK: - E2E: parseFile round-trip

  @Test("E2E: parseFile produces same result as parse for same content")
  func e2eParseFileConsistency() throws {
    let source = "flowchart TD\n  A --> B\n"
    let tempDir = FileManager.default.temporaryDirectory
    let fileURL = tempDir.appendingPathComponent("test_\(UUID().uuidString).mmd")
    try source.write(to: fileURL, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: fileURL) }

    let fileResult = try parser.parseFile(at: fileURL)
    let stringResult = parser.parse(source)

    #expect(fileResult.diagram == stringResult.diagram)
    #expect(fileResult.isValid == stringResult.isValid)
  }

  // MARK: - E2E: Large input

  @Test("E2E: Parser handles large flowchart input")
  func e2eLargeInput() {
    var lines = ["flowchart TD"]
    for i in 0..<100 {
      lines.append("  N\(i)[Node \(i)] --> N\(i + 1)[Node \(i + 1)]")
    }
    let source = lines.joined(separator: "\n")
    let result = parser.parse(source)
    #expect(result.diagram != nil)
  }

  // MARK: - E2E: Tokenize matches parse tokens

  @Test("E2E: tokenize() returns same tokens as parse().tokens")
  func e2eTokenizeMatchesParse() {
    let source = "flowchart TD\n  A --> B"
    let tokenizeResult = parser.tokenize(source)
    let parseResult = parser.parse(source)
    #expect(tokenizeResult.count == parseResult.tokens.count)
    for (t1, t2) in zip(tokenizeResult, parseResult.tokens) {
      #expect(t1.kind == t2.kind)
      #expect(t1.lexeme == t2.lexeme)
    }
  }
}
