import ParserCore

public indirect enum XmlValue: Sendable, Equatable, Codable {
  case document(
    xmlDeclaration: XmlDeclaration?, dtd: DoctypeDeclaration?,
    prologContent: [XmlValue], root: XmlValue?,
    epilogContent: [XmlValue]
  )
  case element(
    prefix: String?, localName: String, namespaceURI: String?,
    attributes: [XmlAttribute], children: [XmlValue]
  )
  case text(String)
  case cdata(String)
  case comment(String)
  case processingInstruction(target: String, data: String?)

  // MARK: - Manual Equatable

  public static func == (lhs: XmlValue, rhs: XmlValue) -> Bool {
    switch (lhs, rhs) {
    case let (.text(left), .text(right)): return left == right
    case let (.cdata(left), .cdata(right)): return left == right
    case let (.comment(left), .comment(right)): return left == right
    case let (.processingInstruction(leftTarget, leftData), .processingInstruction(rightTarget, rightData)):
      return leftTarget == rightTarget && leftData == rightData
    default: return isDeeplyEqual(lhs, rhs)
    }
  }

  /// `==` for all that can have a level below it. The last line names all cases, so the compiler finds a new one that has
  /// no place here.
  private static func isDeeplyEqual(_ lhs: XmlValue, _ rhs: XmlValue) -> Bool {
    guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
    switch (lhs, rhs) {
    case let (.document(lhsDecl, lhsDtd, lhsProlog, lhsRoot, lhsEpilog),
              .document(rhsDecl, rhsDtd, rhsProlog, rhsRoot, rhsEpilog)):
      return lhsDecl == rhsDecl && lhsDtd == rhsDtd && lhsRoot == rhsRoot
        && lhsProlog == rhsProlog && lhsEpilog == rhsEpilog
    case let (.element(lhsPrefix, lhsName, lhsURI, lhsAttrs, lhsChildren),
              .element(rhsPrefix, rhsName, rhsURI, rhsAttrs, rhsChildren)):
      return lhsPrefix == rhsPrefix && lhsName == rhsName
        && lhsURI == rhsURI && lhsAttrs == rhsAttrs && lhsChildren == rhsChildren
    case (.document, _), (.element, _), (.text, _), (.cdata, _), (.comment, _), (.processingInstruction, _): return false
    }
  }

  // MARK: - Manual Codable

  private enum CodingKeys: String, CodingKey {
    case type
    case xmlDeclaration, dtd, root, prologContent, epilogContent
    case prefix, localName, namespaceURI, attributes, children
    case textValue, cdataValue, commentValue
    case target, data
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case let .document(decl, dtd, prolog, root, epilog):
      try container.encode("document", forKey: .type)
      try container.encodeIfPresent(decl, forKey: .xmlDeclaration)
      try container.encodeIfPresent(dtd, forKey: .dtd)
      try container.encode(prolog, forKey: .prologContent)
      try container.encodeIfPresent(root, forKey: .root)
      try container.encode(epilog, forKey: .epilogContent)
    case let .element(prefix, localName, nsURI, attrs, children):
      try container.encode("element", forKey: .type)
      try container.encodeIfPresent(prefix, forKey: .prefix)
      try container.encode(localName, forKey: .localName)
      try container.encodeIfPresent(nsURI, forKey: .namespaceURI)
      try container.encode(attrs, forKey: .attributes)
      try container.encode(children, forKey: .children)
    case let .text(value):
      try container.encode("text", forKey: .type)
      try container.encode(value, forKey: .textValue)
    case let .cdata(value):
      try container.encode("cdata", forKey: .type)
      try container.encode(value, forKey: .cdataValue)
    case let .comment(value):
      try container.encode("comment", forKey: .type)
      try container.encode(value, forKey: .commentValue)
    case let .processingInstruction(target, data):
      try container.encode("processingInstruction", forKey: .type)
      try container.encode(target, forKey: .target)
      try container.encodeIfPresent(data, forKey: .data)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "document":
      let decl = try container.decodeIfPresent(XmlDeclaration.self, forKey: .xmlDeclaration)
      let dtd = try container.decodeIfPresent(DoctypeDeclaration.self, forKey: .dtd)
      let prolog = try container.decode([XmlValue].self, forKey: .prologContent)
      let root = try container.decodeIfPresent(XmlValue.self, forKey: .root)
      let epilog = try container.decode([XmlValue].self, forKey: .epilogContent)
      self = .document(xmlDeclaration: decl, dtd: dtd, prologContent: prolog, root: root, epilogContent: epilog)
    case "element":
      let prefix = try container.decodeIfPresent(String.self, forKey: .prefix)
      let localName = try container.decode(String.self, forKey: .localName)
      let nsURI = try container.decodeIfPresent(String.self, forKey: .namespaceURI)
      let attrs = try container.decode([XmlAttribute].self, forKey: .attributes)
      let children = try container.decode([XmlValue].self, forKey: .children)
      self = .element(prefix: prefix, localName: localName, namespaceURI: nsURI, attributes: attrs, children: children)
    case "text":
      self = .text(try container.decode(String.self, forKey: .textValue))
    case "cdata":
      self = .cdata(try container.decode(String.self, forKey: .cdataValue))
    case "comment":
      self = .comment(try container.decode(String.self, forKey: .commentValue))
    case "processingInstruction":
      let target = try container.decode(String.self, forKey: .target)
      let data = try container.decodeIfPresent(String.self, forKey: .data)
      self = .processingInstruction(target: target, data: data)
    default:
      throw DecodingError.dataCorruptedError(
        forKey: .type, in: container,
        debugDescription: "Unknown XmlValue type: \(type)"
      )
    }
  }
}
