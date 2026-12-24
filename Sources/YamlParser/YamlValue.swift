import ParserCore

public indirect enum YamlValue: Sendable, Equatable, Codable {
  case mapping([(key: String, value: YamlValue)])
  case sequence([YamlValue])
  case scalar(String, ScalarStyle)
  case null
  case alias(name: String, resolved: YamlValue)

  public enum ScalarStyle: String, Sendable, Equatable, Codable {
    case plain, singleQuoted, doubleQuoted, literal, folded
  }

  // MARK: - Custom Equatable (tuples in mapping)

  public static func == (lhs: YamlValue, rhs: YamlValue) -> Bool {
    switch (lhs, rhs) {
    case (.null, .null):
      return true
    case (.scalar(let ls, let lstyle), .scalar(let rs, let rstyle)):
      return ls == rs && lstyle == rstyle
    case (.sequence(let la), .sequence(let ra)):
      return la == ra
    case (.mapping(let lm), .mapping(let rm)):
      guard lm.count == rm.count else { return false }
      for (l, r) in zip(lm, rm) {
        if l.key != r.key || l.value != r.value { return false }
      }
      return true
    case (.alias(let ln, let lv), .alias(let rn, let rv)):
      return ln == rn && lv == rv
    default:
      return false
    }
  }

  // MARK: - Custom Codable (tuples in mapping)

  private enum CodingKeys: String, CodingKey {
    case type, stringValue, style, items, pairs, aliasName, resolved
  }

  private enum ValueType: String, Codable {
    case mapping, sequence, scalar, null, alias
  }

  private struct KeyValuePair: Codable {
    let key: String
    let value: YamlValue
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .null:
      try container.encode(ValueType.null, forKey: .type)
    case .scalar(let str, let style):
      try container.encode(ValueType.scalar, forKey: .type)
      try container.encode(str, forKey: .stringValue)
      try container.encode(style, forKey: .style)
    case .sequence(let items):
      try container.encode(ValueType.sequence, forKey: .type)
      try container.encode(items, forKey: .items)
    case .mapping(let pairs):
      try container.encode(ValueType.mapping, forKey: .type)
      try container.encode(pairs.map { KeyValuePair(key: $0.key, value: $0.value) }, forKey: .pairs)
    case .alias(let name, let resolvedValue):
      try container.encode(ValueType.alias, forKey: .type)
      try container.encode(name, forKey: .aliasName)
      try container.encode(resolvedValue, forKey: .resolved)
    }
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(ValueType.self, forKey: .type)
    switch type {
    case .null:
      self = .null
    case .scalar:
      let str = try container.decode(String.self, forKey: .stringValue)
      let style = try container.decode(ScalarStyle.self, forKey: .style)
      self = .scalar(str, style)
    case .sequence:
      let items = try container.decode([YamlValue].self, forKey: .items)
      self = .sequence(items)
    case .mapping:
      let pairs = try container.decode([KeyValuePair].self, forKey: .pairs)
      self = .mapping(pairs.map { ($0.key, $0.value) })
    case .alias:
      let name = try container.decode(String.self, forKey: .aliasName)
      let resolvedValue = try container.decode(YamlValue.self, forKey: .resolved)
      self = .alias(name: name, resolved: resolvedValue)
    }
  }
}

// MARK: - Document

public struct YamlDocument: Sendable, Equatable, Codable {
  public let value: YamlValue
  public let range: SourceRange

  public init(value: YamlValue, range: SourceRange) {
    self.value = value
    self.range = range
  }
}
