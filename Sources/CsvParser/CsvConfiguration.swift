import Foundation
import ParserCore

public struct CsvConfiguration: Sendable, Equatable {
  /// Field separator character. `nil` enables auto-detection with comma as fallback.
  public var delimiter: Character?

  /// Character used to enclose quoted fields. Default: `"`.
  public var quoteCharacter: Character

  /// Lines starting with this prefix are skipped as comments. `nil` disables comment detection.
  public var commentPrefix: String?

  /// When `true`, the first non-comment record is consumed as column names.
  public var hasHeaderRow: Bool

  /// When `true`, leading/trailing whitespace is trimmed from unquoted fields only.
  public var trimWhitespace: Bool

  /// When `true`, ragged-row warnings are promoted to error-severity diagnostics.
  public var strictMode: Bool

  /// Number of rows to sample for delimiter auto-detection.
  public var autoDetectSampleSize: Int

  /// When `true`, completely blank lines are discarded instead of producing empty rows.
  public var skipBlankLines: Bool

  /// Strings treated as null (in addition to empty unquoted fields).
  public var nullMarkers: [String]

  /// Date format patterns for type inference.
  public var dateFormats: [String]

  /// Additional boolean string mappings (e.g., `["Y": true, "N": false]`).
  public var boolMappings: [String: Bool]?

  /// When `false`, all fields remain raw strings (no type inference is applied).
  public var typeInference: Bool

  /// Force a specific character encoding, bypassing BOM detection.
  public var encoding: String.Encoding?

  /// Maximum allowed field size in characters; fields exceeding this are truncated with a warning diagnostic.
  public var maxFieldSize: Int?

  /// Schema for validation after parsing. `nil` disables schema validation.
  public var schema: CsvSchema?

  public init(
    delimiter: Character? = nil,
    quoteCharacter: Character = "\"",
    commentPrefix: String? = "#",
    hasHeaderRow: Bool = true,
    trimWhitespace: Bool = false,
    strictMode: Bool = false,
    autoDetectSampleSize: Int = 10,
    skipBlankLines: Bool = false,
    nullMarkers: [String] = ["null", "NULL", "NA", "N/A", "NaN"],
    dateFormats: [String] = ["yyyy-MM-dd", "yyyy-MM-dd'T'HH:mm:ssZ"],
    boolMappings: [String: Bool]? = nil,
    typeInference: Bool = true,
    encoding: String.Encoding? = nil,
    maxFieldSize: Int? = nil,
    schema: CsvSchema? = nil
  ) {
    self.delimiter = delimiter
    self.quoteCharacter = quoteCharacter
    self.commentPrefix = commentPrefix
    self.hasHeaderRow = hasHeaderRow
    self.trimWhitespace = trimWhitespace
    self.strictMode = strictMode
    self.autoDetectSampleSize = autoDetectSampleSize
    self.skipBlankLines = skipBlankLines
    self.nullMarkers = nullMarkers
    self.dateFormats = dateFormats
    self.boolMappings = boolMappings
    self.typeInference = typeInference
    self.encoding = encoding
    self.maxFieldSize = maxFieldSize
    self.schema = schema
  }
}

extension CsvConfiguration {
  /// Why no text can be read like this, or nil if one can. With such a configuration there are no rows. A document has this
  /// message among its diagnostics, but a stream has no place for it.
  public var problem: Diagnostic? {
    let lineBreaks: [Character] = ["\n", "\r", "\r\n"]
    var message: String?
    if let delimiter, delimiter == quoteCharacter {
      message = "Delimiter and quote character cannot be the same character '\(delimiter)'"
    } else if let delimiter, lineBreaks.contains(delimiter) {
      message = "A line break cannot be the delimiter"
    } else if lineBreaks.contains(quoteCharacter) {
      message = "A line break cannot be the quote character"
    }
    return message.map { .error($0, at: .empty, code: CsvDiagnosticCode.invalidConfiguration.rawValue) }
  }
}

extension CsvConfiguration: Codable {
  enum CodingKeys: String, CodingKey {
    case delimiter, quoteCharacter, commentPrefix, hasHeaderRow
    case trimWhitespace, strictMode, autoDetectSampleSize, skipBlankLines
    case nullMarkers, dateFormats, boolMappings, typeInference
    case encoding, maxFieldSize, schema
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let delimStr = try container.decodeIfPresent(String.self, forKey: .delimiter)
    self.delimiter = delimStr.flatMap(\.first)
    let quoteStr = try container.decode(String.self, forKey: .quoteCharacter)
    self.quoteCharacter = quoteStr.first ?? "\""
    self.commentPrefix = try container.decodeIfPresent(String.self, forKey: .commentPrefix)
    self.hasHeaderRow = try container.decode(Bool.self, forKey: .hasHeaderRow)
    self.trimWhitespace = try container.decode(Bool.self, forKey: .trimWhitespace)
    self.strictMode = try container.decode(Bool.self, forKey: .strictMode)
    self.autoDetectSampleSize = try container.decode(Int.self, forKey: .autoDetectSampleSize)
    self.skipBlankLines = try container.decode(Bool.self, forKey: .skipBlankLines)
    self.nullMarkers = try container.decodeIfPresent([String].self, forKey: .nullMarkers) ?? ["null", "NULL", "NA", "N/A", "NaN"]
    self.dateFormats = try container.decodeIfPresent([String].self, forKey: .dateFormats) ?? ["yyyy-MM-dd", "yyyy-MM-dd'T'HH:mm:ssZ"]
    self.boolMappings = try container.decodeIfPresent([String: Bool].self, forKey: .boolMappings)
    self.typeInference = try container.decodeIfPresent(Bool.self, forKey: .typeInference) ?? true
    let encodingRaw = try container.decodeIfPresent(UInt.self, forKey: .encoding)
    self.encoding = encodingRaw.map { String.Encoding(rawValue: $0) }
    self.maxFieldSize = try container.decodeIfPresent(Int.self, forKey: .maxFieldSize)
    self.schema = try container.decodeIfPresent(CsvSchema.self, forKey: .schema)
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(delimiter.map(String.init), forKey: .delimiter)
    try container.encode(String(quoteCharacter), forKey: .quoteCharacter)
    try container.encode(commentPrefix, forKey: .commentPrefix)
    try container.encode(hasHeaderRow, forKey: .hasHeaderRow)
    try container.encode(trimWhitespace, forKey: .trimWhitespace)
    try container.encode(strictMode, forKey: .strictMode)
    try container.encode(autoDetectSampleSize, forKey: .autoDetectSampleSize)
    try container.encode(skipBlankLines, forKey: .skipBlankLines)
    try container.encode(nullMarkers, forKey: .nullMarkers)
    try container.encode(dateFormats, forKey: .dateFormats)
    try container.encode(boolMappings, forKey: .boolMappings)
    try container.encode(typeInference, forKey: .typeInference)
    try container.encode(encoding?.rawValue, forKey: .encoding)
    try container.encode(maxFieldSize, forKey: .maxFieldSize)
    try container.encode(schema, forKey: .schema)
  }
}
