import DiagramRenderer
import LayoutEngine
import MermaidCore

extension DrawingGraph {

  init(_ diagram: ERDiagram, style: DiagramStyle) {
    self.init(
      style: style, direction: LayoutFlowDirection(diagram.direction ?? .topToBottom), title: diagram.frontmatter?.title, headWidth: 1.5
    )
    nodes = diagram.entities.map { box($0.id, table: Self.table(of: $0)) }
    for (number, relationship) in diagram.relationships.enumerated() {
      let isDashed = relationship.identification == .nonIdentifying, line = isDashed ? "dashed" : "solid"
      connect(
        LayoutEdge(
          id: String(number), source: relationship.from, target: relationship.to,
          sourceKind: "\(line) \(relationship.fromCardinality)", targetKind: "\(line) \(relationship.toCardinality)"
        ),
        text: LabelText.plain(relationship.label),
        style: EdgeStyleOverride(
          arrowStyle: ArrowStyle(relationship.toCardinality), sourceArrowStyle: ArrowStyle(relationship.fromCardinality),
          strokePattern: isDashed ? .dashed(lengths: [3, 3]) : nil
        )
      )
    }
  }

  /// The name of an entity, and a row for each attribute: type, name, keys and comment. Columns without any text are left out.
  private static func table(of entity: EREntity) -> NodeTable {
    let name = NodeTable.Cell(LabelText.plain(entity.alias ?? entity.id), isBold: true)
    let rows = entity.attributes.map { attribute in
      let keys = attribute.keys.map(\.rawValue).joined(separator: ", ")
      return [attribute.type.withAngleBrackets, attribute.name, keys, attribute.comment ?? ""].map(LabelText.plain)
    }
    let columns = (0..<4).filter { column in rows.contains { !$0[column].isEmpty } }
    return NodeTable(title: [name], blocks: rows.isEmpty ? [] : [rows.map { row in columns.map { .init(row[$0]) } }])
  }
}

private extension ArrowStyle {
  init(_ cardinality: ERCardinality) {
    self = switch cardinality {
    case .exactlyOne: .one
    case .zeroOrOne: .zeroOrOne
    case .oneOrMore: .oneOrMore
    case .zeroOrMore: .zeroOrMore
    }
  }
}
