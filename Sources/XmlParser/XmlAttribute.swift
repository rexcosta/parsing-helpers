public struct XmlAttribute: Sendable, Equatable, Codable {
  public let prefix: String?
  public let localName: String
  public let namespaceURI: String?
  public let value: String

  public init(prefix: String?, localName: String, namespaceURI: String?, value: String) {
    self.prefix = prefix
    self.localName = localName
    self.namespaceURI = namespaceURI
    self.value = value
  }

  /// The full qualified name (prefix:localName or just localName)
  public var qualifiedName: String {
    if let prefix = prefix, !prefix.isEmpty {
      return "\(prefix):\(localName)"
    }
    return localName
  }
}
