import DiagramRenderer
import MermaidCore
import MermaidParser
import ParserCore

/// Turns a Mermaid text into a drawing.
///
/// ```swift
/// let drawing = MermaidRenderer().render("flowchart LR\n A[Start] --> B{Ready?}")
/// MermaidView(drawing)
/// ```
///
/// The same text and style always give the same drawing.
public struct MermaidRenderer: Sendable {
  /// The look of the drawing. What the text says about single boxes and arrows comes on top.
  public var style: DiagramStyle

  public init(style: DiagramStyle = .mermaid) {
    self.style = style
  }

  /// The drawing of a text. It never fails: a text with mistakes gives a drawing of what could be read, or none, and
  /// the diagnostics.
  public func render(_ text: String) -> MermaidDrawing {
    let result = MermaidParser().parse(text)
    var drawing = MermaidDrawing(layout: nil, style: style, diagnostics: result.diagnostics)
    switch result.diagram {
    case .flowchart(let diagram):
      return DrawingGraph(diagram, style: style).drawing(diagnostics: result.diagnostics)
    case .state(let diagram):
      return DrawingGraph(diagram, style: style).drawing(diagnostics: result.diagnostics)
    case .classDiagram(let diagram):
      return DrawingGraph(diagram, style: style).drawing(diagnostics: result.diagnostics)
    case .erDiagram(let diagram):
      return DrawingGraph(diagram, style: style).drawing(diagnostics: result.diagnostics)
    case .sequence(let diagram):
      return SequenceLayout(diagram, style: style).drawing(diagnostics: result.diagnostics)
    case nil:
      break
    case .gitgraph, .timeline, .gantt:
      drawing.diagnostics.append(Self.notDrawn(result.tokens))
    }
    return drawing
  }

  /// The message about a kind of diagram that can only be read, at its keyword.
  private static func notDrawn(_ tokens: [MermaidToken]) -> Diagnostic {
    let keywords: [MermaidTokenKind] = [.kwGitGraph, .kwTimeline, .kwGantt]
    let keyword = tokens.first { keywords.contains($0.kind) }
    return .warning(
      "'\(keyword?.lexeme ?? "")' cannot be drawn yet", at: keyword?.range ?? .empty,
      code: MermaidDiagnosticCode.unsupportedDiagram.rawValue
    )
  }
}
