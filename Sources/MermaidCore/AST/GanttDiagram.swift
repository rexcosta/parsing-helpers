import ParserCore

/// AST for a Mermaid Gantt chart diagram.
public struct GanttDiagram: Sendable, Equatable, Codable {
  /// The optional title of the Gantt chart.
  public let title: String?
  /// The date format string (e.g., "YYYY-MM-DD").
  public let dateFormat: String
  /// The axis format string for display.
  public let axisFormat: String
  /// The tick interval string.
  public let tickInterval: String?
  /// Whether inclusive end dates are enabled.
  public let inclusiveEndDates: Bool
  /// Whether the axis is displayed on top.
  public let topAxis: Bool
  /// Excluded dates or day patterns.
  public let excludes: [GanttExclude]
  /// Included dates or day patterns.
  public let includes: [GanttInclude]
  /// The today marker style. Nil if default.
  public let todayMarker: String?
  /// The weekday start configuration.
  public let weekday: GanttWeekday
  /// The weekend start configuration.
  public let weekend: GanttWeekend
  /// Sections of the Gantt chart.
  public let sections: [GanttSection]
  /// Click action bindings for tasks.
  public let clickActions: [GanttClickAction]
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
    title: String?,
    dateFormat: String,
    axisFormat: String,
    tickInterval: String?,
    inclusiveEndDates: Bool,
    topAxis: Bool,
    excludes: [GanttExclude],
    includes: [GanttInclude],
    todayMarker: String?,
    weekday: GanttWeekday,
    weekend: GanttWeekend,
    sections: [GanttSection],
    clickActions: [GanttClickAction],
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.title = title
    self.dateFormat = dateFormat
    self.axisFormat = axisFormat
    self.tickInterval = tickInterval
    self.inclusiveEndDates = inclusiveEndDates
    self.topAxis = topAxis
    self.excludes = excludes
    self.includes = includes
    self.todayMarker = todayMarker
    self.weekday = weekday
    self.weekend = weekend
    self.sections = sections
    self.clickActions = clickActions
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }
}

/// A section in a Gantt chart.
public struct GanttSection: Sendable, Equatable, Codable {
  /// The section name.
  public let name: String
  /// Tasks within this section.
  public let tasks: [GanttTask]
  /// The source range of the section.
  public let range: SourceRange

  public init(name: String, tasks: [GanttTask], range: SourceRange) {
    self.name = name
    self.tasks = tasks
    self.range = range
  }
}

/// A task in a Gantt chart.
public struct GanttTask: Sendable, Equatable, Codable {
  /// The task display name.
  public let name: String
  /// The task identifier. Auto-generated as "task1", "task2", etc. if not specified.
  public let id: String
  /// The task status/type flags.
  public let tags: GanttTaskTags
  /// The start date specification (date, after reference, etc.).
  public let startSpec: GanttDateSpec?
  /// The end date specification (date, duration, until reference, etc.).
  public let endSpec: GanttDateSpec?
  /// The source range of the task declaration.
  public let range: SourceRange

  public init(
    name: String,
    id: String,
    tags: GanttTaskTags,
    startSpec: GanttDateSpec?,
    endSpec: GanttDateSpec?,
    range: SourceRange
  ) {
    self.name = name
    self.id = id
    self.tags = tags
    self.startSpec = startSpec
    self.endSpec = endSpec
    self.range = range
  }
}

/// Task status/type flags (struct with boolean fields per AC).
public struct GanttTaskTags: Sendable, Equatable, Codable {
  /// Task is completed.
  public let done: Bool
  /// Task is currently active.
  public let active: Bool
  /// Task is on the critical path.
  public let crit: Bool
  /// Task is a milestone (zero duration).
  public let milestone: Bool
  /// Task has vertical marker rendering.
  public let vert: Bool

  public init(
    done: Bool = false,
    active: Bool = false,
    crit: Bool = false,
    milestone: Bool = false,
    vert: Bool = false
  ) {
    self.done = done
    self.active = active
    self.crit = crit
    self.milestone = milestone
    self.vert = vert
  }
}

/// Date specification for a Gantt task start or end.
public enum GanttDateSpec: Sendable, Equatable, Codable {
  /// An explicit date string (parsed according to dateFormat).
  case date(String)
  /// A duration string (e.g., "5d", "2w", "4h").
  case duration(String)
  /// Start after the latest end of referenced tasks.
  case after([String])
  /// End at the earliest start of referenced tasks.
  case until([String])
}

/// Exclusion entry for Gantt duration calculations.
public enum GanttExclude: Sendable, Equatable, Codable {
  /// Exclude weekends.
  case weekends
  /// Exclude a specific day of the week.
  case dayOfWeek(String)
  /// Exclude a specific date.
  case specificDate(String)
}

/// Inclusion entry for Gantt duration calculations.
public enum GanttInclude: Sendable, Equatable, Codable {
  /// Include a specific day of the week.
  case dayOfWeek(String)
  /// Include a specific date.
  case specificDate(String)
}

/// Week start day configuration for Gantt charts.
public enum GanttWeekday: String, Sendable, Equatable, Codable {
  case sunday
  case monday
  case tuesday
  case wednesday
  case thursday
  case friday
  case saturday
}

/// Weekend start day configuration for Gantt charts.
public enum GanttWeekend: String, Sendable, Equatable, Codable {
  /// Weekends start on Friday (Fri-Sat).
  case friday
  /// Weekends start on Saturday (Sat-Sun, default).
  case saturday
}

/// A click action binding for a Gantt task.
public struct GanttClickAction: Sendable, Equatable, Codable {
  /// The task identifier this click action binds to.
  public let taskId: String
  /// The URL href, if present.
  public let href: String?
  /// The callback function name, if present.
  public let callback: String?
  /// The source range of the click statement.
  public let range: SourceRange

  public init(taskId: String, href: String?, callback: String?, range: SourceRange) {
    self.taskId = taskId
    self.href = href
    self.callback = callback
    self.range = range
  }
}
