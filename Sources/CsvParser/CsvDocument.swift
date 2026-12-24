import Foundation
import ParserCore

public struct CsvDocument: Sendable, Equatable {
  /// Column names from the header row; `nil` if no header row was configured.
  public let columnNames: [String]?

  /// Parsed data rows (excludes the header row).
  public let rows: [CsvRow]

  /// The delimiter that was used (detected or configured).
  public let delimiter: Character

  /// All diagnostics collected during parsing.
  public let diagnostics: DiagnosticCollection

  /// Number of columns (from header or first data row).
  public let columnCount: Int

  /// The file URL when created via `parseFile(at:)` or `parseFileStream(at:)`; `nil` when created via string-based APIs.
  public let sourceURL: URL?

  /// Number of data rows.
  public var rowCount: Int { rows.count }

  public init(
    columnNames: [String]?, rows: [CsvRow],
    delimiter: Character, diagnostics: DiagnosticCollection,
    columnCount: Int, sourceURL: URL? = nil
  ) {
    self.columnNames = columnNames
    self.rows = rows
    self.delimiter = delimiter
    self.diagnostics = diagnostics
    self.columnCount = columnCount
    self.sourceURL = sourceURL
  }
}

extension CsvDocument: Codable {
  enum CodingKeys: String, CodingKey {
    case columnNames, rows, delimiter, diagnostics, columnCount, sourceURL
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.columnNames = try container.decodeIfPresent([String].self, forKey: .columnNames)
    self.rows = try container.decode([CsvRow].self, forKey: .rows)
    let delimStr = try container.decode(String.self, forKey: .delimiter)
    self.delimiter = delimStr.first ?? ","
    self.diagnostics = try container.decode(DiagnosticCollection.self, forKey: .diagnostics)
    self.columnCount = try container.decode(Int.self, forKey: .columnCount)
    self.sourceURL = try container.decodeIfPresent(URL.self, forKey: .sourceURL)
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(columnNames, forKey: .columnNames)
    try container.encode(rows, forKey: .rows)
    try container.encode(String(delimiter), forKey: .delimiter)
    try container.encode(diagnostics, forKey: .diagnostics)
    try container.encode(columnCount, forKey: .columnCount)
    try container.encode(sourceURL, forKey: .sourceURL)
  }
}
