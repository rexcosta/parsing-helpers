import ParserCore

public struct XmlASTNode: ASTNodeProtocol, Sendable, Equatable, Codable {
  public let kind: XmlASTNodeKind
  public let range: SourceRange
  public let children: [XmlASTNode]

  public init(kind: XmlASTNodeKind, range: SourceRange, children: [XmlASTNode] = []) {
    self.kind = kind
    self.range = range
    self.children = children
  }
}

public enum XmlASTNodeKind: Sendable, Equatable, Codable {
  case document
  case xmlDeclaration
  case doctype
  case element(prefix: String?, localName: String, isSelfClosing: Bool)
  case attribute(prefix: String?, localName: String, rawValue: String)
  case text
  case cdata
  case comment
  case processingInstruction(target: String)
  case error(String)
  case entityReference(name: String)
  case dtdDeclaration

  // MARK: - Manual Equatable

  public static func == (lhs: XmlASTNodeKind, rhs: XmlASTNodeKind) -> Bool {
    switch (lhs, rhs) {
    case (.document, .document), (.xmlDeclaration, .xmlDeclaration),
      (.doctype, .doctype), (.text, .text), (.cdata, .cdata),
      (.comment, .comment), (.dtdDeclaration, .dtdDeclaration):
      return true
    case let (.element(lhsPrefix, lhsName, lhsSC), .element(rhsPrefix, rhsName, rhsSC)):
      return lhsPrefix == rhsPrefix && lhsName == rhsName && lhsSC == rhsSC
    case let (.attribute(lhsPrefix, lhsName, lhsValue), .attribute(rhsPrefix, rhsName, rhsValue)):
      return lhsPrefix == rhsPrefix && lhsName == rhsName && lhsValue == rhsValue
    case let (.processingInstruction(lhsTarget), .processingInstruction(rhsTarget)):
      return lhsTarget == rhsTarget
    case let (.error(lhsMsg), .error(rhsMsg)):
      return lhsMsg == rhsMsg
    case let (.entityReference(lhsName), .entityReference(rhsName)):
      return lhsName == rhsName
    default:
      return false
    }
  }

  // MARK: - Manual Codable

  private enum CodingKeys: String, CodingKey {
    case type, prefix, localName, rawValue, target, message, isSelfClosing, name
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .document:
      try container.encode("document", forKey: .type)
    case .xmlDeclaration:
      try container.encode("xmlDeclaration", forKey: .type)
    case .doctype:
      try container.encode("doctype", forKey: .type)
    case let .element(prefix, localName, isSelfClosing):
      try container.encode("element", forKey: .type)
      try container.encodeIfPresent(prefix, forKey: .prefix)
      try container.encode(localName, forKey: .localName)
      try container.encode(isSelfClosing, forKey: .isSelfClosing)
    case let .attribute(prefix, localName, rawValue):
      try container.encode("attribute", forKey: .type)
      try container.encodeIfPresent(prefix, forKey: .prefix)
      try container.encode(localName, forKey: .localName)
      try container.encode(rawValue, forKey: .rawValue)
    case .text:
      try container.encode("text", forKey: .type)
    case .cdata:
      try container.encode("cdata", forKey: .type)
    case .comment:
      try container.encode("comment", forKey: .type)
    case let .processingInstruction(target):
      try container.encode("processingInstruction", forKey: .type)
      try container.encode(target, forKey: .target)
    case let .error(message):
      try container.encode("error", forKey: .type)
      try container.encode(message, forKey: .message)
    case let .entityReference(name):
      try container.encode("entityReference", forKey: .type)
      try container.encode(name, forKey: .name)
    case .dtdDeclaration:
      try container.encode("dtdDeclaration", forKey: .type)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    if let simple = Self.decodeSimpleKind(type) {
      self = simple
    } else {
      self = try Self.decodeParameterizedKind(type, from: container)
    }
  }

  private static func decodeSimpleKind(_ type: String) -> XmlASTNodeKind? {
    switch type {
    case "document": return .document
    case "xmlDeclaration": return .xmlDeclaration
    case "doctype": return .doctype
    case "text": return .text
    case "cdata": return .cdata
    case "comment": return .comment
    case "dtdDeclaration": return .dtdDeclaration
    default: return nil
    }
  }

  private static func decodeParameterizedKind(
    _ type: String,
    from container: KeyedDecodingContainer<CodingKeys>
  ) throws -> XmlASTNodeKind {
    switch type {
    case "element":
      let prefix = try container.decodeIfPresent(String.self, forKey: .prefix)
      let localName = try container.decode(String.self, forKey: .localName)
      let isSelfClosing = try container.decodeIfPresent(Bool.self, forKey: .isSelfClosing) ?? false
      return .element(prefix: prefix, localName: localName, isSelfClosing: isSelfClosing)
    case "attribute":
      let prefix = try container.decodeIfPresent(String.self, forKey: .prefix)
      let localName = try container.decode(String.self, forKey: .localName)
      let rawValue = try container.decode(String.self, forKey: .rawValue)
      return .attribute(prefix: prefix, localName: localName, rawValue: rawValue)
    case "processingInstruction":
      let target = try container.decode(String.self, forKey: .target)
      return .processingInstruction(target: target)
    case "error":
      let message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
      return .error(message)
    case "entityReference":
      let name = try container.decode(String.self, forKey: .name)
      return .entityReference(name: name)
    default:
      throw DecodingError.dataCorruptedError(
        forKey: .type, in: container,
        debugDescription: "Unknown kind: \(type)"
      )
    }
  }
}
