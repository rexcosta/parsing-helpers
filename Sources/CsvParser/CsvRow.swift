import Foundation
import ParserCore

public struct CsvRow: Sendable, Equatable, Codable {
  /// Ordered field values for this row.
  public let fields: [CsvField]

  /// The source range of this row in the original input.
  public let range: SourceRange

  /// 0-based logical row index (data rows only, excludes header and comments).
  public let index: Int

  /// 0-based line number in the original source (includes comments and blanks).
  public let sourceLineNumber: Int

  /// Per-row diagnostics for streaming inspection.
  public let diagnostics: [Diagnostic]

  /// Header names, populated from document header (for streaming ergonomics).
  public let columnNames: [String]?

  public init(
    fields: [CsvField], range: SourceRange, index: Int,
    sourceLineNumber: Int, diagnostics: [Diagnostic] = [],
    columnNames: [String]? = nil
  ) {
    self.fields = fields
    self.range = range
    self.index = index
    self.sourceLineNumber = sourceLineNumber
    self.diagnostics = diagnostics
    self.columnNames = columnNames
  }

  /// Access a field by column name. Uses the row's own `columnNames` if available, otherwise the provided parameter.
  public func field(named name: String, columnNames: [String]? = nil) -> CsvField? {
    let names = columnNames ?? self.columnNames
    guard let names else { return nil }
    guard let idx = names.firstIndex(of: name) else { return nil }
    guard idx < fields.count else { return nil }
    return fields[idx]
  }
}
