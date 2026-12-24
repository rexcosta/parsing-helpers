import SwiftUI

/// Stroke pattern for group borders. Avoids exposing SwiftUI StrokeStyle in public API.
public enum GroupStrokePattern: Sendable, Equatable {
  case solid
  case dashed(phase: Double = 0, lengths: [Double] = [6, 3])

  /// Convert to SwiftUI StrokeStyle for internal rendering.
  var strokeStyle: StrokeStyle {
    switch self {
    case .solid:
      return StrokeStyle()
    case .dashed(let phase, let lengths):
      return StrokeStyle(dash: lengths.map { CGFloat($0) }, dashPhase: CGFloat(phase))
    }
  }
}
