import ParserCore

// MARK: - Schema Root

public struct DbmlSchema: Sendable, Equatable, Codable {
  public let project: ProjectDefinition?
  public let tables: [TableDefinition]
  public let enums: [EnumDefinition]
  public let relationships: [RelationshipDefinition]
  public let tableGroups: [TableGroupDefinition]
  public let tablePartials: [TablePartialDefinition]
  public let notes: [NoteContent]
  /// The `Records` blocks outside of the tables. The ones inside are in `TableDefinition.records`.
  public let records: [RecordBlock]

  public init(
    project: ProjectDefinition? = nil,
    tables: [TableDefinition] = [],
    enums: [EnumDefinition] = [],
    relationships: [RelationshipDefinition] = [],
    tableGroups: [TableGroupDefinition] = [],
    tablePartials: [TablePartialDefinition] = [],
    notes: [NoteContent] = [],
    records: [RecordBlock] = []
  ) {
    self.project = project
    self.tables = tables
    self.enums = enums
    self.relationships = relationships
    self.tableGroups = tableGroups
    self.tablePartials = tablePartials
    self.notes = notes
    self.records = records
  }
}

// MARK: - Project

public struct ProjectDefinition: Sendable, Equatable, Hashable, Codable {
  public let name: String?
  public let settings: [ProjectSetting]
  public let note: NoteContent?
  public let range: SourceRange

  public init(name: String?, settings: [ProjectSetting], note: NoteContent?, range: SourceRange) {
    self.name = name
    self.settings = settings
    self.note = note
    self.range = range
  }
}

public struct ProjectSetting: Sendable, Equatable, Hashable, Codable {
  public let key: String
  public let value: DbmlValue
  public let range: SourceRange

  public init(key: String, value: DbmlValue, range: SourceRange) {
    self.key = key
    self.value = value
    self.range = range
  }
}

// MARK: - Table

public struct TableDefinition: Sendable, Equatable, Hashable, Codable {
  public let schema: String?
  public let name: String
  public let alias: String?
  public let settings: [TableSetting]
  public let columns: [ColumnDefinition]
  public let partialInjections: [PartialInjection]
  public let indexes: [IndexDefinition]
  public let checkConstraints: [CheckConstraint]
  public let records: RecordBlock?
  public let note: NoteContent?
  public let range: SourceRange

  public init(
    schema: String? = nil,
    name: String,
    alias: String? = nil,
    settings: [TableSetting] = [],
    columns: [ColumnDefinition] = [],
    partialInjections: [PartialInjection] = [],
    indexes: [IndexDefinition] = [],
    checkConstraints: [CheckConstraint] = [],
    records: RecordBlock? = nil,
    note: NoteContent? = nil,
    range: SourceRange
  ) {
    self.schema = schema
    self.name = name
    self.alias = alias
    self.settings = settings
    self.columns = columns
    self.partialInjections = partialInjections
    self.indexes = indexes
    self.checkConstraints = checkConstraints
    self.records = records
    self.note = note
    self.range = range
  }
}

public struct TableSetting: Sendable, Equatable, Hashable, Codable {
  public let key: String
  public let value: DbmlValue
  public let range: SourceRange

  public init(key: String, value: DbmlValue, range: SourceRange) {
    self.key = key
    self.value = value
    self.range = range
  }
}

// MARK: - Column

public struct ColumnDefinition: Sendable, Equatable, Hashable, Codable {
  public let name: String
  public let type: ColumnType
  public let settings: [ColumnSetting]
  public let range: SourceRange

  public init(name: String, type: ColumnType, settings: [ColumnSetting] = [], range: SourceRange) {
    self.name = name
    self.type = type
    self.settings = settings
    self.range = range
  }
}

public struct ColumnType: Sendable, Equatable, Hashable, Codable {
  public let schema: String?
  /// The name of an array has its brackets, and then the arguments too: `text[]`, `varchar(10)[]`.
  public let name: String
  public let args: [String]?
  public let range: SourceRange

  public init(schema: String? = nil, name: String, args: [String]? = nil, range: SourceRange) {
    self.schema = schema
    self.name = name
    self.args = args
    self.range = range
  }
}

public enum ColumnSetting: Sendable, Equatable, Hashable, Codable {
  case primaryKey
  case notNull
  case null
  case unique
  case increment
  case `default`(DefaultValue)
  case note(NoteContent)
  case ref(InlineRef)
  case check(String)

  private enum CodingKeys: String, CodingKey {
    case type, value
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .primaryKey: try container.encode("primaryKey", forKey: .type)
    case .notNull: try container.encode("notNull", forKey: .type)
    case .null: try container.encode("null", forKey: .type)
    case .unique: try container.encode("unique", forKey: .type)
    case .increment: try container.encode("increment", forKey: .type)
    case .default(let v):
      try container.encode("default", forKey: .type)
      try container.encode(v, forKey: .value)
    case .note(let v):
      try container.encode("note", forKey: .type)
      try container.encode(v, forKey: .value)
    case .ref(let v):
      try container.encode("ref", forKey: .type)
      try container.encode(v, forKey: .value)
    case .check(let v):
      try container.encode("check", forKey: .type)
      try container.encode(v, forKey: .value)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "primaryKey": self = .primaryKey
    case "notNull": self = .notNull
    case "null": self = .null
    case "unique": self = .unique
    case "increment": self = .increment
    case "default": self = .default(try container.decode(DefaultValue.self, forKey: .value))
    case "note": self = .note(try container.decode(NoteContent.self, forKey: .value))
    case "ref": self = .ref(try container.decode(InlineRef.self, forKey: .value))
    case "check": self = .check(try container.decode(String.self, forKey: .value))
    default:
      throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown column setting: \(type)")
    }
  }
}

public enum DefaultValue: Sendable, Equatable, Hashable, Codable {
  case string(String)
  case number(Double)
  case boolean(Bool)
  case expression(String)
  case null
}

public struct InlineRef: Sendable, Equatable, Hashable, Codable {
  public let `operator`: RelOperator
  public let endpoint: RelEndpoint
  /// Whether the side of this column is optional, see `RelEndpoint.isOptional`.
  public let isOptional: Bool
  public let range: SourceRange

  public init(operator: RelOperator, endpoint: RelEndpoint, isOptional: Bool = false, range: SourceRange) {
    self.operator = `operator`
    self.endpoint = endpoint
    self.isOptional = isOptional
    self.range = range
  }
}

// MARK: - Index

public struct IndexDefinition: Sendable, Equatable, Hashable, Codable {
  public let columns: [IndexColumn]
  public let settings: [IndexSetting]
  public let range: SourceRange

  public init(columns: [IndexColumn], settings: [IndexSetting] = [], range: SourceRange) {
    self.columns = columns
    self.settings = settings
    self.range = range
  }
}

public enum IndexColumn: Sendable, Equatable, Hashable, Codable {
  case column(String)
  case expression(String)
}

public enum IndexSetting: Sendable, Equatable, Hashable, Codable {
  case name(String)
  case unique
  case pk
  case type(IndexType)
  case note(NoteContent)

  private enum CodingKeys: String, CodingKey {
    case type, value
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .unique: try container.encode("unique", forKey: .type)
    case .pk: try container.encode("pk", forKey: .type)
    case .name(let v):
      try container.encode("name", forKey: .type)
      try container.encode(v, forKey: .value)
    case .type(let v):
      try container.encode("indexType", forKey: .type)
      try container.encode(v, forKey: .value)
    case .note(let v):
      try container.encode("note", forKey: .type)
      try container.encode(v, forKey: .value)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "unique": self = .unique
    case "pk": self = .pk
    case "name": self = .name(try container.decode(String.self, forKey: .value))
    case "indexType": self = .type(try container.decode(IndexType.self, forKey: .value))
    case "note": self = .note(try container.decode(NoteContent.self, forKey: .value))
    default:
      throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown index setting: \(type)")
    }
  }
}

public enum IndexType: String, Sendable, Equatable, Hashable, Codable {
  case btree
  case hash
}

// MARK: - Check Constraint

public struct CheckConstraint: Sendable, Equatable, Hashable, Codable {
  public let expression: String
  public let name: String?
  public let range: SourceRange

  public init(expression: String, name: String? = nil, range: SourceRange) {
    self.expression = expression
    self.name = name
    self.range = range
  }
}

// MARK: - Relationship

public struct RelationshipDefinition: Sendable, Equatable, Hashable, Codable {
  public let name: String?
  public let form: RelationshipForm
  public let leftEndpoint: RelEndpoint
  public let rightEndpoint: RelEndpoint
  public let `operator`: RelOperator
  public let settings: [RelSetting]
  public let range: SourceRange

  public init(
    name: String?,
    form: RelationshipForm,
    leftEndpoint: RelEndpoint,
    rightEndpoint: RelEndpoint,
    operator: RelOperator,
    settings: [RelSetting] = [],
    range: SourceRange
  ) {
    self.name = name
    self.form = form
    self.leftEndpoint = leftEndpoint
    self.rightEndpoint = rightEndpoint
    self.operator = `operator`
    self.settings = settings
    self.range = range
  }
}

public struct RelEndpoint: Sendable, Equatable, Hashable, Codable {
  public let schema: String?
  /// For an inline `[ref: > id]`, the table around it. In a `TablePartial` it is the partial, which stands for each table that uses it.
  public let table: String
  public let columns: [String]
  /// Whether the operator has a `?` on this side: a row of the other side can be without a row of this one.
  public let isOptional: Bool
  public let range: SourceRange

  public init(schema: String? = nil, table: String, columns: [String], isOptional: Bool = false, range: SourceRange) {
    self.schema = schema
    self.table = table
    self.columns = columns
    self.isOptional = isOptional
    self.range = range
  }
}

public enum RelOperator: String, Sendable, Equatable, Hashable, Codable {
  case oneToMany = "<"
  case manyToOne = ">"
  case oneToOne = "-"
  case manyToMany = "<>"
}

public enum RelationshipForm: String, Sendable, Equatable, Hashable, Codable {
  case longBlock
  case shortLine
  case inline
}

public enum RelSetting: Sendable, Equatable, Hashable, Codable {
  case onDelete(ReferentialAction)
  case onUpdate(ReferentialAction)

  private enum CodingKeys: String, CodingKey {
    case type, value
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .onDelete(let v):
      try container.encode("onDelete", forKey: .type)
      try container.encode(v, forKey: .value)
    case .onUpdate(let v):
      try container.encode("onUpdate", forKey: .type)
      try container.encode(v, forKey: .value)
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "onDelete": self = .onDelete(try container.decode(ReferentialAction.self, forKey: .value))
    case "onUpdate": self = .onUpdate(try container.decode(ReferentialAction.self, forKey: .value))
    default:
      throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown ref setting: \(type)")
    }
  }
}

public enum ReferentialAction: String, Sendable, Equatable, Hashable, Codable {
  case cascade
  case restrict
  case noAction
  case setNull
  case setDefault
}

// MARK: - Enum

public struct EnumDefinition: Sendable, Equatable, Hashable, Codable {
  public let schema: String?
  public let name: String
  public let alias: String?
  public let values: [EnumValue]
  public let range: SourceRange

  public init(schema: String? = nil, name: String, alias: String? = nil, values: [EnumValue] = [], range: SourceRange) {
    self.schema = schema
    self.name = name
    self.alias = alias
    self.values = values
    self.range = range
  }
}

public struct EnumValue: Sendable, Equatable, Hashable, Codable {
  public let name: String
  public let settings: [EnumValueSetting]
  public let range: SourceRange

  public init(name: String, settings: [EnumValueSetting] = [], range: SourceRange) {
    self.name = name
    self.settings = settings
    self.range = range
  }
}

public enum EnumValueSetting: Sendable, Equatable, Hashable, Codable {
  case note(NoteContent)
}

// MARK: - Table Group

public struct TableGroupDefinition: Sendable, Equatable, Hashable, Codable {
  public let name: String
  public let settings: [TableGroupSetting]
  public let tables: [TableReference]
  public let note: NoteContent?
  public let range: SourceRange

  public init(
    name: String,
    settings: [TableGroupSetting] = [],
    tables: [TableReference] = [],
    note: NoteContent? = nil,
    range: SourceRange
  ) {
    self.name = name
    self.settings = settings
    self.tables = tables
    self.note = note
    self.range = range
  }
}

public enum TableGroupSetting: Sendable, Equatable, Hashable, Codable {
  case color(String)
}

public struct TableReference: Sendable, Equatable, Hashable, Codable {
  public let schema: String?
  public let name: String
  public let range: SourceRange

  public init(schema: String? = nil, name: String, range: SourceRange) {
    self.schema = schema
    self.name = name
    self.range = range
  }
}

// MARK: - TablePartial

public struct TablePartialDefinition: Sendable, Equatable, Hashable, Codable {
  public let name: String
  public let settings: [TableSetting]
  public let columns: [ColumnDefinition]
  public let indexes: [IndexDefinition]
  public let checkConstraints: [CheckConstraint]
  public let note: NoteContent?
  public let range: SourceRange

  public init(
    name: String,
    settings: [TableSetting] = [],
    columns: [ColumnDefinition] = [],
    indexes: [IndexDefinition] = [],
    checkConstraints: [CheckConstraint] = [],
    note: NoteContent? = nil,
    range: SourceRange
  ) {
    self.name = name
    self.settings = settings
    self.columns = columns
    self.indexes = indexes
    self.checkConstraints = checkConstraints
    self.note = note
    self.range = range
  }
}

public struct PartialInjection: Sendable, Equatable, Hashable, Codable {
  public let partialName: String
  public let range: SourceRange

  public init(partialName: String, range: SourceRange) {
    self.partialName = partialName
    self.range = range
  }
}

// MARK: - Notes

public struct NoteContent: Sendable, Equatable, Hashable, Codable {
  /// The name of a note that stands alone: `Note reminder { 'text' }`.
  public let name: String?
  public let text: String
  public let style: NoteStyle
  public let range: SourceRange

  public init(name: String? = nil, text: String, style: NoteStyle, range: SourceRange) {
    self.name = name
    self.text = text
    self.style = style
    self.range = range
  }
}

public enum NoteStyle: String, Sendable, Equatable, Hashable, Codable {
  case inlineSetting
  case standaloneShort
  case standaloneBlock
  case multiLine
}

// MARK: - Records

public struct RecordBlock: Sendable, Equatable, Hashable, Codable {
  /// The table of a block that stands alone: `Records users(id, name) { … }`.
  public let table: TableReference?
  /// The columns of the values, if the block names them.
  public let columns: [String]?
  public let rows: [RecordRow]
  public let range: SourceRange

  public init(table: TableReference? = nil, columns: [String]? = nil, rows: [RecordRow], range: SourceRange) {
    self.table = table
    self.columns = columns
    self.rows = rows
    self.range = range
  }
}

public struct RecordRow: Sendable, Equatable, Hashable, Codable {
  public let values: [RecordValue]
  public let range: SourceRange

  public init(values: [RecordValue], range: SourceRange) {
    self.values = values
    self.range = range
  }
}

public enum RecordValue: Sendable, Equatable, Hashable, Codable {
  case string(String)
  case number(Double)
  case boolean(Bool)
  case null
  case expression(String)
}

// MARK: - Value Type

public enum DbmlValue: Sendable, Equatable, Hashable, Codable {
  case string(String)
  case number(Double)
  case boolean(Bool)
  case null
  case expression(String)
  case hexColor(String)
  case identifier(String)
}
