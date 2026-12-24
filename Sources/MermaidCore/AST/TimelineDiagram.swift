import ParserCore

/// Layout direction for a timeline diagram.
public enum TimelineDirection: String, Sendable, Equatable, Codable {
  /// Left-to-right layout (default).
  case leftToRight = "LR"
  /// Top-down (vertical) layout.
  case topDown = "TD"
}

/// AST for a Mermaid timeline diagram.
public struct TimelineDiagram: Sendable, Equatable, Codable {
  /// The layout direction of the timeline.
  public let direction: TimelineDirection
  /// The optional title of the timeline.
  public let title: String?
  /// Sections of the timeline.
  public let sections: [TimelineSection]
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
    direction: TimelineDirection = .leftToRight,
    title: String?,
    sections: [TimelineSection],
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.direction = direction
    self.title = title
    self.sections = sections
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }
}

/// A section in a timeline diagram.
public struct TimelineSection: Sendable, Equatable, Codable {
  /// The section name.
  public let name: String
  /// Time periods within this section.
  public let periods: [TimelinePeriod]
  /// The source range of the section.
  public let range: SourceRange

  public init(name: String, periods: [TimelinePeriod], range: SourceRange) {
    self.name = name
    self.periods = periods
    self.range = range
  }
}

/// A time period within a timeline section.
public struct TimelinePeriod: Sendable, Equatable, Codable {
  /// The period name (time label).
  public let name: String
  /// Events that occurred during this period.
  public let events: [TimelineEvent]
  /// The source range of the period.
  public let range: SourceRange

  public init(name: String, events: [TimelineEvent], range: SourceRange) {
    self.name = name
    self.events = events
    self.range = range
  }
}

/// An event within a timeline period.
public struct TimelineEvent: Sendable, Equatable, Codable {
  /// The event description text.
  public let text: String
  /// The source range of the event.
  public let range: SourceRange

  public init(text: String, range: SourceRange) {
    self.text = text
    self.range = range
  }
}
