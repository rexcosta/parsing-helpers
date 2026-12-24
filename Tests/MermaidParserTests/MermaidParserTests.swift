import Testing
import MermaidParser
import MermaidCore
import ParserCore

@Suite("MermaidParser Router Tests")
struct MermaidParserTests {

  let parser = MermaidParser()

  // MARK: - Diagram Dispatch

  @Test("Parses flowchart diagram")
  func flowchartDispatch() {
    let result = parser.parse("flowchart LR\n  A --> B")
    #expect(result.diagram != nil)
    if case .flowchart(let d) = result.diagram {
      #expect(d.direction == .LR)
    } else {
      Issue.record("Expected flowchart diagram")
    }
  }

  @Test("Parses graph diagram as flowchart")
  func graphDispatch() {
    let result = parser.parse("graph TD\n  A --> B")
    #expect(result.diagram != nil)
    if case .flowchart = result.diagram {
      // expected
    } else {
      Issue.record("Expected flowchart diagram for graph keyword")
    }
  }

  @Test("Parses sequence diagram")
  func sequenceDispatch() {
    let result = parser.parse("sequenceDiagram\n  Alice->>Bob: Hello")
    #expect(result.diagram != nil)
    if case .sequence = result.diagram {
      // expected
    } else {
      Issue.record("Expected sequence diagram")
    }
  }

  @Test("Parses class diagram")
  func classDispatch() {
    let result = parser.parse("classDiagram\n  class Animal")
    #expect(result.diagram != nil)
    if case .classDiagram = result.diagram {
      // expected
    } else {
      Issue.record("Expected class diagram")
    }
  }

  @Test("Parses state diagram")
  func stateDispatch() {
    let result = parser.parse("stateDiagram-v2\n  [*] --> Active")
    #expect(result.diagram != nil)
    if case .state = result.diagram {
      // expected
    } else {
      Issue.record("Expected state diagram")
    }
  }

  @Test("Parses ER diagram")
  func erDispatch() {
    let result = parser.parse("erDiagram\n  CUSTOMER ||--o{ ORDER : places")
    #expect(result.diagram != nil)
    if case .erDiagram = result.diagram {
      // expected
    } else {
      Issue.record("Expected ER diagram")
    }
  }

  @Test("Parses gitgraph diagram")
  func gitgraphDispatch() {
    let result = parser.parse("gitGraph\n  commit")
    #expect(result.diagram != nil)
    if case .gitgraph = result.diagram {
      // expected
    } else {
      Issue.record("Expected gitgraph diagram")
    }
  }

  @Test("Parses timeline diagram")
  func timelineDispatch() {
    let result = parser.parse("timeline\n  title History\n  section Ancient\n    3000BC : Pyramids")
    #expect(result.diagram != nil)
    if case .timeline = result.diagram {
      // expected
    } else {
      Issue.record("Expected timeline diagram")
    }
  }

  @Test("Parses gantt diagram")
  func ganttDispatch() {
    let result = parser.parse("gantt\n  title Project\n  dateFormat YYYY-MM-DD\n  section Build\n  Task1 :2024-01-01, 30d")
    #expect(result.diagram != nil)
    if case .gantt = result.diagram {
      // expected
    } else {
      Issue.record("Expected gantt diagram")
    }
  }

  // MARK: - Error Handling

  @Test("Empty input produces error")
  func emptyInput() {
    let result = parser.parse("")
    #expect(result.diagram == nil)
    #expect(result.diagnostics.hasErrors)
  }

  @Test("Whitespace-only input produces error")
  func whitespaceOnlyInput() {
    let result = parser.parse("   \n  \n  ")
    #expect(result.diagram == nil)
    #expect(result.diagnostics.hasErrors)
  }

  @Test("Unknown diagram type produces error")
  func unknownDiagramType() {
    let result = parser.parse("unknownDiagram\n  something")
    #expect(result.diagram == nil)
    #expect(result.diagnostics.hasErrors)
  }

  // MARK: - Tokenize API

  @Test("Tokenize returns tokens")
  func tokenize() {
    let tokens = parser.tokenize("flowchart LR\n  A --> B")
    #expect(!tokens.isEmpty)
    #expect(tokens.last?.isEOF == true)
  }

  // MARK: - Frontmatter

  @Test("Extracts frontmatter from diagram")
  func frontmatterExtraction() {
    let source = """
    ---
    title: My Diagram
    ---
    flowchart LR
      A --> B
    """
    let result = parser.parse(source)
    #expect(result.diagram != nil)
    if case .flowchart(let d) = result.diagram {
      #expect(d.frontmatter != nil)
      #expect(d.frontmatter?.title == "My Diagram")
    } else {
      Issue.record("Expected flowchart diagram")
    }
  }

  // MARK: - Directives

  @Test("Extracts directives from diagram")
  func directiveExtraction() {
    let source = """
    %%{init: {"theme": "dark"}}%%
    flowchart LR
      A --> B
    """
    let result = parser.parse(source)
    #expect(result.diagram != nil)
    if case .flowchart(let d) = result.diagram {
      #expect(!d.directives.isEmpty)
      #expect(d.directives.first?.type == .initialize)
    } else {
      Issue.record("Expected flowchart diagram")
    }
  }

  // MARK: - Shared Types

  @Test("MermaidParser is Sendable")
  func sendable() {
    let p = MermaidParser()
    Task {
      let _ = p.parse("flowchart LR\n A --> B")
    }
  }
}
