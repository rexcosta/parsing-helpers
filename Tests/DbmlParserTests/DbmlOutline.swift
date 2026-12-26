import DbmlParser
import ParserCore

/// What the parser reads in a text, in short, for tests that look at all of it: `Table t {id int [pk]; note: x}`.
struct DbmlOutline {
  /// The messages, with the text that each one marks: `Unexpected token ';' «;»`.
  let messages: [String]
  /// Where the messages begin.
  let offsets: [Int]
  let definitions: [String]
  /// The kinds of all nodes: `document(table(column))`.
  let tree: String

  init(_ text: String) {
    let result = DbmlParser().parse(text)
    messages = result.diagnostics.map { "\($0.message) «\($0.range.substring(from: text))»" }
    offsets = result.diagnostics.map(\.range.start.offset)
    definitions = result.schema.map(Self.definitions) ?? []
    tree = result.ast.map(Self.tree) ?? ""
  }

  private static func tree(_ node: DbmlASTNode) -> String {
    "\(node.kind)" + (node.children.isEmpty ? "" : "(\(node.children.map(tree).joined(separator: ", ")))")
  }

  private static func definitions(_ schema: DbmlSchema) -> [String] {
    var lines: [String] = []
    if let project = schema.project {
      lines.append("Project \(project.name ?? "-") \(block(project.settings.map { "\($0.key): \(text($0.value))" } + note(project.note)))")
    }
    for table in schema.tables {
      let parts = table.columns.map(column) + table.partialInjections.map { "~\($0.partialName)" } + table.indexes.map(index)
        + table.checkConstraints.map(check) + (table.records.map { [records($0)] } ?? []) + note(table.note)
      let alias = table.alias.map { " as \($0)" } ?? ""
      lines.append("Table \(name(table.schema, table.name))\(alias)\(settings(table.settings)) \(block(parts))")
    }
    for partial in schema.tablePartials {
      let parts = partial.columns.map(column) + partial.indexes.map(index) + partial.checkConstraints.map(check) + note(partial.note)
      lines.append("TablePartial \(partial.name)\(settings(partial.settings)) \(block(parts))")
    }
    for definition in schema.enums {
      let values = definition.values.map { value in
        value.name + list(value.settings.map { setting in switch setting { case .note(let note): "note: \(note.text)" } })
      }
      lines.append("Enum \(name(definition.schema, definition.name))\(definition.alias.map { " as \($0)" } ?? "") \(block(values))")
    }
    for ref in schema.relationships {
      let actions = ref.settings.map { setting in
        switch setting {
        case .onDelete(let action): "delete: \(action)"
        case .onUpdate(let action): "update: \(action)"
        }
      }
      let sides = (left: end(ref.leftEndpoint), right: end(ref.rightEndpoint))
      lines.append("Ref\(ref.name.map { " \($0)" } ?? ""): \(sides.left) \(ref.operator.rawValue) \(sides.right)\(list(actions))")
    }
    for group in schema.tableGroups {
      let colors = group.settings.map { setting in switch setting { case .color(let color): "color: \(color)" } }
      lines.append("TableGroup \(group.name)\(list(colors)) \(block(group.tables.map { name($0.schema, $0.name) } + note(group.note)))")
    }
    lines += schema.notes.map { "Note \($0.name ?? "-"): \($0.text)" }
    lines += schema.records.map(records)
    return lines
  }

  private static func block(_ parts: [String]) -> String { "{\(parts.joined(separator: "; "))}" }
  private static func list(_ parts: [String]) -> String { parts.isEmpty ? "" : " [\(parts.joined(separator: ", "))]" }
  private static func name(_ schema: String?, _ name: String) -> String { schema.map { "\($0).\(name)" } ?? name }
  private static func end(_ end: RelEndpoint) -> String { "\(name(end.schema, end.table)).(\(end.columns.joined(separator: ", ")))" }
  private static func note(_ note: NoteContent?) -> [String] { note.map { ["note: \($0.text)"] } ?? [] }
  private static func check(_ check: CheckConstraint) -> String { "`\(check.expression)`\(list(check.name.map { ["name: \($0)"] } ?? []))" }
  private static func settings(_ settings: [TableSetting]) -> String { list(settings.map { "\($0.key): \(text($0.value))" }) }

  private static func text(_ value: DbmlValue) -> String {
    switch value {
    case .string(let text): "'\(text)'"
    case .number(let number): "\(number)"
    case .boolean(let flag): "\(flag)"
    case .expression(let expression): "`\(expression)`"
    case .hexColor(let color): color
    case .identifier(let word): word
    case .null: "null"
    }
  }

  private static func records(_ block: RecordBlock) -> String {
    let rows = block.rows.map { row in
      row.values.map { value in
        switch value {
        case .string(let text): "'\(text)'"
        case .number(let number): "\(number)"
        case .boolean(let flag): "\(flag)"
        case .expression(let expression): "`\(expression)`"
        case .null: "null"
        }
      }.joined(separator: ", ")
    }
    let table = block.table.map { " \(name($0.schema, $0.name))" } ?? ""
    return "Records\(table)\(block.columns.map { "(\($0.joined(separator: ", ")))" } ?? "") \(Self.block(rows))"
  }

  private static func index(_ index: IndexDefinition) -> String {
    let columns = index.columns.map { column in
      switch column {
      case .column(let name): name
      case .expression(let expression): "`\(expression)`"
      }
    }
    let settings = index.settings.map { setting in
      switch setting {
      case .name(let name): "name: \(name)"
      case .unique: "unique"
      case .pk: "pk"
      case .type(let type): "type: \(type)"
      case .note(let note): "note: \(note.text)"
      }
    }
    return "index (\(columns.joined(separator: ", ")))\(list(settings))"
  }

  private static func column(_ column: ColumnDefinition) -> String {
    let settings = column.settings.map { setting in
      switch setting {
      case .primaryKey: "pk"
      case .notNull: "not null"
      case .null: "null"
      case .unique: "unique"
      case .increment: "increment"
      case .default(let value): "default: \(text(value))"
      case .note(let note): "note: \(note.text)"
      case .ref(let ref): "ref: \(ref.operator.rawValue) \(end(ref.endpoint))"
      case .check(let expression): "check: `\(expression)`"
      }
    }
    let arguments = column.type.args.map { "(\($0.joined(separator: ", ")))" } ?? ""
    return "\(column.name) \(name(column.type.schema, column.type.name))\(arguments)\(list(settings))"
  }

  private static func text(_ value: DefaultValue) -> String {
    switch value {
    case .string(let text): "'\(text)'"
    case .number(let number): "\(number)"
    case .boolean(let flag): "\(flag)"
    case .expression(let expression): "`\(expression)`"
    case .null: "null"
    }
  }
}
