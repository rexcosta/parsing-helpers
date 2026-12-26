import DiagramRenderer
import LayoutEngine
import ParserCore

/// A DBML text as a picture: the places of all boxes and lines, their texts, and how they look.
///
/// `DbmlView` shows it. An app that draws by itself hands the parts to `DiagramRenderer`.
///
/// A table has its name in the text as ID in `layout`: `users`, `core.users`, `"order items"`. The schema `public` is left
/// out. The ID of an enum is `Enum job_status`, and the one of a group is `TableGroup sales`.
public struct DbmlDrawing: Sendable, Equatable {
  /// The places of all boxes and lines. Nil if there is nothing to draw.
  public var layout: LayoutResult?
  /// The titles of the groups and the texts of the notes, by their id in `layout`.
  public var nodeLabels: [String: String]
  /// What stands in the boxes of tables and enums, by their id in `layout`.
  public var nodeTables: [String: NodeTable]
  /// The names of the relationships, by the id of their line in `layout`.
  public var edgeLabels: [String: String]
  /// The columns at the starts of the lines, such as "id", by their id in `layout`.
  public var sourceLabels: [String: String]
  /// The columns at the ends of the lines, such as "user_id", by their id in `layout`.
  public var targetLabels: [String: String]
  /// The style that the renderer was made with, and the ends of the lines.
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
    style: DiagramStyle = .dbml,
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

extension DbmlDrawing: DrawingParts {}
