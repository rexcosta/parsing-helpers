import MermaidParser
import ParserTestUtilities
import Testing

@Suite("Mermaid stored as UTF-16")
struct MermaidUTF16Tests {
  /// The first line of a diagram, and lines that can come again and again.
  static let diagrams = [
    ("flowchart TD\n", "%% é\nsubgraph s [é]\n  A[é] -->|é| B(\"é\")\n  B -- é --> C{é}\nend\nstyle A fill:#abc\n"),
    ("sequenceDiagram\n", "participant A as é\nA->>B: é\nNote over A,B: é\nloop é\n  B-->>A: é #233;\nend\n"),
    ("classDiagram\n", "class A[\"é\"] {\n  +String é\n  +b(c) int\n}\nA <|-- B : é\nnote for A \"é\"\n"),
    ("stateDiagram-v2\n", "state \"é\" as a\n[*] --> a : é\nstate b {\n  c --> d\n}\nnote right of a : é\n"),
    ("erDiagram\n", "a ||--o{ b : \"é\"\na {\n  int id PK \"é\"\n}\n"),
    ("gitGraph\n", "commit id: \"é\" tag: \"é\"\n"),
    ("timeline\n", "section é\n  é : é : é\n"),
    ("gantt\n", "section é\n  é :a, 2024-01-01, 30d\n"),
  ]

  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer", arguments: diagrams)
  func text(head: String, part: String) {
    #expect(faultsOfReadingUTF16(head, repeating: part) { MermaidParser().parse($0) } == [])
    #expect(faultsOfReadingUTF16(head, repeating: part) { MermaidParser().tokenize($0) } == [])
  }
}
