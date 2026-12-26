import DbmlParser
import DiagramRenderer
import LayoutEngine

extension DrawingGraph {

  init(_ schema: ResolvedSchema, title: String, notes: [NoteContent], style: DiagramStyle) {
    self.init(style: style, direction: .topToBottom, title: title.plain, headWidth: 1.5)
    let fontSize = style.nodeFontSize, connected = schema.connected

    var boxes: [String: LayoutNode] = [:]
    for table in schema.tables { boxes[table.name.id] = box(table.name.id, table: NodeTable(table, fontSize: fontSize)) }
    let frames = schema.groups.map { group in
      let tables = group.tables.compactMap { boxes.removeValue(forKey: $0) }
      putInRows(tables.filter { !connected.contains($0.id) })
      return self.group(group.id, title: group.name.plain, direction: nil, children: tables)
    }
    let tables = schema.tables.compactMap { boxes[$0.name.id] }
    let others = schema.enums.map { box("Enum \($0.name.id)", table: NodeTable($0.name, $0.values, fontSize: fontSize)) }
      + notes.enumerated().map { note($0.offset, text: $0.element.text(fontSize: fontSize)) }

    // What has no line to something else stands below all that has one.
    let alone = [frames, tables].map { $0.filter { !connected.contains($0.id) } } + [others]
    for boxes in alone { putInRows(boxes) }
    nodes = ([(tables + frames).filter { connected.contains($0.id) }] + alone).filter { !$0.isEmpty }.map { block($0) }
    for (block, next) in zip(nodes, nodes.dropFirst()) { put(next, behind: block) }

    for relationship in schema.relationships {
      let source = relationship.source, target = relationship.target
      connect(
        LayoutEdge(
          id: String(relationship.number), source: source.table, target: target.table,
          sourceKind: "\(source.arrowStyle)", targetKind: "\(target.arrowStyle)"
        ),
        text: relationship.name?.plain ?? "", sourceText: source.text, targetText: target.text,
        style: EdgeStyleOverride(arrowStyle: target.arrowStyle, sourceArrowStyle: source.arrowStyle)
      )
    }
  }
}

private extension ResolvedSchema {
  /// The IDs of the tables and groups with a line to something outside of them.
  var connected: Set<String> {
    let groupIDs = Dictionary(groups.flatMap { group in group.tables.map { ($0, group.id) } }, uniquingKeysWith: { first, _ in first })
    return relationships.reduce(into: []) { connected, relationship in
      let tables = [relationship.source.table, relationship.target.table], groups = tables.map { groupIDs[$0] }
      if tables[0] != tables[1] { connected.formUnion(tables) }
      if groups[0] != groups[1] { connected.formUnion(groups.compactMap { $0 }) }
    }
  }
}

private extension ResolvedSchema.Group {
  var id: String { "TableGroup \(name.quotedIfNeeded)" }
}

private extension NoteContent {
  /// The text in lines that do not make a box much wider than its other texts.
  func text(fontSize: Double) -> String { TextSize.broken(text.plain, fontSize: fontSize, width: 20 * fontSize) }
}

private extension ResolvedSchema.End {
  /// How many rows of this table there are for a row at the other end.
  var arrowStyle: ArrowStyle {
    isMany ? (isOptional ? .zeroOrMore : .oneOrMore) : (isOptional ? .zeroOrOne : .one)
  }

  /// The column, or several as DBML writes them: `(id, country)`. There a name with a comma has quotes, because it would
  /// look like two.
  var text: String {
    let isList = columns.count > 1
    return (isList ? "(\(columns.map { $0.quoted(ifItHas: ",") }.joined(separator: ", ")))" : columns.first ?? "").plain
  }
}

private extension NodeTable {

  /// The name of a table, and a row for each column: name, type, marks and note.
  init(_ table: ResolvedSchema.Table, fontSize: Double) {
    let keys = Set(table.indexes.filter { $0.settings.contains(.pk) }.flatMap(\.columns))
    // Of several columns that are unique together, each one can have a value more than once.
    let unique = Set(table.indexes.filter { $0.settings.contains(.unique) && $0.columns.count == 1 }.flatMap(\.columns))
    self.init(title: [.init(table.name.title.plain, isBold: true)], rows: table.columns.map { column in
      let settings = column.settings, inIndex = IndexColumn.column(column.name)
      let marks = [
        settings.contains(.primaryKey) || keys.contains(inIndex) ? "pk" : nil,
        settings.contains(.unique) || unique.contains(inIndex) ? "unique" : nil,
        settings.contains(.notNull) ? "not null" : nil,
        settings.contains(.increment) ? "increment" : nil,
      ].compactMap { $0 }
      let notes = settings.compactMap { setting -> String? in
        if case .note(let note) = setting { note.text(fontSize: fontSize) } else { nil }
      }
      let arguments = column.type.args.map { "(\($0.joined(separator: ", ")))" } ?? ""
      let type = SchemaName(column.type.schema, column.type.name).title + arguments
      return [column.name.plain, type.plain, marks.joined(separator: ", "), notes.joined(separator: "\n")]
    })
  }

  /// The name of an enum, and a row for each value, with its note. The word above the name says that this is no table.
  init(_ name: SchemaName, _ values: [EnumValue], fontSize: Double) {
    self.init(title: [.init("enum", isItalic: true), .init(name.title.plain, isBold: true)], rows: values.map { value in
      let notes = value.settings.map { setting in
        switch setting { case .note(let note): note.text(fontSize: fontSize) }
      }
      return [value.name.plain, notes.joined(separator: "\n")]
    })
  }
}

private extension String {
  /// The text as a picture needs it: `\n` between two lines, and no empty lines at the ends.
  var plain: String {
    var lines = split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)[...]
    while let first = lines.first, first.allSatisfy(\.isWhitespace) { lines.removeFirst() }
    while let last = lines.last, last.allSatisfy(\.isWhitespace) { lines.removeLast() }
    return lines.joined(separator: "\n").replacing("\t", with: " ")
  }
}
