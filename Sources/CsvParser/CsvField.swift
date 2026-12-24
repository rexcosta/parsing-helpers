import Foundation
import ParserCore

public struct CsvField: Sendable, Equatable, Codable {
  /// The raw string content of the field.
  public let value: String

  /// The source range of this field in the original input.
  public let range: SourceRange

  /// Whether the field was enclosed in quote characters.
  public let wasQuoted: Bool

  /// 0-based column position within the row.
  public let columnIndex: Int

  /// Type-inferred value.
  public let typedValue: CsvValue

  public init(value: String, range: SourceRange, wasQuoted: Bool, columnIndex: Int, typedValue: CsvValue? = nil) {
    self.value = value
    self.range = range
    self.wasQuoted = wasQuoted
    self.columnIndex = columnIndex
    self.typedValue = typedValue ?? .string(value)
  }
}
