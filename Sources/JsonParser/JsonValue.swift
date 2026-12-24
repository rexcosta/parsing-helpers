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
    case (.null, .null):
      return true
    case (.bool(let lhsValue), .bool(let rhsValue)):
      return lhsValue == rhsValue
    case (.number(let lhsValue), .number(let rhsValue)):
      return lhsValue == rhsValue || (lhsValue.isNaN && rhsValue.isNaN)
    case (.string(let lhsValue), .string(let rhsValue)):
      return lhsValue == rhsValue
    case (.array(let lhsValue), .array(let rhsValue)):
      return lhsValue == rhsValue
    case (.object(let lhsValue), .object(let rhsValue)):
      guard lhsValue.count == rhsValue.count else { return false }
      for (pair1, pair2) in zip(lhsValue, rhsValue) {
        if pair1.key != pair2.key || pair1.value != pair2.value {
          return false
        }
      }
      return true
    default:
      return false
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
