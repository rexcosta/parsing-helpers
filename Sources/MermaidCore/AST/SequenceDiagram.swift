import ParserCore

/// AST for a Mermaid sequence diagram.
public struct SequenceDiagram: Sendable, Equatable, Codable {
  /// Declared participants in order.
  public let participants: [SequenceParticipant]
  /// Top-level messages between participants.
  public let messages: [SequenceMessage]
  /// Top-level blocks (loop, alt, opt, par, critical, break, rect).
  public let blocks: [SequenceBlock]
  /// Notes attached to the diagram.
  public let notes: [SequenceNote]
  /// The `activate` and `deactivate` statements in the order of the text.
  public let activationSpans: [ActivationSpan]
  /// The diagram title from a `title` statement.
  public let title: String?
  /// The `autonumber` statements in the order of the text. Each one counts for the messages behind it.
  public let autonumbers: [MermaidAutonumber]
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
    participants: [SequenceParticipant],
    messages: [SequenceMessage],
    blocks: [SequenceBlock],
    notes: [SequenceNote] = [],
    activationSpans: [ActivationSpan] = [],
    title: String? = nil,
    autonumbers: [MermaidAutonumber] = [],
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.participants = participants
    self.messages = messages
    self.blocks = blocks
    self.notes = notes
    self.activationSpans = activationSpans
    self.title = title
    self.autonumbers = autonumbers
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }

  /// Whether messages have numbers: an `autonumber` statement turns them on.
  public var autonumber: Bool { autonumbers.contains(where: \.isEnabled) }
}

// MARK: - Participant Type

/// The visual type of a sequence diagram participant.
public enum ParticipantType: String, Sendable, Equatable, Codable {
  case participant
  case actor
}

/// A participant (actor, boundary, database, etc.) in a sequence diagram.
public struct SequenceParticipant: Sendable, Equatable, Codable {
  /// The participant name.
  public let name: String
  /// An optional alias for the participant.
  public let alias: String?
  /// The participant type (participant or actor).
  public let participantType: ParticipantType
  /// The source range of the participant declaration.
  public let range: SourceRange

  public init(name: String, alias: String?, participantType: ParticipantType, range: SourceRange) {
    self.name = name
    self.alias = alias
    self.participantType = participantType
    self.range = range
  }
}

/// A message (arrow) between two participants in a sequence diagram.
public struct SequenceMessage: Sendable, Equatable, Codable {
  /// The sending participant name.
  public let from: String
  /// The receiving participant name.
  public let to: String
  /// The message text.
  public let text: String
  /// The arrow type used for this message.
  public let arrowType: SequenceArrowType
  /// Whether this message activates the target participant.
  public let activateTarget: Bool
  /// Whether this message deactivates the source participant.
  public let deactivateSource: Bool
  /// The source range of the message.
  public let range: SourceRange

  public init(
    from: String,
    to: String,
    text: String,
    arrowType: SequenceArrowType,
    activateTarget: Bool = false,
    deactivateSource: Bool = false,
    range: SourceRange
  ) {
    self.from = from
    self.to = to
    self.text = text
    self.arrowType = arrowType
    self.activateTarget = activateTarget
    self.deactivateSource = deactivateSource
    self.range = range
  }
}

/// Arrow types for sequence diagram messages.
public enum SequenceArrowType: String, Sendable, Equatable, Codable {
  case solid
  case dotted
  case solidArrow
  case dottedArrow
  case solidCross
  case dottedCross
  case solidOpen
  case dottedOpen
  /// With an arrow at both ends, as `<<->>`.
  case solidBidirectional
  case dottedBidirectional
}

// MARK: - Notes

/// Position of a note relative to participants.
public enum NotePosition: String, Sendable, Equatable, Codable {
  case rightOf
  case leftOf
  case over
}

/// A note annotation in a sequence diagram.
public struct SequenceNote: Sendable, Equatable, Codable {
  /// The position of the note relative to participants.
  public let position: NotePosition
  /// The participant names the note is attached to.
  public let participants: [String]
  /// The note text content.
  public let text: String
  /// The source range of the note.
  public let range: SourceRange

  public init(position: NotePosition, participants: [String], text: String, range: SourceRange) {
    self.position = position
    self.participants = participants
    self.text = text
    self.range = range
  }
}

// MARK: - Activation

/// An `activate` or a `deactivate` statement. The two of them around some messages make a span.
public struct ActivationSpan: Sendable, Equatable, Codable {
  /// The participant name.
  public let participant: String
  /// True for `activate`, false for `deactivate`.
  public let isStart: Bool
  /// The source range of the activation statement.
  public let range: SourceRange

  public init(participant: String, isStart: Bool = true, range: SourceRange) {
    self.participant = participant
    self.isStart = isStart
    self.range = range
  }
}

// MARK: - Numbers

/// An `autonumber` statement: `autonumber`, `autonumber 10`, `autonumber 10 5` or `autonumber off`.
///
/// Messages count from the first one of the text on, also those without a number.
public struct MermaidAutonumber: Sendable, Equatable, Codable {
  /// Whether the messages behind it have numbers. False for `autonumber off`.
  public let isEnabled: Bool
  /// The number of the next message. Nil if the count goes on as it was.
  public let start: Int?
  /// How much larger each further number is. Nil if the statement has none: 1 behind a new start, or else as it was.
  public let step: Int?
  /// The source range of the statement.
  public let range: SourceRange

  public init(isEnabled: Bool, start: Int? = nil, step: Int? = nil, range: SourceRange) {
    self.isEnabled = isEnabled
    self.start = start
    self.step = step
    self.range = range
  }
}

/// A block construct (loop, alt, opt, par, critical, break, rect) in a sequence diagram.
public struct SequenceBlock: Sendable, Equatable, Codable {
  /// The kind of block.
  public let kind: SequenceBlockKind
  /// The block label text. Nil if no label.
  public let label: String?
  /// Messages within this block.
  public let messages: [SequenceMessage]
  /// Blocks nested in this block, outside its further branches. Nil if there are none.
  public let blocks: [SequenceBlock]?
  /// Further branches: `else` of an alt, `and` of a par, `option` of a critical. Nil if there are none.
  public let alternatives: [SequenceBlock]?
  /// The source range of the block.
  public let range: SourceRange

  public init(
    kind: SequenceBlockKind,
    label: String?,
    messages: [SequenceMessage],
    blocks: [SequenceBlock]? = nil,
    alternatives: [SequenceBlock]?,
    range: SourceRange
  ) {
    self.kind = kind
    self.label = label
    self.messages = messages
    self.blocks = blocks
    self.alternatives = alternatives
    self.range = range
  }
}

/// Kinds of block constructs in sequence diagrams.
public enum SequenceBlockKind: String, Sendable, Equatable, Codable {
  case alt
  case opt
  case loop
  case par
  case critical
  case `break`
  case rect
}
