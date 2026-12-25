import ParserCore

/// What a call has in or behind its parentheses, besides the arguments.
public struct SqlCallOptions: Sendable, Equatable, Codable {
  /// `STRING_AGG(a, ',' ORDER BY b)`
  public internal(set) var orderBy: [OrderByItem] = []
  /// `GROUP_CONCAT(a SEPARATOR ';')`
  public internal(set) var separator: SqlExpression?
  /// `LISTAGG(a, ',') WITHIN GROUP (ORDER BY b)`
  public internal(set) var withinGroup: [OrderByItem] = []
  /// `COUNT(*) FILTER (WHERE a > 1)`
  public internal(set) var filter: SqlExpression?
  /// True for `LAG(a) IGNORE NULLS`, false for `LAG(a) RESPECT NULLS`.
  public internal(set) var ignoresNulls: Bool?
  /// `SUM(a) OVER (PARTITION BY b)`
  public internal(set) var window: SqlWindow?
}

// MARK: - Windows

/// The rows that a window function works on. All parts are optional.
public struct SqlWindow: Sendable, Equatable, Codable {
  /// The window of the `WINDOW` clause in `OVER w`, or the one that `OVER (w ORDER BY a)` adds to.
  public internal(set) var name: String?
  public internal(set) var partitionBy: [SqlExpression] = []
  public internal(set) var orderBy: [OrderByItem] = []
  public internal(set) var frame: SqlWindowFrame?
  public internal(set) var range: SourceRange
}

/// `WINDOW name AS (…)`
public struct SqlNamedWindow: Sendable, Equatable, Codable {
  public let name: String
  public let window: SqlWindow
  public let range: SourceRange
}

/// `ROWS BETWEEN 1 PRECEDING AND CURRENT ROW EXCLUDE TIES`
public struct SqlWindowFrame: Sendable, Equatable, Codable {
  public let unit: SqlFrameUnit
  public let start: SqlFrameBound
  /// Nil without `BETWEEN`. Then the frame ends at the current row.
  public let end: SqlFrameBound?
  public let exclusion: SqlFrameExclusion?
  public let range: SourceRange
}

public enum SqlFrameUnit: String, Sendable, Equatable, Codable {
  case rows = "ROWS"
  case range = "RANGE"
  case groups = "GROUPS"
}

public enum SqlFrameBound: Sendable, Equatable, Codable {
  case unboundedPreceding
  case preceding(SqlExpression)
  case currentRow
  case following(SqlExpression)
  case unboundedFollowing
}

public enum SqlFrameExclusion: String, Sendable, Equatable, Codable {
  case currentRow = "CURRENT ROW"
  case group = "GROUP"
  case ties = "TIES"
  case noOthers = "NO OTHERS"
}
