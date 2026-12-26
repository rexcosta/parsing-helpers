import DiagramRenderer
import SwiftUI

/// Shows a Mermaid text as a picture, in its natural size. It is empty if there is nothing to draw.
///
/// ```swift
/// MermaidView("flowchart LR\n A[Start] --> B{Ready?}")
/// ```
///
/// To see what was wrong in the text, or to draw a long text outside of the main actor, make the drawing first and show
/// that: `MermaidRenderer().render(text)`.
public struct MermaidView: View {
  private enum Content: Equatable {
    case text(String, DiagramStyle)
    case drawing(MermaidDrawing)
  }

  private let content: Content

  public init(_ text: String, style: DiagramStyle = .mermaid) {
    content = .text(text, style)
  }

  public init(_ drawing: MermaidDrawing) {
    content = .drawing(drawing)
  }

  public var body: some View {
    DiagramView(drawing)
  }

  private var drawing: MermaidDrawing {
    switch content {
    case .text(let text, let style): MermaidRenderer(style: style).render(text)
    case .drawing(let drawing): drawing
    }
  }
}
