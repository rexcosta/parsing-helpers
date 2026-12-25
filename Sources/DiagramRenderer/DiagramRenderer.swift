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
    nodeTables: [String: NodeTable] = [:],
    edgeLabels: [String: String] = [:],
    sourceLabels: [String: String] = [:],
    targetLabels: [String: String] = [:]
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
      EdgeDrawing.drawLabel(edge.label, text: edgeLabels[edge.id], margin: CGSize(width: 4, height: 2), in: &context, style: style)
      // Close to these texts is the head of their line.
      EdgeDrawing.drawLabel(edge.sourceLabel, text: sourceLabels[edge.id], margin: .zero, in: &context, style: style)
      EdgeDrawing.drawLabel(edge.targetLabel, text: targetLabels[edge.id], margin: .zero, in: &context, style: style)
    }
    for box in boxes {
      NodeDrawing.draw(box, in: &context, style: style, labelText: nodeLabels[box.id], table: nodeTables[box.id])
    }
  }
}
