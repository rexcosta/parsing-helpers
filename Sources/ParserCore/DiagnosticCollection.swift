import Foundation

public struct DiagnosticCollection: Sendable, Equatable, Codable, Sequence {
  private var diagnostics: [Diagnostic]

  public init() {
    self.diagnostics = []
  }

  public init(_ diagnostics: [Diagnostic]) {
    self.diagnostics = diagnostics
  }

  public mutating func append(_ diagnostic: Diagnostic) {
    diagnostics.append(diagnostic)
  }

  public var count: Int { diagnostics.count }

  public var isEmpty: Bool { diagnostics.isEmpty }

  public var hasErrors: Bool {
    diagnostics.contains { $0.severity == .error }
  }

  public var hasWarnings: Bool {
    diagnostics.contains { $0.severity == .warning }
  }

  public var errors: [Diagnostic] {
    diagnostics.filter { $0.severity == .error }
  }

  public var warnings: [Diagnostic] {
    diagnostics.filter { $0.severity == .warning }
  }

  public var all: [Diagnostic] { diagnostics }

  public func makeIterator() -> IndexingIterator<[Diagnostic]> {
    diagnostics.makeIterator()
  }
}
