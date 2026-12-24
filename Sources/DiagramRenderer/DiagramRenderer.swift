import SwiftUI
import LayoutEngine

/// Draws a complete diagram into a SwiftUI GraphicsContext.
///
/// Must be called from inside a SwiftUI `Canvas` closure.
/// Use `DiagramView` for a ready-made SwiftUI wrapper.
public enum DiagramRenderer {

  public static func draw(
    _ result: LayoutResult,
    in context: inout GraphicsContext,
    style: DiagramStyle = .default,
    nodeLabels: [String: String] = [:],
    edgeLabels: [String: String] = [:]
  ) {
    // A group comes before everything inside it, so it hides nothing.
    var groups: [PositionedNode] = [], boxes: [PositionedNode] = []
    var rest = Array(result.nodes.reversed())
    while let node = rest.popLast() {
      if node.children.isEmpty {
        boxes.append(node)
      } else {
        groups.append(node)
        rest += node.children.reversed()
      }
    }

    for group in groups {
      NodeDrawing.drawGroup(group, in: &context, style: style, labelText: nodeLabels[group.id])
    }
    for edge in result.edges {
      EdgeDrawing.draw(edge, in: &context, style: style)
    }
    for edge in result.edges {
      if let label = edge.label, let text = edgeLabels[edge.id] {
        EdgeDrawing.drawLabel(label, text: text, in: &context, style: style)
      }
    }
    for box in boxes {
      NodeDrawing.draw(box, in: &context, style: style, labelText: nodeLabels[box.id])
    }
  }
}
