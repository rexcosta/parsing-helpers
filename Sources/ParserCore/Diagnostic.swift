import Foundation

public struct Diagnostic: Sendable, Equatable, Codable, CustomStringConvertible {
  public let severity: Severity
  public let message: String
  public let range: SourceRange
  public let code: String?

  public init(severity: Severity, message: String, range: SourceRange, code: String? = nil) {
    self.severity = severity
    self.message = message
    self.range = range
    self.code = code
  }

  public static func error(_ message: String, at range: SourceRange, code: String? = nil) -> Diagnostic {
    Diagnostic(severity: .error, message: message, range: range, code: code)
  }

  public static func warning(_ message: String, at range: SourceRange, code: String? = nil) -> Diagnostic {
    Diagnostic(severity: .warning, message: message, range: range, code: code)
  }

  public static func info(_ message: String, at range: SourceRange, code: String? = nil) -> Diagnostic {
    Diagnostic(severity: .info, message: message, range: range, code: code)
  }

  public var description: String {
    let severityName: String
    switch severity {
    case .error: severityName = "error"
    case .warning: severityName = "warning"
    case .info: severityName = "info"
    }
    let position = "\(range.start.line + 1):\(range.start.column + 1)"
    if let code {
      return "\(severityName): \(message) (at \(position)) [\(code)]"
    } else {
      return "\(severityName): \(message) (at \(position))"
    }
  }
}
