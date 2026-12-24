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
  public var edgeLabels: [String: String]

  public init(
    result: LayoutResult,
    style: DiagramStyle = .default,
    nodeLabels: [String: String] = [:],
    edgeLabels: [String: String] = [:]
  ) {
    self.result = result
    self.style = style
    self.nodeLabels = nodeLabels
    self.edgeLabels = edgeLabels
  }

  public var body: some View {
    Canvas { context, _ in
      DiagramRenderer.draw(result, in: &context, style: style,
                           nodeLabels: nodeLabels, edgeLabels: edgeLabels)
    }
    .frame(width: result.size.width, height: result.size.height)
  }
}
