import DbmlParser
import DiagramRenderer
import ParserCore

/// Turns a DBML text into a drawing.
///
/// ```swift
/// let drawing = DbmlRenderer().render("Table users {\n id integer [pk]\n}")
/// DbmlView(drawing)
/// ```
///
/// The same text and style always give the same drawing.
public struct DbmlRenderer: Sendable {
  /// The look of the drawing. The ends of the lines come from the text.
  public var style: DiagramStyle

  public init(style: DiagramStyle = .dbml) {
    self.style = style
  }

  /// The drawing of a text. It never fails: a text with mistakes gives a drawing of what could be read, or none, and
  /// the diagnostics.
  public func render(_ text: String) -> DbmlDrawing {
    let result = DbmlParser().parse(text)
    var drawing = DbmlDrawing(layout: nil, style: style, diagnostics: result.diagnostics)
    guard let schema = result.schema else { return drawing }
    let resolved = ResolvedSchema(schema, diagnostics: result.diagnostics)
    drawing.diagnostics = resolved.diagnostics
    DrawingGraph(resolved, title: schema.project?.name ?? "", notes: schema.notes, style: style).fill(&drawing)
    return drawing
  }
}
