/// The result of running layout — positioned nodes and routed edges.
public struct LayoutResult: Sendable, Equatable, Hashable, Codable {
  public var nodes: [PositionedNode]
  public var edges: [PositionedEdge]
  public var size: Size

  public init(nodes: [PositionedNode], edges: [PositionedEdge], size: Size) {
    self.nodes = nodes
    self.edges = edges
    self.size = size
  }
}

extension LayoutResult {
  /// Whether there are two lines between the same two nodes, in one direction or in both.
  var hasEdgesSideBySide: Bool {
    var pairs: Set<Set<String>> = []
    return edges.contains { !$0.points.isEmpty && $0.source != $0.target && !pairs.insert([$0.source, $0.target]).inserted }
  }

  /// Makes the picture larger if a text stands beyond its border.
  mutating func makeRoomForTexts() {
    let texts = edges.flatMap { [$0.label, $0.sourceLabel, $0.targetLabel] }.compactMap { $0 }
    let left = texts.map { $0.x - $0.width / 2 }.reduce(0, min), top = texts.map { $0.y - $0.height / 2 }.reduce(0, min)
    let right = texts.map { $0.x + $0.width / 2 }.reduce(size.width, max), bottom = texts.map { $0.y + $0.height / 2 }.reduce(size.height, max)
    size = Size(width: right - left, height: bottom - top)
    guard left < 0 || top < 0 else { return }

    // Not with a function that calls itself, because groups can be nested deeply. Every box comes after the group around it.
    var boxes = nodes.map { (node: $0, group: Int?.none) }, number = 0
    while number < boxes.count {
      boxes += boxes[number].node.children.map { ($0, number) }
      boxes[number].node.children = []
      boxes[number].node.x -= left
      boxes[number].node.y -= top
      number += 1
    }
    nodes = []
    for number in boxes.indices.reversed() {
      boxes[number].node.children.reverse()
      if let group = boxes[number].group { boxes[group].node.children.append(boxes[number].node) } else { nodes.append(boxes[number].node) }
    }
    nodes.reverse()

    func moved(_ label: PositionedLabel?) -> PositionedLabel? {
      label.map { PositionedLabel(x: $0.x - left, y: $0.y - top, width: $0.width, height: $0.height) }
    }
    for number in edges.indices {
      edges[number].points = edges[number].points.map { Point(x: $0.x - left, y: $0.y - top) }
      edges[number].label = moved(edges[number].label)
      edges[number].sourceLabel = moved(edges[number].sourceLabel)
      edges[number].targetLabel = moved(edges[number].targetLabel)
    }
  }
}

/// A node with its computed position after layout.
public struct PositionedNode: Sendable, Equatable, Hashable, Codable {
  public var id: String
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double
  public var shape: NodeShape
  public var children: [PositionedNode]

  public init(id: String, x: Double, y: Double, width: Double, height: Double, shape: NodeShape, children: [PositionedNode]) {
    self.id = id
    self.x = x
    self.y = y
    self.width = width
    self.height = height
    self.shape = shape
    self.children = children
  }
}

/// An edge with its computed path after layout.
public struct PositionedEdge: Sendable, Equatable, Hashable, Codable {
  public var id: String
  public var source: String
  public var target: String
  public var points: [Point]
  public var label: PositionedLabel?
  /// The text beside the line at its source, if the graph has one.
  public var sourceLabel: PositionedLabel?
  /// The text beside the line at its target, if the graph has one.
  public var targetLabel: PositionedLabel?

  public init(
    id: String, source: String, target: String, points: [Point], label: PositionedLabel?, sourceLabel: PositionedLabel? = nil,
    targetLabel: PositionedLabel? = nil
  ) {
    self.id = id
    self.source = source
    self.target = target
    self.points = points
    self.label = label
    self.sourceLabel = sourceLabel
    self.targetLabel = targetLabel
  }
}

/// A positioned label with center coordinates.
public struct PositionedLabel: Sendable, Equatable, Hashable, Codable {
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double

  public init(x: Double, y: Double, width: Double, height: Double) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }
}
