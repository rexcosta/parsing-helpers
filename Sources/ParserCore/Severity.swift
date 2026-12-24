import Foundation

public enum Severity: Int, Sendable, Equatable, Hashable, Comparable, Codable {
  case info = 0
  case warning = 1
  case error = 2

  public static func < (lhs: Severity, rhs: Severity) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}
