import SwiftUI
import LayoutEngine

/// Convenience SwiftUI View that renders a positioned diagram layout.
///
/// Sizes itself to `result.size`. Does not clip or scroll — the caller
/// is responsible for wrapping in a `ScrollView` if the diagram is larger
/// than the available space.
public struct DiagramView: View {
  public var result: LayoutResult
  public var style: DiagramStyle
  public var nodeLabels: [String: String]
  /// What stands in boxes with rows, by node. Such a box needs no text in `nodeLabels`.
  public var nodeTables: [String: NodeTable]
  public var edgeLabels: [String: String]
  /// The texts beside the lines at their sources, by edge.
  public var sourceLabels: [String: String]
  /// The texts beside the lines at their targets, by edge.
  public var targetLabels: [String: String]

  public init(
    result: LayoutResult,
    style: DiagramStyle = .default,
    nodeLabels: [String: String] = [:],
    nodeTables: [String: NodeTable] = [:],
    edgeLabels: [String: String] = [:],
    sourceLabels: [String: String] = [:],
    targetLabels: [String: String] = [:]
  ) {
    self.result = result
    self.style = style
    self.nodeLabels = nodeLabels
    self.nodeTables = nodeTables
    self.edgeLabels = edgeLabels
    self.sourceLabels = sourceLabels
    self.targetLabels = targetLabels
  }

  public var body: some View {
    Canvas { context, _ in
      DiagramRenderer.draw(result, in: &context, style: style, nodeLabels: nodeLabels, nodeTables: nodeTables,
                           edgeLabels: edgeLabels, sourceLabels: sourceLabels, targetLabels: targetLabels)
    }
    .frame(width: result.size.width, height: result.size.height)
  }
}
