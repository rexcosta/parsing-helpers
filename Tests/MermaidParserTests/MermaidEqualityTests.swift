import MermaidCore
import MermaidParser
import ParserCore
import ParserTestUtilities
import Testing

/// The compiler makes the `==` of the diagrams. It finds enough stack, because the parsers stop at a depth at which they have
/// used more themselves. If this fails, one of the types needs `DeepComparison` (ParserCore).
@Suite("Mermaid equality")
struct MermaidEqualityTests {
  /// The first line, what opens a level, two innermost parts, and what closes a level.
  static let blocks = [
    ("flowchart TD\n", "subgraph s\n", "A\n", "B\n", "end\n"),
    ("flowchart TD\n", "subgraph s\nA --> B\n", "C\n", "D\n", "end\n"),
    ("sequenceDiagram\n", "loop x\n", "A->>B: m\n", "A->>B: n\n", "end\n"),
    ("sequenceDiagram\n", "alt x\nA->>B: m\nelse y\n", "A->>B: m\n", "A->>B: n\n", "end\n"),
    ("sequenceDiagram\n", "par x\nand y\n", "A->>B: m\n", "A->>B: n\n", "end\n"),
    ("sequenceDiagram\n", "critical x\noption y\n", "A->>B: m\n", "A->>B: n\n", "end\n"),
    ("stateDiagram-v2\n", "state s {\n", "a --> b\n", "a --> c\n", "}\n"),
    ("stateDiagram-v2\n", "state s {\na --> b\n--\n", "a --> b\n", "a --> c\n", "}\n"),
    ("stateDiagram-v2\n", "state s {\n", "a --> b\n", "a --> c\n", "--\nc --> d\n}\n"),
    ("classDiagram\n", "namespace n {\n", "class A\n", "class B\n", "}\n"),
  ]

  @Test("ParserCore AC-EDG-010: the deepest results can be compared", arguments: blocks)
  func deepest(head: String, open: String, inner: String, otherInner: String, close: String) {
    let text = { (depth: Int, inner: String) in
      head + String(repeating: open, count: depth) + inner + String(repeating: close, count: depth)
    }
    // The limit of the parser is one of the stack. So another caller can get a level less than this one.
    let depth = firstDepth(upTo: 4_096) { MermaidParser().parse(text($0, inner)).diagnostics.hasErrors } - 4
    #expect(depth >= 10)
    #expect(faultsOfDeepEquality(text(depth, inner), other: text(depth, otherInner)) { MermaidParser().parse($0).diagram } == [])
    #expect(faultsOfDeepEquality(text(5_000, inner), other: head) { MermaidParser().parse($0) } == [])
  }
}
