import ParserCore

// MARK: - CREATE TABLE

/// Reads what stands behind `CREATE TABLE`, which began at `first`.
func parseCreateTable(_ state: inout SqlParserState, _ first: Int, isTemporary: Bool) -> SqlStatement? {
  let isOptional = state.skipIfNotExists()
  guard let name = state.readName("a table name") else { return nil }
  let isLate = state.skipLateIfNotExists()
  let hasColumns = state.kind(at: 1) == .leftParen && (state.isTypedColumn(at: 2) || state.dialect == .sqlite && state.isName)
  if hasColumns { state.skipUnexpected() } // `CREATE TABLE my table (a INT)`
  var node = CreateTableNode(ifNotExists: isOptional || isLate, name: name, columns: [], range: state.range(from: first))
  node.isTemporary = isTemporary
  let start = state.position
  if state.currentKind == .leftParen && !isQuery(state) || state.isTypedColumn() { parseTableParts(&state, into: &node) }
  if isQuery(state) || !state.word.isEmpty { parseTableOptions(&state, into: &node) }
  if state.position == start { state.reportMissing("'('") }
  node.range = state.range(from: first)
  return .createTable(node)
}

/// Whether a query for the rows of a new table stands here. Only MySQL needs no `AS` before it.
private func isQuery(_ state: SqlParserState) -> Bool { state.dialect == .mysql && state.isNestedQuery() }

/// Reads `(a INT, b TEXT, PRIMARY KEY (a))`.
private func parseTableParts(_ state: inout SqlParserState, into node: inout CreateTableNode) {
  let group = state.openGroup()
  var isConstraint: Bool
  repeat {
    if state.currentKind == .rightParen { break } // behind a last comma
    isConstraint = state.isTableConstraint
    if state.dialect != .sqlite && state.skipWord("LIKE") {
      if let table = state.readName("a table name") { node.likeTables.append(table) }
      while state.skipWord("INCLUDING") || state.skipWord("EXCLUDING") { state.advance() }
    } else if isConstraint {
      if let constraint = parseTableConstraint(&state) { node.constraints.append(constraint) }
    } else if let column = parseColumnDefinition(&state) {
      node.columns.append(column)
    }
  } while state.skipToNextPart(needsComma: !isConstraint || state.dialect != .sqlite)
  state.closeGroup(group)
}

/// Reads what follows the columns. Only a query and `LIKE` are in the tree, and not `ENGINE=InnoDB` or `TABLESPACE a`.
private func parseTableOptions(_ state: inout SqlParserState, into node: inout CreateTableNode) {
  while true {
    if ["STORE", "RETURN"].contains(state.word) && state.isWord("AS", at: 1) { // Oracle: `LOB (a) STORE AS SECUREFILE`
      state.advance(by: 2)
    } else if state.skipWord("AS") || isQuery(state) {
      guard state.isNestedQuery() else { return state.reportMissing("a query") }
      node.query = parseQuery(&state)
    } else if state.skipWord("INHERITS") {
      node.likeTables += state.readColumnNames { $0.readName("a table name") }
    } else if state.skipWord("LIKE") || state.isWord("PARTITION") && state.isWord("OF", at: 1) {
      _ = state.skipWord("PARTITION") && state.skipWord("OF")
      if let table = state.readName("a table name") { node.likeTables.append(table) }
    } else if !state.skipOption() {
      return
    }
  }
}

// MARK: - Columns

/// Reads `a INT NOT NULL`, or a change of a column such as `a TYPE INT` or `a SET DEFAULT 1`.
func parseColumnDefinition(_ state: inout SqlParserState, isChange: Bool = false) -> SqlColumnDefinition? {
  let first = state.position
  guard let name = state.readColumnName() else { return nil }
  if isChange {
    _ = state.skipWord("SET") || state.skipWord("ADD")
    if state.isWord("TYPE", at: 1) { _ = state.skipWord("DATA") }
    if state.isName(at: 1) { _ = state.skipWord("TYPE") }
  }
  let type = parseDataType(&state)
  var constraints: [ColumnConstraint] = []
  while !state.isKeyWithColumns && (state.skipSetting() || parseColumnConstraint(&state, into: &constraints)) {}
  return SqlColumnDefinition(name: name, dataType: type, constraints: constraints, range: state.range(from: first))
}

/// False if there is no constraint.
private func parseColumnConstraint(_ state: inout SqlParserState, into constraints: inout [ColumnConstraint]) -> Bool {
  let word = state.word
  guard constraintWords.contains(word) || otherConstraintWords.contains(word) else { return false }
  if word != "REFERENCES" { state.advance() }
  switch word {
  case "CONSTRAINT":
    if !(state.isWord("CHECK") && state.kind(at: 1) == .leftParen) { _ = state.readConstraintName() } // MySQL needs no name.
  case "PRIMARY", "KEY": // In MySQL, `KEY` is enough.
    if word == "PRIMARY" { state.expectWord("KEY") }
    constraints.append(.primaryKey)
  case "NOT":
    let isMissing = !state.isWord("NULL")
    state.expectWord("NULL")
    if !isMissing { constraints.append(.notNull) }
  case "UNIQUE":
    _ = state.skipWord("KEY")
    constraints.append(.unique)
  case "DEFAULT":
    if state.skipWord("ON") { state.expectWord("NULL") } // Oracle
    let value = parseValue(&state)
    guard case .binary(let text, "COLLATE", .identifier(let name, _), _) = value else {
      constraints.append(.defaultValue(value))
      break
    }
    constraints += [.defaultValue(text), .collate(name)] // `COLLATE` belongs to the column here.
  case "COLLATE": constraints.append(.collate(state.readName() ?? ""))
  case "COMMENT":
    if case .stringLiteral(let text) = state.currentKind {
      constraints.append(.comment(text))
      state.advance()
    } else { state.reportMissing("a text") }
  case "AUTO_INCREMENT", "AUTOINCREMENT": constraints.append(.autoIncrement)
  case "IDENTITY":
    if state.currentKind == .leftParen { state.skipPart() }
    while sequenceWords.contains(state.word) { // `START WITH 1`: Oracle's exports have no parentheses.
      state.advance()
      _ = state.skip(.minus)
      if case .integerLiteral = state.currentKind { state.advance() }
    }
    constraints.append(.autoIncrement)
  case "GENERATED": // `AS` follows in the next round.
    if state.skipWord("BY") { state.expectWord("DEFAULT") } else if !state.isWord("AS") { state.expectWord("ALWAYS") }
    if state.skipWord("ON") { state.expectWord("NULL") }
    if !state.isWord("AS") { state.reportMissing("'AS'") }
  case "AS":
    if state.isWord("IDENTITY") { break } // the same
    if state.isName && ["START", "END"].contains(state.word(at: 1)) { state.advance(by: 2) } else { // `ROW START` is of SQL Server.
      constraints.append(.generated(state.isTransact ? parseComputedValue(&state) : parseCondition(&state)))
    }
  case "FOREIGN": state.expectWord("KEY") // `REFERENCES` follows.
  case "REFERENCES":
    let reference = parseReference(&state)
    constraints.append(.references(reference.table, reference.columns.first, onDelete: reference.onDelete, onUpdate: reference.onUpdate))
  case "CHECK": constraints.append(.check(parseCondition(&state)))
  default: break
  }
  return true
}

/// The words that a constraint of a column can begin with. In SQLite, any other word belongs to the type.
private let constraintWords: Set = [
  "CONSTRAINT", "PRIMARY", "NOT", "NULL", "UNIQUE", "DEFAULT", "COLLATE", "GENERATED", "AS", "REFERENCES", "CHECK",
]

/// Those that SQLite does not have, or only behind another one.
private let otherConstraintWords: Set = ["KEY", "COMMENT", "AUTO_INCREMENT", "AUTOINCREMENT", "IDENTITY", "FOREIGN"]

/// The words of the options of a sequence.
private let sequenceWords: Set = [
  "START", "WITH", "INCREMENT", "BY", "MINVALUE", "MAXVALUE", "NOMINVALUE", "NOMAXVALUE", "CACHE", "NOCACHE", "CYCLE", "NOCYCLE",
  "ORDER", "NOORDER", "KEEP", "NOKEEP", "SCALE", "NOSCALE", "EXTEND", "NOEXTEND",
]

/// Reads an expression in parentheses.
private func parseCondition(_ state: inout SqlParserState) -> SqlExpression {
  let group = state.openGroup(), condition = parseExpression(&state)
  state.closeGroup(group)
  return condition
}

/// Reads the value of a column in SQL Server, which needs no parentheses: `AS (a + b) / 2`. Those around all of it are not in the tree.
private func parseComputedValue(_ state: inout SqlParserState) -> SqlExpression {
  let value = parseValue(&state)
  if case .parenthesized(let content, _) = value { return content }
  return value
}

private struct Reference {
  var table = "", columns: [String] = [], onDelete: SqlReferenceAction?, onUpdate: SqlReferenceAction?
}

/// Reads `REFERENCES a (b) ON DELETE CASCADE`.
private func parseReference(_ state: inout SqlParserState) -> Reference {
  state.expectWord("REFERENCES")
  var reference = Reference(table: state.readName("a table name") ?? "")
  if state.currentKind == .leftParen { reference.columns = state.readColumnNames() }
  while true {
    switch (state.word, state.word(at: 1)) {
    case ("ON", "UPDATE"):
      state.advance(by: 2)
      reference.onUpdate = readAction(&state)
    case ("ON", _):
      state.advance()
      state.expectWord("DELETE")
      reference.onDelete = readAction(&state)
    case ("MATCH", _): state.advance(by: 2)
    default: return reference
    }
  }
}

/// Reads what stands behind `ON DELETE`.
private func readAction(_ state: inout SqlParserState) -> SqlReferenceAction? {
  let hasTwoWords = state.isWord("SET") || state.isWord("NO")
  guard let action = SqlReferenceAction(rawValue: hasTwoWords ? "\(state.word) \(state.word(at: 1))" : state.word) else {
    state.reportMissing("an action")
    return nil
  }
  state.advance(by: hasTwoWords ? 2 : 1)
  if state.currentKind == .leftParen { state.skipGroup() } // PostgreSQL: only these columns
  return action
}

// MARK: - Constraints and keys of a table

/// Reads a constraint or a key with its name. Only the name of an index is in the tree. Nil if it is missing, which is reported.
func parseTableConstraint(_ state: inout SqlParserState) -> TableConstraint? {
  if state.skipWord("CONSTRAINT") && !state.isTableConstraint { _ = state.readConstraintName() } // MySQL needs no name.
  let first = state.position, constraint: TableConstraint
  switch state.word {
  case "PRIMARY":
    state.advance()
    state.expectWord("KEY")
    constraint = .primaryKey(parseKey(&state).columns)
  case "UNIQUE":
    state.advance()
    _ = state.skipWord("KEY") || state.skipWord("INDEX")
    constraint = .unique(parseKey(&state).columns)
  case "FOREIGN":
    state.advance()
    state.expectWord("KEY")
    let columns = parseKey(&state).columns, reference = parseReference(&state)
    constraint = .foreignKey(columns, reference.table, reference.columns, onDelete: reference.onDelete, onUpdate: reference.onUpdate)
  case "CHECK":
    state.advance()
    constraint = .check(parseCondition(&state))
  case "KEY", "INDEX", "FULLTEXT", "SPATIAL":
    state.advance()
    _ = state.skipWord("KEY") || state.skipWord("INDEX")
    let key = parseKey(&state)
    constraint = .index(key.name, key.columns)
  case "DEFAULT":
    state.advance()
    let value = parseValue(&state)
    state.expectWord("FOR")
    constraint = .defaultValue(value, state.readColumnName() ?? "")
  case "NOT" where state.isWord("NULL", at: 1): // PostgreSQL: `NOT NULL a NO INHERIT`
    state.advance(by: 2)
    _ = state.readColumnName()
    fallthrough
  case "EXCLUDE", "PERIOD", "SUPPLEMENTAL":
    while state.currentKind != .comma && state.skipOption() {}
    return .other(state.text(from: first))
  default:
    state.reportMissing("a constraint")
    while state.currentKind != .comma && state.skipOption() {}
    return nil
  }
  while state.skipSetting() || state.skipWord("COMMENT") && state.skipOption() {}
  return constraint
}

/// Reads the name of a key, if it has one, and its columns: `a USING BTREE (b, c)`.
private func parseKey(_ state: inout SqlParserState) -> (name: String?, columns: [String]) {
  if state.isWord("USING") && state.isWord("INDEX", at: 1) { return (nil, []) } // PostgreSQL makes the key from an index.
  state.skipKeyWords()
  let name = state.isName ? state.readColumnName() : nil
  state.skipKeyWords()
  return (name, parseKeyParts(&state).names)
}

/// Reads the columns of a key or an index: `(a DESC, b(10), lower(c))`.
///
/// - Parameter hasClasses: Whether a second name can follow a column. This is the operator class in an index of PostgreSQL.
/// - Returns: What stands there, and the name of each column. What is no column has its text in the place of a name.
func parseKeyParts(_ state: inout SqlParserState, hasClasses: Bool = false) -> (parts: [OrderByItem], names: [String]) {
  let group = state.openGroup()
  var parts: [OrderByItem] = [], names: [String] = []
  repeat {
    let first = state.position
    guard let expression = parseKeyPart(&state) else { continue }
    switch expression {
    case .identifier(let name, _), .binary(.identifier(let name, _), "COLLATE", _, _): names.append(name)
    default: names.append(state.text(from: first))
    }
    if hasClasses && state.isName && !["ASC", "DESC", "NULLS"].contains(state.word) {
      _ = state.readName()
      if state.currentKind == .leftParen { state.skipGroup() }
    }
    parts.append(parseOrder(&state, of: expression))
    _ = state.skipWord("AUTOINCREMENT") // SQLite
  } while state.skip(.comma)
  state.closeGroup(group)
  return (parts, names)
}

/// Nil if there is none, which is reported.
private func parseKeyPart(_ state: inout SqlParserState) -> SqlExpression? {
  let hasLength = state.kind(at: 1) == .leftParen && state.groupLength(at: 1) == 3 && state.isInteger(at: 2) // `a(10)`: the first characters
  let isColumn = hasLength || [.comma, .rightParen].contains(state.kind(at: 1)) || ["ASC", "DESC"].contains(state.word(at: 1))
  if state.currentKind == .leftParen || !isColumn && (state.isName || state.isOperand(at: 0)) { return parseExpression(&state) }
  let range = state.currentToken.range
  guard let name = state.readColumnName() else { return nil }
  if hasLength { state.skipGroup() }
  return .identifier(name, range)
}

/// What a column, a constraint or a key can have that is not in the tree, with the number of words, values or groups behind each.
private let settings: [String: Int] = [
  "ASC": 0, "DESC": 0, "NULL": 0, "NULLS": 2, "CLUSTERED": 0, "NONCLUSTERED": 0, "DEFERRABLE": 0, "INITIALLY": 1, "MATCH": 1,
  "NO": 1, "ENFORCED": 0, "ENABLE": 0, "DISABLE": 0, "VALIDATE": 0, "NOVALIDATE": 0, "RELY": 0, "NORELY": 0, "INCLUDE": 1,
  "KEY_BLOCK_SIZE": 1, "STORED": 0, "VIRTUAL": 0, "PERSISTED": 0, "VISIBLE": 0, "INVISIBLE": 0, "HIDDEN": 0, "SPARSE": 0,
  "ROWGUIDCOL": 0, "FILESTREAM": 0, "MASKED": 0,
  "CHARACTER": 2, "CHARSET": 1, "COLUMN_FORMAT": 1, "STORAGE": 1, "COMPRESSION": 1, "SRID": 1, "FIRST": 0, "AFTER": 1, "ENCRYPTED": 0,
  "COLUMN_SET": 2,
]

extension SqlParserState {
  /// Whether a key or a constraint of the table begins here. A column can have such a name too: `key TEXT`.
  var isTableConstraint: Bool {
    switch (word, word(at: 1)) {
    case ("CONSTRAINT", _), ("UNIQUE", _), ("PRIMARY", "KEY"), ("FOREIGN", "KEY"), ("NOT", "NULL"),
      ("EXCLUDE", "USING"), ("PERIOD", "FOR"), ("SUPPLEMENTAL", "LOG"): return true
    case ("PRIMARY", _), ("FOREIGN", _): return kind(at: 2) == .leftParen && isName(at: 3) // One of the two words has a mistake.
    case ("CHECK", _): return kind(at: 1) == .leftParen
    case ("FULLTEXT", "KEY"), ("FULLTEXT", "INDEX"), ("SPATIAL", "KEY"), ("SPATIAL", "INDEX"): return true
    case ("KEY", _), ("FULLTEXT", _), ("SPATIAL", _): return (dialect == .mysql || dialect == .ansi) && isKey(at: 1)
    case ("INDEX", _): return [.mysql, .ansi, .sqlServer].contains(dialect) && isKey(at: 1)
    case (_, "KEY"): return isName && !beginsStatement() && kind(at: 2) == .leftParen && isName(at: 3)
    default: return false
    }
  }

  /// Whether the columns of a key stand there, or its name and then the columns. `key VARCHAR(10)` is a column.
  private func isKey(at offset: Int) -> Bool {
    let next = kind(at: offset) == .leftParen ? offset : offset + 1
    if ["USING", "UNIQUE", "CLUSTERED", "NONCLUSTERED"].contains(word(at: next)) { return true }
    return kind(at: next) == .leftParen && (isName(at: next + 1) || kind(at: next + 1) == .leftParen)
  }

  /// Whether `PRIMARY KEY (a)` or the like stands here, which belongs to the table. The key of a column has no list.
  fileprivate var isKeyWithColumns: Bool {
    var offset = isWord("CONSTRAINT") ? 2 : 0
    switch word(at: offset) {
    case "PRIMARY", "FOREIGN": offset += 2
    case "UNIQUE": offset += isWord("KEY", at: offset + 1) ? 2 : 1
    default: return false
    }
    if ["CLUSTERED", "NONCLUSTERED"].contains(word(at: offset)) { offset += 1 }
    return kind(at: offset) == .leftParen
  }

  /// Leaves out what can stand before the columns of a key: `CLUSTERED`, `USING BTREE`, `NULLS NOT DISTINCT`.
  fileprivate mutating func skipKeyWords() {
    while true {
      switch word {
      case "CLUSTERED", "NONCLUSTERED", "UNIQUE": advance()
      case "USING": advance(by: 2)
      case "NULLS": advance(by: 3)
      default: return
      }
    }
  }

  /// Leaves out one setting that is not in the tree: `ENABLE`, `STORAGE DISK`, `WITH (…)`. False if there is none.
  fileprivate mutating func skipSetting() -> Bool {
    var count: Int
    switch (word, word(at: 1)) {
    case ("ON", "UPDATE"): // MySQL: the value that a change of the row gives
      advance(by: 2)
      _ = parseValue(&self)
      return true
    case ("ON", "CONFLICT"), ("NOT", "FOR"), ("WITH", "PARSER"): count = 3
    case ("ON", _), ("NOT", "DEFERRABLE"), ("NOT", "ENFORCED"), ("NOT", "VALID"), ("WITH", "VALUES"): count = 2
    case ("WITH", _):
      guard kind(at: 1) == .leftParen else { return false }
      count = 2
    case ("USING", "INDEX"): // Oracle: how the index of the key is stored
      while currentKind != .comma && skipOption() {}
      return true
    case ("USING", _), ("WHERE", _): // The kind of index, or in PostgreSQL how to make the new values from the old ones
      advance()
      _ = parseExpression(&self)
      return true
    default:
      guard let others = settings[word] else { return false }
      count = 1 + others + (kind(at: 1) == .equals ? 1 : 0)
    }
    while count > 0 && currentKind != .comma && currentKind != .rightParen && !isAtStatementEnd {
      advance(by: max(groupLength(at: 0), 1))
      count -= 1
    }
    return true
  }

  /// Leaves out one word, value, sign or group of the options that a statement can have. False if none of them stands here.
  mutating func skipOption() -> Bool {
    if isWord("WITH") && kind(at: 1) == .leftParen { advance() }
    switch currentKind {
    case .rightParen, .rightBracket, .unknown: return false
    case .lessThan, .greaterThan, .lessOrEqual, .greaterOrEqual, .notEquals: return false // A condition whose `WHERE` has a mistake
    default:
      if isAtStatementEnd || beginsStatement() { return false }
      skipPart()
      return true
    }
  }

  /// Goes on to the next column or constraint, behind a comma. What does not fit before it is left out, with an error.
  ///
  /// - Parameter needsComma: Whether a missing comma is an error. SQLite needs none between constraints.
  /// - Returns: False if there is no other one.
  fileprivate mutating func skipToNextPart(needsComma: Bool) -> Bool {
    if skip(.comma) { return true }
    guard !isAtStatementEnd && currentKind != .rightParen else { return false }
    if isTableConstraint || isFirstInLine() && isName || isPlainColumn {
      if needsComma { reportMissing("','") }
      return true
    }
    if isNextStatement { return false } // The `)` is missing.
    reportUnexpected()
    while !isAtStatementEnd && currentKind != .comma && currentKind != .rightParen { advance(by: max(groupLength(at: 0), 1)) }
    return skip(.comma)
  }
}

// MARK: - Types

/// Reads the type of a column. One without a type has an unknown one with an empty name.
private func parseDataType(_ state: inout SqlParserState) -> DataType {
  let length = state.columnTypeLength
  return length == 0 ? .unknown(name: "") : DataType(state.readType(length: length))
}

private extension SqlParserState {
  /// Whether a column stands there, and no option such as `TABLESPACE a`. Where a table begins, its `(` is missing then.
  func isTypedColumn(at offset: Int = 0) -> Bool {
    guard isName(at: offset) else { return false }
    var next = self
    next.advance(by: offset + 1)
    let length = next.columnTypeLength
    guard length > 0 else { return false }
    return [.comma, .rightParen].contains(next.kind(at: length))
      || ["NOT", "PRIMARY", "UNIQUE", "DEFAULT"].contains(next.word(at: length))
  }

  /// The same for a column whose type the tree has a case for.
  var isPlainColumn: Bool {
    guard isTypedColumn() else { return false }
    var next = self
    next.advance()
    if case .unknown = parseDataType(&next) { return false }
    return true
  }

  /// How many tokens the type has that begins here. 0 if there is none.
  var columnTypeLength: Int {
    var length = 0
    if dialect == .sqlite {
      while isName(at: length) && !constraintWords.contains(word(at: length)) && !isWord("FOREIGN", at: length) { length += 1 }
      let hasLength = length > 0 && isOperand(at: length + 1) && !isName(at: length + 1)
      return hasLength ? length + groupLength(at: length) : length
    }
    guard isName && !constraintWords.contains(word) else { return 0 }
    length = typeLength
    while ["UNSIGNED", "SIGNED", "ZEROFILL", "ARRAY"].contains(word(at: length)) { length += 1 }
    return length + groupLength(at: length) // `ARRAY[4]`
  }
}

private extension DataType {
  /// - Parameter text: A type as `readType` gives it: `DECIMAL(10,2)`.
  init(_ text: String) {
    let withoutZone = text.hasSuffix(" WITHOUT TIME ZONE") ? String(text.dropLast(" WITHOUT TIME ZONE".count)) : text
    let parts = withoutZone.split(separator: "(", maxSplits: 1)
    let numbers = parts.count < 2 ? [] : parts[1].dropLast().split(separator: ",").map { Int($0) }
    guard !numbers.contains(nil), parts.count < 2 || parts[1].hasSuffix(")") else {
      self = .unknown(name: text)
      return
    }
    let length = numbers.first ?? nil, scale = numbers.count > 1 ? numbers[1] : nil
    self = switch parts.first ?? "" { // SQLite allows `""`.
    case "INT": .int
    case "INTEGER": .integer
    case "BIGINT": .bigint
    case "SMALLINT": .smallint
    case "TINYINT": .tinyint
    case "DECIMAL": .decimal(precision: length, scale: scale)
    case "NUMERIC": .numeric(precision: length, scale: scale)
    case "FLOAT": .float(precision: length)
    case "DOUBLE", "DOUBLE PRECISION": .double
    case "REAL": .real
    case "CHAR", "CHARACTER": .char(length: length)
    case "VARCHAR", "CHAR VARYING", "CHARACTER VARYING": .varchar(length: length)
    case "TEXT": .text
    case "NCHAR", "NATIONAL CHAR", "NATIONAL CHARACTER": .nchar(length: length)
    case "NVARCHAR", "NCHAR VARYING", "NATIONAL VARCHAR", "NATIONAL CHAR VARYING", "NATIONAL CHARACTER VARYING": .nvarchar(length: length)
    case "CLOB": .clob
    case "DATE": .date
    case "TIME": .time
    case "TIMESTAMP": .timestamp
    case "DATETIME": .datetime
    case "INTERVAL": .interval
    case "BLOB": .blob
    case "BINARY": .binary(length: length)
    case "VARBINARY", "BINARY VARYING": .varbinary(length: length)
    case "BYTEA": .bytea
    case "BOOLEAN", "BOOL": .boolean
    case "JSON": .json
    case "JSONB": .jsonb
    case "SERIAL": .serial
    case "BIGSERIAL": .bigserial
    case "UUID": .uuid
    case "ROWID": .rowid
    default: .unknown(name: text)
    }
  }
}
