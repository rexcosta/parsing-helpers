public struct XmlDeclaration: Sendable, Equatable, Codable {
  public let version: String
  public let encoding: String?
  public let standalone: String?

  public init(version: String, encoding: String? = nil, standalone: String? = nil) {
    self.version = version
    self.encoding = encoding
    self.standalone = standalone
  }
}
