import ParserCore

public struct JsonASTNode: ASTNodeProtocol, Sendable, Equatable, Codable {
  public let kind: JsonASTNodeKind
  public let range: SourceRange
  public let children: [JsonASTNode]

  public init(kind: JsonASTNodeKind, range: SourceRange, children: [JsonASTNode] = []) {
    self.kind = kind
    self.range = range
    self.children = children
  }

  // Not from the compiler, because a deep tree needs more stack. So a new property needs a place here.
  public static func == (lhs: JsonASTNode, rhs: JsonASTNode) -> Bool {
    guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
    return lhs.kind == rhs.kind && lhs.range == rhs.range && lhs.children == rhs.children
  }
}

public enum JsonASTNodeKind: Sendable, Equatable, Codable {
  case object
  case array
  case member(key: String)
  case string
  case number
  case bool
  case null
  case error

  // Manual Codable for associated value case
  private enum CodingKeys: String, CodingKey {
    case type, key
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .object: try container.encode("object", forKey: .type)
    case .array: try container.encode("array", forKey: .type)
    case .member(let key):
      try container.encode("member", forKey: .type)
      try container.encode(key, forKey: .key)
    case .string: try container.encode("string", forKey: .type)
    case .number: try container.encode("number", forKey: .type)
    case .bool: try container.encode("bool", forKey: .type)
    case .null: try container.encode("null", forKey: .type)
    case .error: try container.encode("error", forKey: .type)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "object": self = .object
    case "array": self = .array
    case "member": self = .member(key: try container.decode(String.self, forKey: .key))
    case "string": self = .string
    case "number": self = .number
    case "bool": self = .bool
    case "null": self = .null
    case "error": self = .error
    default:
      throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown kind: \(type)")
    }
  }
}
