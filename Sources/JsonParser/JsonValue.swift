import ParserCore

public enum JsonValue: Sendable, Equatable, Codable {
  case object([(key: String, value: JsonValue)])
  case array([JsonValue])
  case string(String)
  case number(Double)
  case bool(Bool)
  case null

  // Equatable conformance (tuples aren't automatically Equatable)
  public static func == (lhs: JsonValue, rhs: JsonValue) -> Bool {
    switch (lhs, rhs) {
    case (.string(let left), .string(let right)): return left == right
    case (.number(let left), .number(let right)): return left == right || (left.isNaN && right.isNaN)
    case (.bool(let left), .bool(let right)): return left == right
    case (.null, .null): return true
    default: return isDeeplyEqual(lhs, rhs)
    }
  }

  /// `==` for all that can have a level below it. The last line names all cases, so the compiler finds a new one that has
  /// no place here.
  private static func isDeeplyEqual(_ lhs: JsonValue, _ rhs: JsonValue) -> Bool {
    guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
    switch (lhs, rhs) {
    case (.array(let left), .array(let right)): return left == right
    case (.object(let left), .object(let right)):
      guard left.count == right.count else { return false }
      for (one, other) in zip(left, right) where one.key != other.key || one.value != other.value { return false }
      return true
    case (.object, _), (.array, _), (.string, _), (.number, _), (.bool, _), (.null, _): return false
    }
  }

  // Codable conformance (tuples aren't automatically Codable)
  private enum CodingKeys: String, CodingKey {
    case type, stringValue, numberValue, boolValue, arrayValue, objectKeys, objectValues
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .null:
      try container.encode("null", forKey: .type)
    case .bool(let value):
      try container.encode("bool", forKey: .type)
      try container.encode(value, forKey: .boolValue)
    case .number(let value):
      try container.encode("number", forKey: .type)
      try container.encode(value, forKey: .numberValue)
    case .string(let value):
      try container.encode("string", forKey: .type)
      try container.encode(value, forKey: .stringValue)
    case .array(let value):
      try container.encode("array", forKey: .type)
      try container.encode(value, forKey: .arrayValue)
    case .object(let pairs):
      try container.encode("object", forKey: .type)
      try container.encode(pairs.map(\.key), forKey: .objectKeys)
      try container.encode(pairs.map(\.value), forKey: .objectValues)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "null": self = .null
    case "bool": self = .bool(try container.decode(Bool.self, forKey: .boolValue))
    case "number": self = .number(try container.decode(Double.self, forKey: .numberValue))
    case "string": self = .string(try container.decode(String.self, forKey: .stringValue))
    case "array": self = .array(try container.decode([JsonValue].self, forKey: .arrayValue))
    case "object":
      let keys = try container.decode([String].self, forKey: .objectKeys)
      let values = try container.decode([JsonValue].self, forKey: .objectValues)
      self = .object(Array(zip(keys, values).map { (key: $0.0, value: $0.1) }))
    default:
      throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown type: \(type)")
    }
  }
}
