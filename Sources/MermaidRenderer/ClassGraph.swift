import DiagramRenderer
import LayoutEngine
import MermaidCore
import ParserCore

extension DrawingGraph {

  init(_ diagram: ClassDiagramAST, style: DiagramStyle) {
    self.init(
      style: style, direction: LayoutFlowDirection(diagram.direction ?? .topToBottom), title: LabelText.plain(diagram.frontmatter?.title ?? ""), headWidth: 1.5
    )
    let namespaces = Namespaces(diagram), notes = Dictionary(grouping: diagram.notes.enumerated(), by: \.element.forClass)

    // What is in each namespace, and last what is in none of them. A namespace has the place of its first class.
    let outside = diagram.namespaces.count
    var content: [[(place: Int, node: LayoutNode)]] = Array(repeating: [], count: outside + 1), places: [String: Int] = [:]
    for (place, definition) in diagram.classes.enumerated() {
      places[definition.id] = place
      let list = namespaces.numberOfClass[definition.id] ?? outside
      content[list] += (notes[definition.id] ?? []).map { (place, note($0.offset, text: LabelText.plain($0.element.text))) }
      content[list].append((place, box(definition.id, table: Self.table(of: definition))))
    }
    for (number, note) in notes[nil] ?? [] {
      content[namespaces.innermost(around: note.range) ?? outside].append((.max, self.note(number, text: LabelText.plain(note.text))))
    }
    func ordered(_ content: [(place: Int, node: LayoutNode)]) -> [LayoutNode] { content.sorted { $0.place < $1.place }.map(\.node) }
    for number in namespaces.fromInside {
      let namespace = diagram.namespaces[number]
      let id = places[namespace.name] == nil ? namespace.name : "\nnamespace \(namespace.name)"
      let node = group(id, title: LabelText.plain(namespace.name), direction: nil, children: ordered(content[number]))
      content[namespaces.parents[number] ?? outside].append((namespace.classes.compactMap { places[$0.id] }.min() ?? .max, node))
    }
    nodes = ordered(content[outside])

    for (number, relationship) in diagram.relationships.enumerated() {
      let line = relationship.isDashed ? "dashed" : "solid"
      connect(
        LayoutEdge(
          id: String(number), source: relationship.from, target: relationship.to,
          sourceKind: "\(line) \(relationship.startMarker)", targetKind: "\(line) \(relationship.endMarker)"
        ),
        text: LabelText.plain(relationship.label ?? ""), sourceText: LabelText.plain(relationship.fromCardinality ?? ""),
        targetText: LabelText.plain(relationship.toCardinality ?? ""),
        style: EdgeStyleOverride(
          arrowStyle: relationship.endMarker == .arrow ? nil : head(relationship.endMarker),
          sourceArrowStyle: relationship.startMarker == .none ? nil : head(relationship.startMarker),
          strokePattern: relationship.isDashed ? .dashed(lengths: [3, 3]) : nil
        )
      )
    }
    for (number, note) in diagram.notes.enumerated() {
      if let name = note.forClass { connectNote(number, to: name, isBefore: true) }
    }
  }

  private func head(_ marker: ClassRelationshipMarker) -> ArrowStyle {
    switch marker {
    case .none: ArrowStyle.none
    case .arrow: style.arrowStyle
    case .hollowTriangle: .hollowArrow
    case .filledDiamond: .diamond
    case .hollowDiamond: .hollowDiamond
    case .circle: .hollowCircle
    }
  }

  /// The name of a class, and its fields and methods in a block each.
  private static func table(of definition: ClassDefinition) -> NodeTable {
    let name = LabelText.plain((definition.label ?? definition.id) + (definition.generic.map { "<\($0)>" } ?? ""))
    let annotation = definition.annotation.map { NodeTable.Cell("«\(LabelText.plain($0))»") }
    let blocks = [definition.members.filter { !$0.isMethod }, definition.members.filter(\.isMethod)].filter { !$0.isEmpty }
    return NodeTable(title: [annotation, .init(name, isBold: true)].compactMap { $0 }, blocks: blocks.map { members in
      members.map { [.init(text(of: $0), isItalic: $0.isAbstract, isUnderlined: $0.isStatic)] }
    })
  }

  /// A member as the text has it. The type of a method stands behind a colon.
  private static func text(of member: ClassMember) -> String {
    func joined(_ type: String?, _ name: String?) -> String { [type, name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }
    var text = joined(member.isMethod ? nil : member.type, member.name)
    if member.isMethod {
      text += "(" + (member.parameters ?? []).map { joined($0.type, $0.name) }.joined(separator: ", ") + ")"
      if let type = member.type { text += " : " + type }
    }
    return (member.visibility?.rawValue ?? "") + LabelText.plain(text)
  }
}

/// How the namespaces of a class diagram lie in each other, by their numbers in `ClassDiagramAST.namespaces`.
private struct Namespaces {
  /// In the order in which they end. So each one comes before the one around it.
  let fromInside: [Int]
  /// The namespace around each one, if there is one.
  private(set) var parents: [Int?]
  /// The namespace of each class. If several name it, the last one has it, as in Mermaid, but an inner one rather than
  /// those around it.
  private(set) var numberOfClass: [String: Int] = [:]

  private let ranges: [Range<Int>]

  init(_ diagram: ClassDiagramAST) {
    let ranges = diagram.namespaces.map { $0.range.start.offset..<$0.range.end.offset }
    self.ranges = ranges
    // Several can end with the text, if it does not close them.
    fromInside = ranges.indices.sorted { (ranges[$0].upperBound, -ranges[$0].lowerBound) < (ranges[$1].upperBound, -ranges[$1].lowerBound) }
    parents = Array(repeating: nil, count: ranges.count)
    var open: [Int] = []
    for number in fromInside.reversed() {
      while let last = open.last, !ranges[last].contains(ranges[number].lowerBound) { open.removeLast() }
      parents[number] = open.last
      open.append(number)
    }
    for (number, namespace) in diagram.namespaces.enumerated() {
      for definition in namespace.classes {
        if let other = numberOfClass[definition.id], ranges[number].contains(ranges[other].lowerBound) { continue }
        numberOfClass[definition.id] = number
      }
    }
  }

  /// The smallest namespace with this part of the text in it.
  func innermost(around range: SourceRange) -> Int? {
    fromInside.first { ranges[$0].contains(range.start.offset) }
  }
}
