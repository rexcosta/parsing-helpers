import ParserCore

/// The top-level diagram enum representing any parsed Mermaid diagram.
///
/// Each case wraps a diagram-specific AST type. The parser determines the diagram
/// type from the declaration keyword and constructs the appropriate case.
public enum Diagram: Sendable, Equatable, Codable {
  /// A flowchart or graph diagram.
  case flowchart(FlowchartDiagram)
  /// A sequence diagram.
  case sequence(SequenceDiagram)
  /// A class diagram.
  case classDiagram(ClassDiagramAST)
  /// A state diagram.
  case state(StateDiagram)
  /// An entity-relationship diagram.
  case erDiagram(ERDiagram)
  /// A gitgraph diagram.
  case gitgraph(GitgraphDiagram)
  /// A timeline diagram.
  case timeline(TimelineDiagram)
  /// A Gantt chart diagram.
  case gantt(GanttDiagram)
}
