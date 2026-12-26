import LayoutEngine
import SwiftUI

/// The parts of a finished picture. Each module that turns a text into a picture has a type of its own with them.
package protocol DrawingParts {
  /// The places of all boxes and arrows. Nil if there is nothing to draw.
  var layout: LayoutResult? { get set }
  var nodeLabels: [String: String] { get set }
  var nodeTables: [String: NodeTable] { get set }
  var edgeLabels: [String: String] { get set }
  var sourceLabels: [String: String] { get set }
  var targetLabels: [String: String] { get set }
  var style: DiagramStyle { get set }
}

extension DrawingParts {
  /// Puts a title into the middle above the picture, where the layout has room for it.
  package mutating func addTitle(_ title: String, size: Size, top: Double, id: String) {
    guard !title.isEmpty, let width = layout?.size.width else { return }
    layout?.nodes.append(PositionedNode(
      id: id, x: (width - size.width) / 2, y: top, width: size.width, height: size.height, shape: .rectangle, children: []
    ))
    nodeLabels[id] = title
    style.nodeStyles[id] = NodeStyleOverride(fillColor: style.edgeLabelBackground, strokeColor: .clear, fontColor: style.edgeFontColor)
  }
}

extension DiagramView {
  /// Nil if there is nothing to draw.
  package init?(_ drawing: some DrawingParts) {
    guard let layout = drawing.layout else { return nil }
    self.init(
      result: layout, style: drawing.style, nodeLabels: drawing.nodeLabels, nodeTables: drawing.nodeTables, edgeLabels: drawing.edgeLabels,
      sourceLabels: drawing.sourceLabels, targetLabels: drawing.targetLabels
    )
  }
}

extension DiagramStyle {
  /// The look of a picture that is made from a text: groups with a solid border and a light filling, and arrows with round
  /// corners. Its colours are for a light background.
  package static let picture = DiagramStyle(
    edgeCurveMode: .roundedCorners,
    groupFillColor: Color(white: 0.97),
    groupStrokePattern: .solid
  )
}
