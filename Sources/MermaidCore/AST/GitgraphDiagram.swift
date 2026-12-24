import ParserCore

/// Layout direction for a gitgraph diagram.
public enum GitgraphDirection: String, Sendable, Equatable, Codable {
  /// Left-to-right layout (default).
  case leftToRight = "LR"
  /// Top-to-bottom layout.
  case topToBottom = "TB"
  /// Bottom-to-top layout.
  case bottomToTop = "BT"
}

/// Types of commits in a gitgraph.
public enum GitgraphCommitType: Int, Sendable, Equatable, Codable {
  case normal = 0
  case reverse = 1
  case highlight = 2
  case merge = 3
  case cherryPick = 4
}

/// AST for a Mermaid gitgraph diagram.
public struct GitgraphDiagram: Sendable, Equatable, Codable {
  /// Layout direction for the diagram.
  public let direction: GitgraphDirection
  /// All commits in the diagram, in order of creation.
  public let commits: [GitgraphCommit]
  /// All branches declared in the diagram, in order of creation.
  public let branches: [GitgraphBranch]
  /// The current branch at the end of parsing.
  public let currentBranch: String
  /// The name of the main branch (default "main").
  public let mainBranchName: String
  /// The display order of the main branch (default 0).
  public let mainBranchOrder: Int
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
    direction: GitgraphDirection = .leftToRight,
    commits: [GitgraphCommit],
    branches: [GitgraphBranch],
    currentBranch: String,
    mainBranchName: String = "main",
    mainBranchOrder: Int = 0,
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.direction = direction
    self.commits = commits
    self.branches = branches
    self.currentBranch = currentBranch
    self.mainBranchName = mainBranchName
    self.mainBranchOrder = mainBranchOrder
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }
}

/// A commit in a gitgraph diagram.
public struct GitgraphCommit: Sendable, Equatable, Codable {
  /// The commit id (auto-generated or custom).
  public let id: String
  /// The commit message (empty string if not specified).
  public let message: String
  /// Sequential index (0-based, in order of creation).
  public let seq: Int
  /// The commit type.
  public let type: GitgraphCommitType
  /// Tags associated with the commit (additive).
  public let tags: [String]
  /// Parent commit IDs.
  public let parents: [String]
  /// The branch the commit was created on.
  public let branch: String
  /// Whether the commit ID was explicitly specified by the user.
  public let customId: Bool
  /// The explicit commit type specified by the user (nil if not specified).
  public let customType: GitgraphCommitType?
  /// The source range of the commit statement.
  public let range: SourceRange

  public init(
    id: String,
    message: String,
    seq: Int,
    type: GitgraphCommitType,
    tags: [String],
    parents: [String],
    branch: String,
    customId: Bool,
    customType: GitgraphCommitType?,
    range: SourceRange
  ) {
    self.id = id
    self.message = message
    self.seq = seq
    self.type = type
    self.tags = tags
    self.parents = parents
    self.branch = branch
    self.customId = customId
    self.customType = customType
    self.range = range
  }
}

/// A branch creation in a gitgraph diagram.
public struct GitgraphBranch: Sendable, Equatable, Codable {
  /// The branch name.
  public let name: String
  /// Optional order for branch layout.
  public let order: Int?
  /// The source range of the branch statement.
  public let range: SourceRange

  public init(name: String, order: Int?, range: SourceRange) {
    self.name = name
    self.order = order
    self.range = range
  }
}
