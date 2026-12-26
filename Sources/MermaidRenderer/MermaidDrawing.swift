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
  /// What stands in boxes with rows, such as classes, by their id in `layout`.
  public var nodeTables: [String: NodeTable]
  /// The texts of the arrows, by their id in `layout`.
  public var edgeLabels: [String: String]
  /// The texts at the starts of the arrows, such as "1", by their id in `layout`.
  public var sourceLabels: [String: String]
  /// The texts at the ends of the arrows, such as "0..*", by their id in `layout`.
  public var targetLabels: [String: String]
  /// The style that the renderer was made with, and what the text says about single boxes and arrows.
  public var style: DiagramStyle
  /// What the parser reported, and what cannot be drawn.
  public var diagnostics: DiagnosticCollection

  public init(
    layout: LayoutResult?,
    nodeLabels: [String: String] = [:],
    nodeTables: [String: NodeTable] = [:],
    edgeLabels: [String: String] = [:],
    sourceLabels: [String: String] = [:],
    targetLabels: [String: String] = [:],
    style: DiagramStyle = .mermaid,
    diagnostics: DiagnosticCollection = DiagnosticCollection()
  ) {
    self.layout = layout
    self.nodeLabels = nodeLabels
    self.nodeTables = nodeTables
    self.edgeLabels = edgeLabels
    self.sourceLabels = sourceLabels
    self.targetLabels = targetLabels
    self.style = style
    self.diagnostics = diagnostics
  }
}

extension MermaidDrawing: DrawingParts {}
