import SwiftUI

/// Arrow head style for edge endpoints.
public enum ArrowStyle: Sendable, Equatable {
  case none
  case arrow
  case openArrow
  case diamond
  case circle
  case cross
  /// Only the border of an arrow, as for the parent of a class.
  case hollowArrow
  /// Only the border of a diamond.
  case hollowDiamond
  /// Only the border of a circle.
  case hollowCircle
  /// Two bars. This one and the next three say how many there are, as at the lines of ER diagrams.
  case one
  /// A bar and a circle behind it.
  case zeroOrOne
  /// Three toes and a bar behind them.
  case oneOrMore
  /// Three toes and a circle behind them.
  case zeroOrMore
}
