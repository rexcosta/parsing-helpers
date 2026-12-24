import ParserCore

// MARK: - State Version

/// The version of the state diagram syntax.
public enum StateVersion: String, Sendable, Equatable, Codable {
  /// Classic `stateDiagram` syntax (v1).
  case v1
  /// Modern `stateDiagram-v2` syntax.
  case v2
}

// MARK: - State Diagram

/// AST for a Mermaid state diagram.
public struct StateDiagram: Sendable, Equatable, Codable {
  /// The diagram version (`.v1` or `.v2`).
  public let version: StateVersion
  /// Layout direction for the diagram.
  public let direction: MermaidDirection?
  /// All top-level state definitions.
  public let states: [StateDefinition]
  /// All top-level transitions.
  public let transitions: [StateTransition]
  /// Notes attached to states, including the states inside composite states.
  public let notes: [StateNote]
  /// Style definitions (`classDef` statements).
  public let styleDefinitions: [StyleDefinition]
  /// Class applications (`class` statements).
  public let classApplications: [ClassApplication]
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
    version: StateVersion,
    direction: MermaidDirection? = nil,
    states: [StateDefinition],
    transitions: [StateTransition],
    notes: [StateNote],
    styleDefinitions: [StyleDefinition] = [],
    classApplications: [ClassApplication] = [],
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.version = version
    self.direction = direction
    self.states = states
    self.transitions = transitions
    self.notes = notes
    self.styleDefinitions = styleDefinitions
    self.classApplications = classApplications
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }
}

// MARK: - State Definition

/// A state in a state diagram.
public struct StateDefinition: Sendable, Equatable, Codable {
  /// The state identifier.
  public let id: String
  /// The display description. Nil if the same as id.
  public let description: String?
  /// The state type (simple, start, end, fork, join, choice, composite).
  public let type: StateType
  /// Child states for composite states.
  public let children: [StateDefinition]?
  /// Transitions within this composite state.
  public let transitions: [StateTransition]?
  /// Concurrent regions within this composite state.
  public let concurrentRegions: [ConcurrentRegion]?
  /// Layout direction inside this composite state. Nil if it has no `direction` statement.
  public let direction: MermaidDirection?
  /// Style classes applied to this state.
  public let styleClasses: [String]
  /// The source range of the state declaration.
  public let range: SourceRange

  public init(
    id: String,
    description: String?,
    type: StateType,
    children: [StateDefinition]? = nil,
    transitions: [StateTransition]? = nil,
    concurrentRegions: [ConcurrentRegion]? = nil,
    direction: MermaidDirection? = nil,
    styleClasses: [String] = [],
    range: SourceRange
  ) {
    self.id = id
    self.description = description
    self.type = type
    self.children = children
    self.transitions = transitions
    self.concurrentRegions = concurrentRegions
    self.direction = direction
    self.styleClasses = styleClasses
    self.range = range
  }
}

// MARK: - State Type

/// Types of state nodes.
public enum StateType: String, Sendable, Equatable, Codable {
  /// A regular simple state.
  case simple
  /// The start state (`[*]`).
  case start
  /// The end state (`[*]`).
  case end
  /// A fork pseudo-state (`<<fork>>`).
  case fork
  /// A join pseudo-state (`<<join>>`).
  case join
  /// A choice pseudo-state (`<<choice>>`).
  case choice
  /// A composite state containing children.
  case composite
}

// MARK: - State Transition

/// A transition between two states.
public struct StateTransition: Sendable, Equatable, Codable {
  /// The source state identifier.
  public let from: String
  /// The target state identifier.
  public let to: String
  /// The transition label. Nil if no label.
  public let label: String?
  /// The source range of the transition declaration.
  public let range: SourceRange

  public init(from: String, to: String, label: String?, range: SourceRange) {
    self.from = from
    self.to = to
    self.label = label
    self.range = range
  }
}

// MARK: - Concurrent Region

/// A concurrent region within a composite state (separated by `--`).
public struct ConcurrentRegion: Sendable, Equatable, Codable {
  /// States in this region.
  public let states: [StateDefinition]
  /// Transitions in this region.
  public let transitions: [StateTransition]
  /// Layout direction of this region. Nil if it has no `direction` statement.
  public let direction: MermaidDirection?
  /// The source range of this region.
  public let range: SourceRange

  public init(
    states: [StateDefinition], transitions: [StateTransition], direction: MermaidDirection? = nil, range: SourceRange
  ) {
    self.states = states
    self.transitions = transitions
    self.direction = direction
    self.range = range
  }
}

// MARK: - State Note

/// A note attached to a state.
public struct StateNote: Sendable, Equatable, Codable {
  /// The state the note is attached to.
  public let stateId: String
  /// The position of the note relative to the state.
  public let position: StateNotePosition
  /// The note text content.
  public let text: String
  /// The source range of the note.
  public let range: SourceRange

  public init(stateId: String, position: StateNotePosition, text: String, range: SourceRange) {
    self.stateId = stateId
    self.position = position
    self.text = text
    self.range = range
  }
}

/// Position of a note relative to a state.
public enum StateNotePosition: String, Sendable, Equatable, Codable {
  case leftOf
  case rightOf
}

// MARK: - Backward Compatibility Aliases

/// Backward compatibility alias for `StateDefinition`.
public typealias StateNode = StateDefinition
/// Backward compatibility alias for `StateType`.
public typealias StateNodeType = StateType
/// Backward compatibility alias for `ConcurrentRegion`.
public typealias StateRegion = ConcurrentRegion
