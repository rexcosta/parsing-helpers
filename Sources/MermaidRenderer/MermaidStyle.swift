import DiagramRenderer
import SwiftUI

extension DiagramStyle {
  /// The look of a Mermaid picture, if an app gives no other: groups with a solid border and a light filling, and arrows
  /// with round corners. Its colours are for a light background.
  public static let mermaid = DiagramStyle(
    edgeCurveMode: .roundedCorners,
    groupFillColor: Color(white: 0.97),
    groupStrokePattern: .solid
  )
}
