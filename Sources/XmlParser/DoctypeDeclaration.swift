import ParserCore

public struct DoctypeDeclaration: Sendable, Equatable, Hashable, Codable {
  public let rootName: String
  public let publicId: String?
  public let systemId: String?
  public let internalSubset: [DTDDeclaration]

  public init(
    rootName: String,
    publicId: String? = nil,
    systemId: String? = nil,
    internalSubset: [DTDDeclaration] = []
  ) {
    self.rootName = rootName
    self.publicId = publicId
    self.systemId = systemId
    self.internalSubset = internalSubset
  }
}

public enum DTDDeclaration: Sendable, Equatable, Hashable, Codable {
  case element(name: String, contentSpec: String)
  case attlist(elementName: String, attributes: [AttlistAttribute])
  case entity(name: String, value: String?, publicId: String?,
              systemId: String?, isParameter: Bool)
  case notation(name: String, publicId: String?, systemId: String?)
}

public struct AttlistAttribute: Sendable, Equatable, Hashable, Codable {
  public let name: String
  public let type: String
  public let defaultDecl: String

  public init(name: String, type: String, defaultDecl: String) {
    self.name = name
    self.type = type
    self.defaultDecl = defaultDecl
  }
}
