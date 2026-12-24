import ParserCore

// MARK: - MermaidLabel

/// A text label with source tracking.
public struct MermaidLabel: Sendable, Equatable, Codable {
  /// The label text content.
  public let text: String
  /// The source range of the label in the original input.
  public let range: SourceRange

  public init(text: String, range: SourceRange) {
    self.text = text
    self.range = range
  }
}

// MARK: - Styling

/// A named style definition (e.g., `classDef` in flowchart).
public struct StyleDefinition: Sendable, Equatable, Codable {
  /// The style class name.
  public let name: String
  /// CSS-like property key-value pairs.
  public let properties: [String: String]
  /// The source range of the style definition.
  public let range: SourceRange

  public init(name: String, properties: [String: String], range: SourceRange) {
    self.name = name
    self.properties = properties
    self.range = range
  }
}

/// An inline style applied to a specific node (e.g., `style A fill:#f00`).
public struct InlineStyle: Sendable, Equatable, Codable {
  /// The target node identifier.
  public let targetNodeId: String
  /// CSS-like property key-value pairs.
  public let properties: [String: String]
  /// The source range of the inline style statement.
  public let range: SourceRange

  public init(targetNodeId: String, properties: [String: String], range: SourceRange) {
    self.targetNodeId = targetNodeId
    self.properties = properties
    self.range = range
  }
}

/// A class application binding node IDs to a style class (e.g., `class A,B className`).
public struct ClassApplication: Sendable, Equatable, Codable {
  /// The node identifiers to which the class is applied.
  public let nodeIds: [String]
  /// The style class name.
  public let className: String
  /// The source range of the class application statement.
  public let range: SourceRange

  public init(nodeIds: [String], className: String, range: SourceRange) {
    self.nodeIds = nodeIds
    self.className = className
    self.range = range
  }
}

/// A link style definition (e.g., `linkStyle 0 stroke:#ff3`).
public struct LinkStyle: Sendable, Equatable, Codable {
  /// The target link (by index or default).
  public let target: LinkStyleTarget
  /// CSS-like property key-value pairs.
  public let properties: [String: String]
  /// The source range of the link style statement.
  public let range: SourceRange

  public init(target: LinkStyleTarget, properties: [String: String], range: SourceRange) {
    self.target = target
    self.properties = properties
    self.range = range
  }
}

/// The target of a link style: a specific link index or the default style.
public enum LinkStyleTarget: Sendable, Equatable, Codable {
  /// A specific link by zero-based index.
  case index(Int)
  /// The default link style.
  case defaultStyle
}

// MARK: - Interaction

/// A click action binding a node to a URL or callback.
public struct ClickAction: Sendable, Equatable, Codable {
  /// The target node identifier.
  public let nodeId: String
  /// The action type (URL navigation or JavaScript callback).
  public let action: ClickActionType
  /// An optional tooltip displayed on hover.
  public let tooltip: String?
  /// The source range of the click action statement.
  public let range: SourceRange

  public init(nodeId: String, action: ClickActionType, tooltip: String?, range: SourceRange) {
    self.nodeId = nodeId
    self.action = action
    self.tooltip = tooltip
    self.range = range
  }
}

/// The type of click action.
public enum ClickActionType: Sendable, Equatable, Codable {
  /// Navigate to a URL.
  case url(String)
  /// Invoke a named JavaScript callback function.
  case callback(String)
}

// MARK: - Frontmatter & Directives

/// YAML frontmatter configuration extracted from the diagram source.
///
/// Frontmatter appears between `---` markers at the start of the input.
/// The raw YAML text is stored as-is without parsing into a YAML value tree.
public struct FrontmatterConfig: Sendable, Equatable, Codable {
  /// An optional title extracted from the frontmatter.
  public let title: String?
  /// The raw YAML text between the `---` delimiters.
  public let rawYAML: String
  /// The source range of the frontmatter block (including delimiters).
  public let range: SourceRange

  public init(title: String?, rawYAML: String, range: SourceRange) {
    self.title = title
    self.rawYAML = rawYAML
    self.range = range
  }
}

/// A Mermaid directive (e.g., `%%{init: {"theme": "dark"}}%%`).
public struct Directive: Sendable, Equatable, Codable {
  /// The directive type.
  public let type: DirectiveType
  /// The directive content (the JSON or text inside the directive).
  public let content: String
  /// The source range of the directive.
  public let range: SourceRange

  public init(type: DirectiveType, content: String, range: SourceRange) {
    self.type = type
    self.content = content
    self.range = range
  }
}

/// Types of Mermaid directives.
public enum DirectiveType: String, Sendable, Equatable, Codable {
  /// The `init` directive for configuring diagram rendering.
  case initialize = "init"
}

// MARK: - Direction

/// Layout direction for Mermaid diagrams.
public enum MermaidDirection: Sendable, Equatable, Codable {
  /// Top to bottom layout.
  case topToBottom
  /// Bottom to top layout.
  case bottomToTop
  /// Left to right layout.
  case leftToRight
  /// Right to left layout.
  case rightToLeft
}

package extension MermaidDirection {
  /// The direction behind the word `direction`: `TB`, `TD`, `BT`, `LR` or `RL`, in upper or lower case.
  init?(keyword: String) {
    switch keyword.uppercased() {
    case "TB", "TD": self = .topToBottom
    case "BT": self = .bottomToTop
    case "LR": self = .leftToRight
    case "RL": self = .rightToLeft
    default: return nil
    }
  }
}
