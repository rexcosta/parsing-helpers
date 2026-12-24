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
    // 1. Root-level edges
    for edge in result.edges {
      EdgeDrawing.draw(edge, in: &context, style: style)
    }

    // 2. Root-level edge labels
    for edge in result.edges {
      if let label = edge.label, let text = edgeLabels[edge.id] {
        EdgeDrawing.drawLabel(label, text: text, in: &context, style: style)
      }
    }

    // 3. Nodes (groups and leaf nodes)
    for node in result.nodes {
      if node.children.isEmpty {
        NodeDrawing.draw(node, in: &context, style: style, labelText: nodeLabels[node.id])
      } else {
        NodeDrawing.drawGroup(node, in: &context, style: style, labelText: nodeLabels[node.id],
                              nodeLabels: nodeLabels, edgeLabels: edgeLabels, edges: [])
      }
    }
  }
}
