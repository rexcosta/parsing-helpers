import DiagramRenderer
import SwiftUI

/// Shows a DBML text as a picture, in its natural size. It is empty if there is nothing to draw.
///
/// ```swift
/// DbmlView("Table users {\n id integer [pk]\n}")
/// ```
///
/// To see what was wrong in the text, or to draw a long text outside of the main actor, make the drawing first and show
/// that: `DbmlRenderer().render(text)`.
public struct DbmlView: View {
  private enum Content: Equatable {
    case text(String, DiagramStyle)
    case drawing(DbmlDrawing)
  }

  private let content: Content

  public init(_ text: String, style: DiagramStyle = .dbml) {
    content = .text(text, style)
  }

  public init(_ drawing: DbmlDrawing) {
    content = .drawing(drawing)
  }

  public var body: some View {
    DiagramView(drawing)
  }

  private var drawing: DbmlDrawing {
    switch content {
    case .text(let text, let style): DbmlRenderer(style: style).render(text)
    case .drawing(let drawing): drawing
    }
  }
}
