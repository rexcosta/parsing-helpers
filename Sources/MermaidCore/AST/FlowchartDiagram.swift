import ParserCore

/// AST for a Mermaid flowchart (or graph) diagram.
public struct FlowchartDiagram: Sendable, Equatable, Codable {
  /// The layout direction of the flowchart.
  public let direction: FlowchartDirection
  /// All nodes in the flowchart (flat model — includes nodes inside subgraphs).
  public let nodes: [FlowchartNode]
  /// All top-level edges in the flowchart.
  public let edges: [FlowchartEdge]
  /// All subgraphs in the flowchart.
  public let subgraphs: [FlowchartSubgraph]
  /// Style class definitions parsed from `classDef` statements.
  public let styleDefinitions: [StyleDefinition]
  /// Class applications parsed from `class` statements.
  public let classApplications: [ClassApplication]
  /// Link style definitions parsed from `linkStyle` statements.
  public let linkStyles: [LinkStyle]
  /// Click action definitions parsed from `click` statements.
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
    direction: FlowchartDirection,
    nodes: [FlowchartNode],
    edges: [FlowchartEdge],
    subgraphs: [FlowchartSubgraph],
    styleDefinitions: [StyleDefinition] = [],
    classApplications: [ClassApplication] = [],
    linkStyles: [LinkStyle] = [],
    clickActions: [ClickAction] = [],
    range: SourceRange,
    accessibilityTitle: String? = nil,
    accessibilityDescription: String? = nil,
    frontmatter: FrontmatterConfig? = nil,
    directives: [Directive] = []
  ) {
    self.direction = direction
    self.nodes = nodes
    self.edges = edges
    self.subgraphs = subgraphs
    self.styleDefinitions = styleDefinitions
    self.classApplications = classApplications
    self.linkStyles = linkStyles
    self.clickActions = clickActions
    self.range = range
    self.accessibilityTitle = accessibilityTitle
    self.accessibilityDescription = accessibilityDescription
    self.frontmatter = frontmatter
    self.directives = directives
  }
}

/// Layout direction for a flowchart.
public enum FlowchartDirection: String, Sendable, Equatable, Codable {
  /// Top to bottom.
  case TB
  /// Top-down (alias for TB).
  case TD
  /// Bottom to top.
  case BT
  /// Right to left.
  case RL
  /// Left to right.
  case LR
}

/// A node in a flowchart diagram.
public struct FlowchartNode: Sendable, Equatable, Codable {
  /// The unique identifier of the node.
  public let id: String
  /// The display label (may differ from id). Nil if no explicit label.
  public let label: String?
  /// The visual shape of the node.
  public let shape: FlowchartNodeShape
  /// The classes given to the node with `:::`.
  public let styleClasses: [String]
  /// The source range of the node declaration.
  public let range: SourceRange

  public init(id: String, label: String?, shape: FlowchartNodeShape, styleClasses: [String] = [], range: SourceRange) {
    self.id = id
    self.label = label
    self.shape = shape
    self.styleClasses = styleClasses
    self.range = range
  }
}

/// Visual shapes for flowchart nodes.
public enum FlowchartNodeShape: String, Sendable, Equatable, Codable {
  case rectangle
  case roundedRect
  case stadium
  case subroutine
  case cylinder
  case circle
  case doubleCircle
  case asymmetric
  case rhombus
  case hexagon
  case parallelogram
  case parallelogramAlt
  case trapezoid
  case trapezoidAlt
  case ellipse
  case `default`
}

/// An edge (connection) between two nodes in a flowchart.
public struct FlowchartEdge: Sendable, Equatable, Codable {
  /// The source node identifier.
  public let from: String
  /// The target node identifier.
  public let to: String
  /// The edge label text. Nil if no label.
  public let label: String?
  /// The visual style of the edge.
  public let style: FlowchartEdgeStyle
  /// The identifier of the edge itself: `e1` in `A e1@--> B`. Nil if it has none.
  public let edgeId: String?
  /// What the edge has at its source node, for example an arrowhead in `<-->`.
  public let startMarker: FlowchartEdgeMarker
  /// What the edge has at its target node, for example an arrowhead in `-->`.
  public let endMarker: FlowchartEdgeMarker
  /// The source range of the edge declaration.
  public let range: SourceRange

  public init(
    from: String,
    to: String,
    label: String?,
    style: FlowchartEdgeStyle,
    startMarker: FlowchartEdgeMarker = .none,
    endMarker: FlowchartEdgeMarker = .arrow,
    edgeId: String? = nil,
    range: SourceRange
  ) {
    self.from = from
    self.to = to
    self.label = label
    self.style = style
    self.startMarker = startMarker
    self.endMarker = endMarker
    self.edgeId = edgeId
    self.range = range
  }
}

/// Visual styles for flowchart edges.
public enum FlowchartEdgeStyle: String, Sendable, Equatable, Codable {
  case solid
  case dotted
  case thick
  case invisible
}

/// What a flowchart edge has at one of its ends.
public enum FlowchartEdgeMarker: String, Sendable, Equatable, Codable {
  /// Nothing, as at both ends of `---`.
  case none
  /// An arrowhead: `<` or `>`.
  case arrow
  /// A circle: `o`.
  case circle
  /// A cross: `x`.
  case cross
}

/// A subgraph grouping in a flowchart.
public struct FlowchartSubgraph: Sendable, Equatable, Codable {
  /// The subgraph identifier.
  public let id: String
  /// The display label. Nil if no explicit label. The title of a Markdown string has its quotes and backticks.
  public let label: String?
  /// Optional direction override for this subgraph.
  public let direction: FlowchartDirection?
  /// IDs of nodes within this subgraph (flat reference model).
  public let nodeIds: [String]
  /// Edges within this subgraph.
  public let edges: [FlowchartEdge]
  /// Nested subgraphs.
  public let subgraphs: [FlowchartSubgraph]
  /// The source range of the subgraph declaration.
  public let range: SourceRange

  public init(
    id: String,
    label: String?,
    direction: FlowchartDirection?,
    nodeIds: [String],
    edges: [FlowchartEdge],
    subgraphs: [FlowchartSubgraph],
    range: SourceRange
  ) {
    self.id = id
    self.label = label
    self.direction = direction
    self.nodeIds = nodeIds
    self.edges = edges
    self.subgraphs = subgraphs
    self.range = range
  }
}
