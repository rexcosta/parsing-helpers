import DiagramRenderer
import LayoutEngine
import ParserCore

/// A Mermaid text as a picture: the places of all boxes and arrows, their texts, and how they look.
///
/// `MermaidView` shows it. An app that draws by itself hands the parts to `DiagramRenderer`.
public struct MermaidDrawing: Sendable, Equatable {
  /// The places of all boxes and arrows. Nil if there is nothing to draw; then `diagnostics` says why.
  public var layout: LayoutResult?
  /// The texts of the boxes and the titles of the groups, by their id in `layout`.
  public var nodeLabels: [String: String]
  /// The texts of the arrows, by their id in `layout`.
  public var edgeLabels: [String: String]
  /// The style that the renderer was made with, and what the text says about single boxes and arrows.
  public var style: DiagramStyle
  /// What the parser reported, and what cannot be drawn.
  public var diagnostics: DiagnosticCollection

  public init(
    layout: LayoutResult?,
    nodeLabels: [String: String] = [:],
    edgeLabels: [String: String] = [:],
    style: DiagramStyle = .mermaid,
    diagnostics: DiagnosticCollection = DiagnosticCollection()
  ) {
    self.layout = layout
    self.nodeLabels = nodeLabels
    self.edgeLabels = edgeLabels
    self.style = style
    self.diagnostics = diagnostics
  }
}
