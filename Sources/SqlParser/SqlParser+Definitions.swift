import ParserCore

// MARK: - CREATE

func parseCreateStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  if state.skipWord("OR") { state.expectWord("REPLACE") }
  let isUnique = state.skipWord("UNIQUE"), object = state.word
  switch object {
  case "TABLE" where !isUnique: return parseCreateTable(&state, first)
  case "VIEW" where !isUnique: return parseCreateView(&state, first)
  case "INDEX": return parseCreateIndex(&state, first, isUnique: isUnique)
  case "SCHEMA" where !isUnique, "DATABASE" where !isUnique: return parseCreateSchema(&state, first)
  default:
    if !isUnique, let kind = ProgramKind(rawValue: object.lowercased()) { return parseCreateProgram(&state, first, kind) }
    state.reportUnexpected()
    return nil
  }
}

private func parseCreateTable(_ state: inout SqlParserState, _ first: Int) -> SqlStatement? {
  state.advance()
  let isOptional = parseIfNotExists(&state)
  guard let name = state.readName("a table name") else { return nil }
  let group = state.openGroup()
  var columns: [SqlColumnDefinition] = [], constraints: [TableConstraint] = []
  repeat {
    if state.currentKind == .rightParen { break } // behind a last comma
    if let constraint = parseTableConstraint(&state) {
      constraints.append(constraint)
    } else if let column = parseColumnDefinition(&state) {
      columns.append(column)
    }
  } while state.skip(.comma)
  state.closeGroup(group)
  return .createTable(CreateTableNode(
    ifNotExists: isOptional, name: name, columns: columns, constraints: constraints, range: state.range(from: first)))
}

private func parseIfNotExists(_ state: inout SqlParserState) -> Bool {
  guard state.skipWord("IF") else { return false }
  state.expectWord("NOT")
  state.expectWord("EXISTS")
  return true
}

private func parseCreateView(_ state: inout SqlParserState, _ first: Int) -> SqlStatement? {
  state.advance()
  guard let name = state.readName() else { return nil }
  let columns = state.currentKind == .leftParen ? state.readColumnNames() : nil
  state.expectWord("AS")
  guard let query = parseStatement(&state).map(Box.init) else {
    state.reportMissing("a query")
    return nil
  }
  return .createView(CreateViewNode(name: name, columns: columns, query: query, range: state.range(from: first)))
}

private func parseCreateIndex(_ state: inout SqlParserState, _ first: Int, isUnique: Bool) -> SqlStatement? {
  state.advance()
  guard let name = state.isWord("ON") ? "" : state.readName() else { return nil } // PostgreSQL finds a name itself.
  state.expectWord("ON")
  guard let table = state.readName("a table name") else { return nil }
  let group = state.openGroup()
  var columns: [String] = []
  repeat {
    if let column = state.readColumnName() { columns.append(column) }
    _ = state.skipWord("ASC") || state.skipWord("DESC")
  } while state.skip(.comma)
  state.closeGroup(group)
  return .createIndex(CreateIndexNode(
    name: name, tableName: table, columns: columns, isUnique: isUnique, range: state.range(from: first)))
}

private func parseCreateSchema(_ state: inout SqlParserState, _ first: Int) -> SqlStatement? {
  state.advance()
  guard let name = state.readName() else { return nil }
  return .createSchema(CreateSchemaNode(name: name, range: state.range(from: first)))
}

/// The body of a program is kept as it is, up to the end of the statement.
private func parseCreateProgram(_ state: inout SqlParserState, _ first: Int, _ kind: ProgramKind) -> SqlStatement? {
  state.advance()
  guard let name = state.readName() else { return nil }
  let start = state.position
  while !state.isAtEnd && state.currentKind != .semicolon { state.advance() }
  let body = RawBodyNode(tokens: state.tokens(from: start), range: state.range(from: start))
  return .createProgram(CreateProgramNode(kind: kind, name: name, body: body, range: state.range(from: first)))
}

// MARK: - Columns

private func parseColumnDefinition(_ state: inout SqlParserState) -> SqlColumnDefinition? {
  let first = state.position
  guard let name = state.readColumnName() else { return nil }
  let type = parseDataType(&state)
  var constraints: [ColumnConstraint] = []
  while isColumnConstraint(state.word) {
    if let constraint = parseColumnConstraint(&state) { constraints.append(constraint) }
  }
  return SqlColumnDefinition(name: name, dataType: type, constraints: constraints, range: state.range(from: first))
}

private func isColumnConstraint(_ word: String) -> Bool {
  ["PRIMARY", "NOT", "NULL", "UNIQUE", "DEFAULT", "REFERENCES", "CHECK", "CONSTRAINT"].contains(word)
}

/// Nil if the words mean nothing: `NULL`, or the name of the constraint that follows.
private func parseColumnConstraint(_ state: inout SqlParserState) -> ColumnConstraint? {
  switch state.advance().text.uppercased() {
  case "PRIMARY":
    state.expectWord("KEY")
    return .primaryKey
  case "NOT":
    state.expectWord("NULL")
    return .notNull
  case "UNIQUE":
    return .unique
  case "DEFAULT":
    return .defaultValue(parseExpression(&state))
  case "REFERENCES":
    let table = state.readName("a table name") ?? ""
    return .references(table, state.currentKind == .leftParen ? state.readColumnNames().first : nil)
  case "CHECK":
    return .check(parseCondition(&state))
  case "CONSTRAINT":
    _ = state.readColumnName("a name")
    return nil
  default:
    return nil
  }
}

/// Reads a condition in parentheses.
private func parseCondition(_ state: inout SqlParserState) -> SqlExpression {
  let group = state.openGroup(), condition = parseExpression(&state)
  state.closeGroup(group)
  return condition
}

/// Nil if this is no constraint, but a column.
private func parseTableConstraint(_ state: inout SqlParserState) -> TableConstraint? {
  if state.skipWord("CONSTRAINT") { _ = state.readColumnName("a name") }
  switch state.word {
  case "PRIMARY":
    state.advance()
    state.expectWord("KEY")
    return .primaryKey(state.readColumnNames())
  case "UNIQUE":
    state.advance()
    return .unique(state.readColumnNames())
  case "FOREIGN":
    state.advance()
    state.expectWord("KEY")
    let columns = state.readColumnNames()
    state.expectWord("REFERENCES")
    let table = state.readName("a table name") ?? ""
    return .foreignKey(columns, table, state.currentKind == .leftParen ? state.readColumnNames() : [])
  case "CHECK":
    state.advance()
    return .check(parseCondition(&state))
  default:
    return nil
  }
}

// MARK: - Types

private func parseDataType(_ state: inout SqlParserState) -> DataType {
  guard state.isName, !isColumnConstraint(state.word) else { return .unknown(name: "") }
  var name = state.advance().text.uppercased()
  if name == "DOUBLE" && state.skipWord("PRECISION") { name = "DOUBLE PRECISION" }
  if name == "CHARACTER" && state.skipWord("VARYING") { name = "CHARACTER VARYING" }

  // `TYPE(n)` or `TYPE(p, s)`
  var numbers: [Int] = []
  if state.currentKind == .leftParen {
    let group = state.openGroup()
    repeat {
      if case .integerLiteral(let text) = state.currentKind, let number = Int(text) {
        numbers.append(number)
        state.advance()
      }
    } while state.skip(.comma)
    state.closeGroup(group)
  }
  let length = numbers.first, scale = numbers.count > 1 ? numbers[1] : nil

  switch name {
  case "INT": return .int
  case "INTEGER": return .integer
  case "BIGINT": return .bigint
  case "SMALLINT": return .smallint
  case "TINYINT": return .tinyint
  case "DECIMAL": return .decimal(precision: length, scale: scale)
  case "NUMERIC": return .numeric(precision: length, scale: scale)
  case "FLOAT": return .float(precision: length)
  case "DOUBLE", "DOUBLE PRECISION": return .double
  case "REAL": return .real
  case "CHAR": return .char(length: length)
  case "VARCHAR", "CHARACTER VARYING": return .varchar(length: length)
  case "TEXT": return .text
  case "NCHAR": return .nchar(length: length)
  case "NVARCHAR": return .nvarchar(length: length)
  case "CLOB": return .clob
  case "DATE": return .date
  case "TIME": return .time
  case "TIMESTAMP": return .timestamp
  case "DATETIME": return .datetime
  case "INTERVAL": return .interval
  case "BLOB": return .blob
  case "BINARY": return .binary(length: length)
  case "VARBINARY": return .varbinary(length: length)
  case "BYTEA": return .bytea
  case "BOOLEAN", "BOOL": return .boolean
  case "JSON": return .json
  case "JSONB": return .jsonb
  case "SERIAL": return .serial
  case "BIGSERIAL": return .bigserial
  case "UUID": return .uuid
  case "ROWID": return .rowid
  default: return .unknown(name: name + (numbers.isEmpty ? "" : "(\(numbers.map(String.init).joined(separator: ",")))"))
  }
}

/// Reads the type of a `CAST` as text: all that stands before the closing parenthesis.
func parseTypeName(_ state: inout SqlParserState) -> String {
  guard state.isName else {
    state.reportMissing("a type")
    return ""
  }
  var name = ""
  while state.isName { name += (name.isEmpty ? "" : " ") + state.advance().text.uppercased() }
  if state.currentKind == .leftParen {
    let first = state.position, group = state.openGroup()
    while !state.isAtEnd && state.currentKind != .rightParen && state.currentKind != .semicolon { state.advance() }
    state.closeGroup(group)
    name += state.tokens(from: first).map(\.text).joined()
  }
  return name
}

// MARK: - DROP, ALTER

func parseDropStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  let object = state.word
  guard ["TABLE", "VIEW", "INDEX", "SCHEMA", "DATABASE"].contains(object) else {
    state.reportUnexpected()
    return nil
  }
  state.advance()
  let isOptional = state.skipWord("IF")
  if isOptional { state.expectWord("EXISTS") }
  guard let name = state.readName(object == "TABLE" ? "a table name" : "a name") else { return nil }
  let range = state.range(from: first)
  return switch object {
  case "TABLE": .dropTable(DropTableNode(ifExists: isOptional, name: name, range: range))
  case "VIEW": .dropView(DropViewNode(name: name, ifExists: isOptional, range: range))
  case "INDEX": .dropIndex(DropIndexNode(name: name, ifExists: isOptional, range: range))
  default: .dropSchema(DropSchemaNode(name: name, ifExists: isOptional, range: range))
  }
}

func parseAlterStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  guard state.skipWord("TABLE") else {
    state.reportUnexpected()
    return nil
  }
  guard let table = state.readName("a table name") else { return nil }
  var actions: [AlterTableAction] = []
  repeat {
    guard let action = parseAlterAction(&state) else { break }
    actions.append(action)
  } while state.skip(.comma)
  return .alterTable(AlterTableNode(tableName: table, actions: actions, range: state.range(from: first)))
}

/// Nil if this is no change that the tree has a case for. What stands here is left to the caller.
private func parseAlterAction(_ state: inout SqlParserState) -> AlterTableAction? {
  let action = state.word
  guard ["ADD", "DROP", "RENAME", "MODIFY", "ALTER"].contains(action) else { return nil }
  state.advance()
  if action == "RENAME" && state.skipWord("TO") { return .renameTable(to: state.readName() ?? "") }
  _ = state.skipWord("COLUMN")
  switch action {
  case "DROP":
    return .dropColumn(state.readColumnName() ?? "")
  case "RENAME":
    let name = state.readColumnName() ?? ""
    state.expectWord("TO")
    return .renameColumn(from: name, to: state.readColumnName() ?? "")
  default:
    guard let column = parseColumnDefinition(&state) else { return nil }
    return action == "ADD" ? .addColumn(column) : .modifyColumn(column)
  }
}
