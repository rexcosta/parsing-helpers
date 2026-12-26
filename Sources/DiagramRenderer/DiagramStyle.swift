import SwiftUI

/// Global styling for diagram rendering with per-node/per-edge overrides.
public struct DiagramStyle: Sendable, Equatable {
  public var nodeFillColor: Color
  public var nodeStrokeColor: Color
  public var nodeStrokeWidth: Double
  public var nodeFontSize: Double
  public var nodeFontColor: Color

  public var edgeStrokeColor: Color
  public var edgeStrokeWidth: Double
  public var edgeFontSize: Double
  public var edgeFontColor: Color
  public var edgeLabelBackground: Color

  public var arrowStyle: ArrowStyle
  public var arrowSize: Double

  public var edgeCurveMode: EdgeCurveMode

  public var groupFillColor: Color
  public var groupStrokeColor: Color
  public var groupStrokeWidth: Double
  public var groupCornerRadius: Double
  public var groupStrokePattern: GroupStrokePattern

  public var nodeStyles: [String: NodeStyleOverride]
  public var edgeStyles: [String: EdgeStyleOverride]

  public init(
    nodeFillColor: Color = .white,
    nodeStrokeColor: Color = .black,
    nodeStrokeWidth: Double = 1.5,
    nodeFontSize: Double = 14,
    nodeFontColor: Color = .black,
    edgeStrokeColor: Color = .gray,
    edgeStrokeWidth: Double = 1.5,
    edgeFontSize: Double = 12,
    edgeFontColor: Color = .black,
    edgeLabelBackground: Color = .white.opacity(0.85),
    arrowStyle: ArrowStyle = .arrow,
    arrowSize: Double = 8,
    edgeCurveMode: EdgeCurveMode = .straight,
    groupFillColor: Color = .gray.opacity(0.05),
    groupStrokeColor: Color = .gray.opacity(0.4),
    groupStrokeWidth: Double = 1,
    groupCornerRadius: Double = 8,
    groupStrokePattern: GroupStrokePattern = .dashed(),
    nodeStyles: [String: NodeStyleOverride] = [:],
    edgeStyles: [String: EdgeStyleOverride] = [:]
  ) {
    self.nodeFillColor = nodeFillColor
    self.nodeStrokeColor = nodeStrokeColor
    self.nodeStrokeWidth = nodeStrokeWidth
    self.nodeFontSize = nodeFontSize
    self.nodeFontColor = nodeFontColor
    self.edgeStrokeColor = edgeStrokeColor
    self.edgeStrokeWidth = edgeStrokeWidth
    self.edgeFontSize = edgeFontSize
    self.edgeFontColor = edgeFontColor
    self.edgeLabelBackground = edgeLabelBackground
    self.arrowStyle = arrowStyle
    self.arrowSize = arrowSize
    self.edgeCurveMode = edgeCurveMode
    self.groupFillColor = groupFillColor
    self.groupStrokeColor = groupStrokeColor
    self.groupStrokeWidth = groupStrokeWidth
    self.groupCornerRadius = groupCornerRadius
    self.groupStrokePattern = groupStrokePattern
    self.nodeStyles = nodeStyles
    self.edgeStyles = edgeStyles
  }

  public static let `default` = DiagramStyle()

  // MARK: - Style Resolution

  func resolvedNodeFill(for id: String) -> Color { nodeStyles[id]?.fillColor ?? nodeFillColor }
  func resolvedNodeStroke(for id: String) -> Color { nodeStyles[id]?.strokeColor ?? nodeStrokeColor }
  func resolvedNodeStrokeWidth(for id: String) -> Double { nodeStyles[id]?.strokeWidth ?? nodeStrokeWidth }
  func resolvedNodeFontColor(for id: String) -> Color { nodeStyles[id]?.fontColor ?? nodeFontColor }
  func resolvedEdgeStroke(for id: String) -> Color { edgeStyles[id]?.strokeColor ?? edgeStrokeColor }
  func resolvedEdgeStrokeWidth(for id: String) -> Double { edgeStyles[id]?.strokeWidth ?? edgeStrokeWidth }
  func resolvedTargetArrow(for id: String) -> ArrowStyle { edgeStyles[id]?.arrowStyle ?? arrowStyle }
  func resolvedSourceArrow(for id: String) -> ArrowStyle { edgeStyles[id]?.sourceArrowStyle ?? .none }
}

/// Per-node style override. Nil fields fall back to DiagramStyle defaults.
public struct NodeStyleOverride: Sendable, Equatable {
  public var fillColor: Color?
  public var strokeColor: Color?
  public var strokeWidth: Double?
  public var fontColor: Color?
  /// Nil means a solid line around a box, and `groupStrokePattern` around a group.
  public var strokePattern: GroupStrokePattern?
  /// The filling of the inner circle of `.doubleCircle`. Nil means the filling of the box.
  public var innerFillColor: Color?
  /// Whether a box stands behind all lines, as groups do. Nil means in front of them.
  public var isBehindLines: Bool?

  public init(
    fillColor: Color? = nil,
    strokeColor: Color? = nil,
    strokeWidth: Double? = nil,
    fontColor: Color? = nil,
    strokePattern: GroupStrokePattern? = nil,
    innerFillColor: Color? = nil,
    isBehindLines: Bool? = nil
  ) {
    self.fillColor = fillColor
    self.strokeColor = strokeColor
    self.strokeWidth = strokeWidth
    self.fontColor = fontColor
    self.strokePattern = strokePattern
    self.innerFillColor = innerFillColor
    self.isBehindLines = isBehindLines
  }
}

/// Per-edge style override. Nil fields fall back to DiagramStyle defaults.
///
/// For an end without an arrow, write out `ArrowStyle.none`. The two arrow fields are optional, so a plain `.none` means nil there.
public struct EdgeStyleOverride: Sendable, Equatable {
  public var strokeColor: Color?
  public var strokeWidth: Double?
  public var arrowStyle: ArrowStyle?
  public var sourceArrowStyle: ArrowStyle?
  /// Nil means a solid line.
  public var strokePattern: GroupStrokePattern?

  public init(
    strokeColor: Color? = nil,
    strokeWidth: Double? = nil,
    arrowStyle: ArrowStyle? = nil,
    sourceArrowStyle: ArrowStyle? = nil,
    strokePattern: GroupStrokePattern? = nil
  ) {
    self.strokeColor = strokeColor
    self.strokeWidth = strokeWidth
    self.arrowStyle = arrowStyle
    self.sourceArrowStyle = sourceArrowStyle
    self.strokePattern = strokePattern
  }
}
