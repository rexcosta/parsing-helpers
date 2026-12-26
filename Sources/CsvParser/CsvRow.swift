import Foundation
import ParserCore

public struct CsvRow: Sendable, Equatable, Codable {
  private enum CodingKeys: String, CodingKey { case content = "fields", range, index, sourceLineNumber, diagnostics, columnNames }

  private let content: CsvRowFields

  /// Ordered field values for this row. A row that is too short has a `null` field for each column that it lacks.
  ///
  /// If these are more than half of all fields, they are not kept, but made each time. So a loop over the columns of such a
  /// row should read `fields` only once.
  public var fields: [CsvField] { content.all }

  /// The source range of this row in the original input.
  public let range: SourceRange

  /// 0-based logical row index (data rows only, excludes header and comments).
  public let index: Int

  /// 0-based line number in the original source (includes comments and blanks).
  public let sourceLineNumber: Int

  /// Per-row diagnostics for streaming inspection.
  public internal(set) var diagnostics: [Diagnostic]

  /// Header names, populated from document header (for streaming ergonomics).
  public let columnNames: [String]?

  public init(
    fields: [CsvField], range: SourceRange, index: Int,
    sourceLineNumber: Int, diagnostics: [Diagnostic] = [],
    columnNames: [String]? = nil
  ) {
    self.init(
      content: .whole(ContiguousArray(fields)), range: range, index: index, sourceLineNumber: sourceLineNumber, diagnostics: diagnostics,
      columnNames: columnNames)
  }

  init(content: CsvRowFields, range: SourceRange, index: Int, sourceLineNumber: Int, diagnostics: [Diagnostic], columnNames: [String]?) {
    self.content = content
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
    guard idx < content.count else { return nil }
    return content[idx]
  }
}
