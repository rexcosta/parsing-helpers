import DbmlParser
import ParserCore

/// What the names in a schema mean: its tables with the columns of their partials, and the relationships between them.
///
/// The parser only reads the text. It leaves partials, aliases and the names in relationships as they are.
struct ResolvedSchema {

  struct Table {
    let name: SchemaName
    /// The columns of the table and of its partials, in the order of the text.
    let columns: [ColumnDefinition]
    /// The indexes of the table and of its partials.
    let indexes: [IndexDefinition]
  }

  struct Group {
    let name: String
    /// The IDs of its tables. A table is only in the first group that names it.
    var tables: [String]
  }

  struct Relationship {
    /// Its place in `DbmlSchema.relationships`. The ones from partials come behind all others.
    let number: Int
    var name: String?
    /// The end with the key. The foreign key is at the other end.
    let source: End
    let target: End
  }

  struct End: Hashable {
    /// The ID of the table.
    let table: String
    let columns: [String]
    /// Whether a row at the other end can have several rows here.
    let isMany: Bool
    /// Whether a row at the other end can be without a row here.
    let isOptional: Bool
  }

  private(set) var tables: [Table] = []
  private(set) var enums: [(name: SchemaName, values: [EnumValue])] = []
  private(set) var groups: [Group] = []
  private(set) var relationships: [Relationship] = []
  /// What the parser reported, and then what is about tables that do not exist.
  private(set) var diagnostics: DiagnosticCollection

  private var tableIDs: Set<String> = []
  /// The IDs of the tables by their aliases.
  private var aliases: [String: String] = [:]
  /// The places in `relationships` by the two ends.
  private var places: [Set<End>: [Int]] = [:]

  /// Of several definitions with the same name, the first one counts. The parser has reported the others, and partials that do
  /// not exist.
  init(_ schema: DbmlSchema, diagnostics: DiagnosticCollection) {
    self.diagnostics = diagnostics

    let partials = Dictionary(schema.tablePartials.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    var ofPartials: [RelationshipDefinition] = []
    var doubles: [SourceRange] = []
    for definition in schema.tables {
      let name = SchemaName(definition.schema, definition.name)
      guard tableIDs.insert(name.id).inserted else {
        doubles.append(definition.range)
        continue
      }
      let columns = definition.allColumns(partials)
      let indexes = definition.indexes + definition.partialInjections.flatMap { partials[$0.partialName]?.indexes ?? [] }
      tables.append(Table(name: name, columns: columns, indexes: indexes))
      if let alias = definition.alias, aliases[alias] == nil { aliases[alias] = name.id }
      for injection in definition.partialInjections {
        guard let partial = partials[injection.partialName] else { continue }
        ofPartials += columns.filter { partial.range.contains($0.range.start) }.flatMap { $0.relationships(of: definition, from: partial) }
      }
    }

    // The columns of a table that is not drawn have no relationships either.
    for (number, definition) in (schema.relationships + ofPartials).enumerated()
    where !doubles.contains(where: { $0.contains(definition.range.start) }) {
      add(definition, number: number)
    }
    add(schema.enums)
    add(schema.tableGroups)
  }

  private mutating func add(_ definition: RelationshipDefinition, number: Int) {
    let left = definition.leftEndpoint, right = definition.rightEndpoint, sign = definition.operator
    let isInline = definition.form == .inline
    // The column with a `ref` is in the table with this name, also if another one has it as its alias.
    let leftTable = isInline ? SchemaName(left.schema, left.table).id : table(of: left), rightTable = table(of: right)
    guard let leftTable, let rightTable else { return }

    let isLeftMany = sign == .manyToOne || sign == .manyToMany, isRightMany = sign == .oneToMany || sign == .manyToMany
    var source = End(table: leftTable, columns: left.columns, isMany: isLeftMany, isOptional: left.isOptional)
    var target = End(table: rightTable, columns: right.columns, isMany: isRightMany, isOptional: right.isOptional)
    // Between two single rows, the foreign key is the column with the `ref`, or else the one behind the sign.
    if sign == .manyToOne || (sign == .oneToOne && isInline) { swap(&source, &target) }

    // Many texts have a relationship twice: at its column, and once more on its own.
    let ends: Set = [source, target], name = definition.name
    if let place = places[ends]?.first(where: { relationships[$0].name == nil || name == nil || relationships[$0].name == name }) {
      relationships[place].name = relationships[place].name ?? name
    } else {
      places[ends, default: []].append(relationships.count)
      relationships.append(Relationship(number: number, name: name, source: source, target: target))
    }
  }

  private mutating func add(_ definitions: [EnumDefinition]) {
    var ids: Set<String> = []
    for definition in definitions {
      let name = SchemaName(definition.schema, definition.name)
      if ids.insert(name.id).inserted { enums.append((name, definition.values)) }
    }
  }

  private mutating func add(_ definitions: [TableGroupDefinition]) {
    var taken: Set<String> = []
    for definition in definitions {
      let members = definition.tables.compactMap { table($0.schema, $0.name, at: $0.range) }.filter { taken.insert($0).inserted }
      if let same = groups.firstIndex(where: { $0.name == definition.name }) {
        groups[same].tables += members
      } else {
        groups.append(Group(name: definition.name, tables: members))
      }
    }
  }

  // MARK: - Names

  private mutating func table(of end: RelEndpoint) -> String? {
    table(end.schema, end.table, at: end.range, else: ", so this relationship is not drawn")
  }

  /// The ID of the table that a name in the text means. An alias counts more than a name, as in the tools of DBML.
  private mutating func table(_ schema: String?, _ name: String, at range: SourceRange, else consequence: String = "") -> String? {
    if schema == nil, let table = aliases[name] { return table }
    let name = SchemaName(schema, name)
    if tableIDs.contains(name.id) { return name.id }
    // Several tables can have the same place in the text from a partial. One message is enough for it.
    let code = DbmlRendererDiagnosticCode.undefinedTable.rawValue
    if !diagnostics.contains(where: { $0.range == range && $0.code == code }) {
      diagnostics.append(.warning("Table '\(name.title)' does not exist\(consequence)", at: range, code: code))
    }
    return nil
  }
}

private extension TableDefinition {
  /// The columns of the table and of its partials, each where the text puts it in. If several have the same name, the one
  /// of the table counts, or else the one of the last partial. The DBML documentation says so.
  func allColumns(_ partials: [String: TablePartialDefinition]) -> [ColumnDefinition] {
    var names = Set(columns.map(\.name)), parts = columns.map { (place: $0.range.start, columns: [$0]) }
    for injection in partialInjections.reversed() {
      let new = partials[injection.partialName]?.columns.filter { !names.contains($0.name) } ?? []
      names.formUnion(new.map(\.name))
      parts.append((injection.range.start, new))
    }
    return parts.sorted { $0.place < $1.place }.flatMap(\.columns)
  }
}

private extension ColumnDefinition {
  /// The relationships of a column that comes from a partial. The parser gives only those of the columns in a table.
  /// The name of the partial stands for the table that uses it.
  func relationships(of table: TableDefinition, from partial: TablePartialDefinition) -> [RelationshipDefinition] {
    settings.compactMap { setting in
      guard case .ref(let ref) = setting else { return nil }
      func end(_ columns: [String], isOptional: Bool, _ range: SourceRange) -> RelEndpoint {
        RelEndpoint(schema: table.schema, table: table.name, columns: columns, isOptional: isOptional, range: range)
      }
      let other = ref.endpoint, isOwn = other.schema == nil && other.table == partial.name
      return RelationshipDefinition(
        name: nil, form: .inline, leftEndpoint: end([name], isOptional: ref.isOptional, range),
        rightEndpoint: isOwn ? end(other.columns, isOptional: other.isOptional, other.range) : other, operator: ref.operator, range: ref.range
      )
    }
  }
}
