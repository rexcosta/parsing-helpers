import DiagramRenderer
import LayoutEngine
import MermaidCore
import ParserCore

extension DrawingGraph {

  init(_ diagram: FlowchartDiagram, style: DiagramStyle) {
    self.init(style: style, direction: LayoutFlowDirection(diagram.direction), title: LabelText.plain(diagram.frontmatter?.title ?? ""))
    let subgraphs = Subgraphs(diagram)

    // The boxes and groups in each group, and where the text uses them first. The range of a box is where it got its
    // text. The arrows tell if it was used before.
    var content: [[(offset: Int, node: LayoutNode)]] = Array(repeating: [], count: subgraphs.groups.count)
    var firstUse: [String: Int] = [:]
    for edge in subgraphs.edges {
      for id in [edge.from, edge.to] where firstUse[id] == nil { firstUse[id] = edge.range.start.offset }
    }
    var offset = Int.max
    for node in diagram.nodes.reversed() {
      offset = min(offset, node.range.start.offset, firstUse[node.id] ?? .max)
      let box = box(node.id, text: LabelText.plain(node.label ?? node.id), shape: NodeShape(node.shape))
      content[subgraphs.groupOfNode[node.id] ?? 0].append((offset, box))
    }
    func ordered(_ content: [(offset: Int, node: LayoutNode)]) -> [LayoutNode] {
      content.reversed().sorted { $0.offset < $1.offset }.map(\.node)
    }
    for (number, group) in subgraphs.groups.enumerated().dropFirst().reversed() {
      let node = self.group(
        group.id, title: LabelText.plain(group.title ?? group.id), direction: group.direction.map(LayoutFlowDirection.init),
        children: ordered(content[number])
      )
      content[group.parent].append((group.offset, node))
    }
    nodes = ordered(content[0])

    for (number, edge) in subgraphs.edges.enumerated() {
      connect(
        LayoutEdge(
          id: String(number), source: edge.from, target: edge.to,
          sourceKind: "\(edge.style) \(edge.startMarker)", targetKind: "\(edge.style) \(edge.endMarker)"
        ),
        text: LabelText.plain(edge.label ?? ""),
        style: EdgeStyleOverride(
          strokeWidth: edge.style == .thick ? style.edgeStrokeWidth + 2 : nil,
          arrowStyle: edge.endMarker == .arrow ? nil : head(edge.endMarker),
          sourceArrowStyle: edge.startMarker == .none ? nil : head(edge.startMarker),
          strokePattern: edge.style == .dotted ? .dashed(lengths: [3, 3]) : nil
        ),
        isHidden: edge.style == .invisible
      )
    }
  }

  private func head(_ marker: FlowchartEdgeMarker) -> ArrowStyle {
    switch marker {
    case .none: ArrowStyle.none
    case .arrow: style.arrowStyle
    case .circle: .circle
    case .cross: .cross
    }
  }
}

/// The subgraphs of a flowchart as a flat list, and what is in them.
private struct Subgraphs {
  struct Group {
    var id = ""
    var title: String?
    var direction: FlowchartDirection?
    var offset = 0
    /// The number of the group around it.
    var parent = 0
  }

  /// Each group comes behind the one around it. Number 0 is the flowchart itself. Subgraphs with the same id are one
  /// group, at the place of the first one.
  private(set) var groups = [Group()]
  /// The group of each box. One that several subgraphs name belongs to the subgraph that ends first, as in Mermaid.
  private(set) var groupOfNode: [String: Int] = [:]
  /// All arrows of the flowchart, in the order of the text.
  private(set) var edges: [FlowchartEdge]

  init(_ diagram: FlowchartDiagram) {
    edges = diagram.edges
    var numbers: [String: Int] = [:]
    var open = diagram.subgraphs.reversed().map { (subgraph: $0, parent: 0) }
    while let (subgraph, parent) = open.popLast() {
      let number = numbers[subgraph.id] ?? groups.count
      if number == groups.count {
        groups.append(Group(id: subgraph.id, offset: subgraph.range.start.offset, parent: parent))
        numbers[subgraph.id] = number
      }
      groups[number].title = groups[number].title ?? subgraph.label
      groups[number].direction = groups[number].direction ?? subgraph.direction
      edges += subgraph.edges
      open += subgraph.subgraphs.reversed().map { ($0, number) }
    }
    edges.sort { $0.range.start.offset < $1.range.start.offset }

    var ended: [FlowchartSubgraph] = [], rest = diagram.subgraphs
    while let subgraph = rest.popLast() {
      ended.append(subgraph)
      rest += subgraph.subgraphs
    }
    for subgraph in ended.reversed() {
      for id in subgraph.nodeIds where groupOfNode[id] == nil { groupOfNode[id] = numbers[subgraph.id] }
    }
  }
}

extension LayoutFlowDirection {
  init(_ direction: FlowchartDirection) {
    self = switch direction {
    case .TB, .TD: .topToBottom
    case .BT: .bottomToTop
    case .RL: .rightToLeft
    case .LR: .leftToRight
    }
  }
}

extension NodeShape {
  init(_ shape: FlowchartNodeShape) {
    self = switch shape {
    case .rectangle, .default: .rectangle
    case .roundedRect: .roundedRect
    case .stadium: .stadium
    case .subroutine: .subroutine
    case .cylinder: .cylindrical
    case .circle: .circle
    case .doubleCircle: .doubleCircle
    case .asymmetric: .asymmetric
    case .rhombus: .diamond
    case .hexagon: .hexagon
    case .parallelogram: .parallelogram
    case .parallelogramAlt: .parallelogramAlt
    case .trapezoid: .trapezoid
    case .trapezoidAlt: .trapezoidAlt
    case .ellipse: .ellipse
    }
  }
}
