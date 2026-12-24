import ParserCore

/// AST for a Mermaid entity-relationship diagram.
public struct ERDiagram: Sendable, Equatable, Codable {
  /// Optional layout direction for the diagram.
  public let direction: MermaidDirection?
  /// All entity definitions.
  public let entities: [EREntity]
  /// All relationships between entities.
  public let relationships: [ERRelationship]
  /// The source range covering the entire diagram.
  public let range: SourceRange
  /// Accessibility title extracted from `accTitle`.
  public var accessibilityTitle: String?
  /// Accessibility description extracted from `accDescr`.
  public var accessibilityDescription: String?
  /// YAML frontmatter configuration, if present.
  public var frontmatter: FrontmatterConfig?
  /// Directives extracted from the source.
  public var directives: [Directive]

  public init(
    direction: MermaidDirection? = nil,
    entities: [EREntity],
    relationships: [ERRelationship],
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.direction = direction
    self.entities = entities
    self.relationships = relationships
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }
}

/// An entity in an ER diagram.
public struct EREntity: Sendable, Equatable, Codable {
  /// The entity identifier.
  public let id: String
  /// Optional display alias (from `EntityName["Display Name"]` syntax).
  public let alias: String?
  /// The entity's attributes.
  public let attributes: [ERAttribute]
  /// The first statement that declares the entity (`A`, `A[…]` or `A { … }`), or else its first use.
  public let range: SourceRange

  public init(id: String, alias: String? = nil, attributes: [ERAttribute], range: SourceRange) {
    self.id = id
    self.alias = alias
    self.attributes = attributes
    self.range = range
  }
}

/// An attribute of an ER entity.
public struct ERAttribute: Sendable, Equatable, Codable {
  /// The attribute type (e.g., "string", "int").
  public let type: String
  /// The attribute name.
  public let name: String
  /// Key constraints (PK, FK, UK).
  public let keys: [ERKey]
  /// Optional comment/label for the attribute.
  public let comment: String?
  /// The source range of the attribute definition.
  public let range: SourceRange

  public init(type: String, name: String, keys: [ERKey], comment: String?, range: SourceRange) {
    self.type = type
    self.name = name
    self.keys = keys
    self.comment = comment
    self.range = range
  }
}

/// Key constraint types for ER attributes.
public enum ERKey: String, Sendable, Equatable, Codable {
  /// Primary key.
  case primaryKey = "PK"
  /// Foreign key.
  case foreignKey = "FK"
  /// Unique key.
  case uniqueKey = "UK"
}

/// A relationship between two entities in an ER diagram.
public struct ERRelationship: Sendable, Equatable, Codable {
  /// The first entity name.
  public let from: String
  /// The cardinality on the first entity side.
  public let fromCardinality: ERCardinality
  /// The second entity name.
  public let to: String
  /// The cardinality on the second entity side.
  public let toCardinality: ERCardinality
  /// Whether this is an identifying or non-identifying relationship.
  public let identification: ERIdentification
  /// The relationship label.
  public let label: String
  /// The source range of the relationship declaration.
  public let range: SourceRange

  public init(
    from: String,
    fromCardinality: ERCardinality,
    to: String,
    toCardinality: ERCardinality,
    identification: ERIdentification,
    label: String,
    range: SourceRange
  ) {
    self.from = from
    self.fromCardinality = fromCardinality
    self.to = to
    self.toCardinality = toCardinality
    self.identification = identification
    self.label = label
    self.range = range
  }
}

/// Identification type for ER relationships.
public enum ERIdentification: String, Sendable, Equatable, Codable {
  /// Identifying relationship (`--` or `to`).
  case identifying
  /// Non-identifying relationship (`..` or `optionally to`).
  case nonIdentifying
}

/// Cardinality values for ER relationships.
public enum ERCardinality: String, Sendable, Equatable, Codable {
  case zeroOrOne
  case exactlyOne
  case zeroOrMore
  case oneOrMore
}
