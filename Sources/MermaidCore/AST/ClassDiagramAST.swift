import ParserCore

/// AST for a Mermaid class diagram.
public struct ClassDiagramAST: Sendable, Equatable, Codable {
  /// Optional layout direction for the diagram.
  public let direction: MermaidDirection?
  /// All class definitions.
  public let classes: [ClassDefinition]
  /// All relationships between classes.
  public let relationships: [ClassRelationship]
  /// Class-level annotations (e.g., `<<interface>>`, `<<abstract>>`).
  public let annotations: [ClassAnnotation]
  /// Namespace groupings.
  public let namespaces: [ClassNamespace]
  /// Note annotations.
  public let notes: [ClassNote]
  /// Style definitions (e.g., `classDef`).
  public let styleDefinitions: [StyleDefinition]
  /// Class applications (e.g., `class A,B className`).
  public let classApplications: [ClassApplication]
  /// Click actions (e.g., `click A href "url"`).
  public let clickActions: [ClickAction]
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
    classes: [ClassDefinition],
    relationships: [ClassRelationship],
    annotations: [ClassAnnotation],
    namespaces: [ClassNamespace] = [],
    notes: [ClassNote] = [],
    styleDefinitions: [StyleDefinition] = [],
    classApplications: [ClassApplication] = [],
    clickActions: [ClickAction] = [],
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.direction = direction
    self.classes = classes
    self.relationships = relationships
    self.annotations = annotations
    self.namespaces = namespaces
    self.notes = notes
    self.styleDefinitions = styleDefinitions
    self.classApplications = classApplications
    self.clickActions = clickActions
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }
}

/// A class definition in a class diagram.
public struct ClassDefinition: Sendable, Equatable, Codable {
  /// The class identifier (used in relationships and references).
  public let id: String
  /// Optional display label (e.g., from `class Foo["Display Label"]`).
  public let label: String?
  /// Optional generic type parameter (e.g., `T` from `class List~T~`).
  public let generic: String?
  /// Members (fields and methods) of the class.
  public let members: [ClassMember]
  /// Optional annotation (e.g., "interface", "abstract", "service").
  public let annotation: String?
  /// Style classes applied via `:::`.
  public let styleClasses: [String]
  /// The source range of the class definition.
  public let range: SourceRange

  public init(
    id: String,
    label: String? = nil,
    generic: String? = nil,
    members: [ClassMember],
    annotation: String?,
    styleClasses: [String] = [],
    range: SourceRange
  ) {
    self.id = id
    self.label = label
    self.generic = generic
    self.members = members
    self.annotation = annotation
    self.styleClasses = styleClasses
    self.range = range
  }
}

/// A method parameter with optional name and type.
public struct MethodParameter: Sendable, Equatable, Codable {
  /// The parameter name (may be nil if only type is provided).
  public let name: String?
  /// The parameter type.
  public let type: String

  public init(name: String?, type: String) {
    self.name = name
    self.type = type
  }
}

/// A member (field or method) of a class.
public struct ClassMember: Sendable, Equatable, Codable {
  /// The member name.
  public let name: String
  /// The member type (return type for methods). Nil if unspecified.
  public let type: String?
  /// The visibility modifier. Nil if unspecified.
  public let visibility: ClassVisibility?
  /// Whether this member is static (`$` classifier).
  public let isStatic: Bool
  /// Whether this member is abstract (`*` classifier).
  public let isAbstract: Bool
  /// Whether this member is a method (has parentheses).
  public let isMethod: Bool
  /// Structured parameter list for methods. Nil for fields.
  public let parameters: [MethodParameter]?
  /// The source range of the member declaration.
  public let range: SourceRange

  public init(
    name: String,
    type: String?,
    visibility: ClassVisibility?,
    isStatic: Bool,
    isAbstract: Bool,
    isMethod: Bool,
    parameters: [MethodParameter]?,
    range: SourceRange
  ) {
    self.name = name
    self.type = type
    self.visibility = visibility
    self.isStatic = isStatic
    self.isAbstract = isAbstract
    self.isMethod = isMethod
    self.parameters = parameters
    self.range = range
  }
}

/// Visibility modifiers for class members.
public enum ClassVisibility: String, Sendable, Equatable, Codable {
  case `public` = "+"
  case `private` = "-"
  case protected = "#"
  case packagePrivate = "~"
}

/// Direction of a class relationship arrow.
public enum RelationshipDirection: String, Sendable, Equatable, Codable {
  case leftToRight
  case rightToLeft
  case bidirectional
}

/// A relationship between two classes.
public struct ClassRelationship: Sendable, Equatable, Codable {
  /// The source class name.
  public let from: String
  /// The target class name.
  public let to: String
  /// The relationship type. If the two ends differ, as in `*-->`, it is that of the most telling one.
  public let type: ClassRelationshipType
  /// Which end the marker of `type` is at: the target, the source or both.
  public let direction: RelationshipDirection
  /// What the relationship has at its source class, for example a filled diamond in `*--`.
  public let startMarker: ClassRelationshipMarker
  /// What the relationship has at its target class, for example an arrowhead in `-->`.
  public let endMarker: ClassRelationshipMarker
  /// Whether the line is dashed: `..`.
  public let isDashed: Bool
  /// The relationship label. Nil if no label.
  public let label: String?
  /// Cardinality on the "from" side (e.g., "1", "0..*").
  public let fromCardinality: String?
  /// Cardinality on the "to" side (e.g., "*", "1..*").
  public let toCardinality: String?
  /// The source range of the relationship declaration.
  public let range: SourceRange

  public init(
    from: String,
    to: String,
    type: ClassRelationshipType,
    direction: RelationshipDirection = .leftToRight,
    startMarker: ClassRelationshipMarker,
    endMarker: ClassRelationshipMarker,
    isDashed: Bool,
    label: String?,
    fromCardinality: String? = nil,
    toCardinality: String? = nil,
    range: SourceRange
  ) {
    self.from = from
    self.to = to
    self.type = type
    self.direction = direction
    self.startMarker = startMarker
    self.endMarker = endMarker
    self.isDashed = isDashed
    self.label = label
    self.fromCardinality = fromCardinality
    self.toCardinality = toCardinality
    self.range = range
  }
}

/// Types of relationships in class diagrams.
public enum ClassRelationshipType: String, Sendable, Equatable, Codable {
  case inheritance
  case composition
  case aggregation
  case association
  case dependency
  case realization
  case link
  case dashed
  case lollipop
}

/// What a class relationship has at one of its ends.
public enum ClassRelationshipMarker: String, Sendable, Equatable, Codable {
  /// Nothing, as at both ends of `--`.
  case none
  /// An arrowhead: `<` or `>`.
  case arrow
  /// The triangle of an inheritance: `<|` or `|>`.
  case hollowTriangle
  /// The diamond of a composition: `*`.
  case filledDiamond
  /// The diamond of an aggregation: `o`.
  case hollowDiamond
  /// The circle of an interface: `()`.
  case circle
}

/// An annotation applied to a class (e.g., `<<interface>>`).
public struct ClassAnnotation: Sendable, Equatable, Codable {
  /// The class to which the annotation is applied.
  public let className: String
  /// The annotation text (e.g., "interface", "abstract").
  public let annotation: String
  /// The source range of the annotation.
  public let range: SourceRange

  public init(className: String, annotation: String, range: SourceRange) {
    self.className = className
    self.annotation = annotation
    self.range = range
  }
}

/// A namespace grouping classes in a class diagram.
public struct ClassNamespace: Sendable, Equatable, Codable {
  /// The namespace name.
  public let name: String
  /// Classes declared within this namespace.
  public let classes: [ClassDefinition]
  /// The source range of the namespace block.
  public let range: SourceRange

  public init(name: String, classes: [ClassDefinition], range: SourceRange) {
    self.name = name
    self.classes = classes
    self.range = range
  }
}

/// A note annotation in a class diagram.
public struct ClassNote: Sendable, Equatable, Codable {
  /// The note text content.
  public let text: String
  /// The class this note is associated with (nil for general notes).
  public let forClass: String?
  /// The source range of the note.
  public let range: SourceRange

  public init(text: String, forClass: String?, range: SourceRange) {
    self.text = text
    self.forClass = forClass
    self.range = range
  }
}
