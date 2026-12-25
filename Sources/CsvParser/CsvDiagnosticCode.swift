import Foundation

public enum CsvDiagnosticCode: String, Sendable, Equatable, Codable {
  case unterminatedQuotedField
  case invalidCharacterAfterQuote
  case unquotedFieldContainsQuote
  case duplicateColumnName
  case inconsistentFieldCount
  case ambiguousDelimiter
  case commentLineSkipped
  case invalidConfiguration
  case typeMismatch
  case schemaMismatch
  case missingRequiredColumn
  case extraColumn
  case nullRequiredField
  case fieldSizeLimitExceeded
  case intOverflow
  case doubleOverflow
  case invalidEncoding
  case largeDetectionSample
  case fileReadFailed
}
