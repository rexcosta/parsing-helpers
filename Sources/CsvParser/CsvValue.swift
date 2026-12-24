import Foundation

public enum CsvValue: Sendable, Equatable, Codable {
  case string(String)
  case int(Int)
  case double(Double)
  case bool(Bool)
  case date(Date)
  case null

  /// The type name as a string, for schema validation matching.
  public var typeName: String {
    switch self {
    case .string: return "string"
    case .int: return "int"
    case .double: return "double"
    case .bool: return "bool"
    case .date: return "date"
    case .null: return "null"
    }
  }
}
