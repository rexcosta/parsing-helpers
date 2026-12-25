import ParserCore

// MARK: - CREATE Statement

func parseCreateStatement(_ state: inout SqlParserState) -> SqlStatement {
  let startToken = state.advance() // consume CREATE

  // Handle CREATE OR REPLACE
  if state.isKeyword("OR") {
    state.advance()
    if state.isKeyword("REPLACE") { state.advance() }
  }

  // Handle CREATE UNIQUE INDEX
  var isUnique = false
  if state.isKeyword("UNIQUE") {
    isUnique = true
    state.advance()
  }

  if state.isKeyword("TABLE") {
    return parseCreateTable(&state, startRange: startToken.range)
  }

  if state.isKeyword("VIEW") {
    return parseCreateView(&state, startRange: startToken.range)
  }

  if state.isKeyword("INDEX") {
    return parseCreateIndex(&state, startRange: startToken.range, isUnique: isUnique)
  }

  if state.isKeyword("SCHEMA") || state.isKeyword("DATABASE") {
    return parseCreateSchema(&state, startRange: startToken.range)
  }

  if state.isKeyword("TRIGGER") {
    return parseCreateProgram(&state, startRange: startToken.range, kind: .trigger)
  }

  if state.isKeyword("FUNCTION") {
    return parseCreateProgram(&state, startRange: startToken.range, kind: .function)
  }

  if state.isKeyword("PROCEDURE") {
    return parseCreateProgram(&state, startRange: startToken.range, kind: .procedure)
  }

  return recoverToNextStatement(&state, message: "Unsupported CREATE statement type")
}

private func parseCreateTable(_ state: inout SqlParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // consume TABLE

  var ifNotExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "NOT")
    state.expect(keyword: "EXISTS")
    ifNotExists = true
  }

  guard let tableName = state.identifierText() else {
    return recoverToNextStatement(&state, message: "Expected table name after CREATE TABLE")
  }
  state.advance()

  state.expectKind(.leftParen)

  var columns: [SqlColumnDefinition] = []
  var tableConstraints: [TableConstraint] = []

  repeat {
    if state.isAtEnd { break }
    if case .rightParen = state.currentKind { break }

    // Check if this is a table-level constraint
    if state.isKeyword("PRIMARY") || state.isKeyword("UNIQUE") ||
        state.isKeyword("FOREIGN") || state.isKeyword("CHECK") ||
        state.isKeyword("CONSTRAINT") {
      if let tc = parseTableConstraint(&state) {
        tableConstraints.append(tc)
      }
    } else {
      if let col = parseColumnDefinition(&state) {
        columns.append(col)
      }
    }
  } while consumeComma(&state)

  state.expectKind(.rightParen)

  let endPos = state.tokens[state.position - 1].range.end
  let node = CreateTableNode(
    ifNotExists: ifNotExists,
    name: tableName,
    columns: columns,
    constraints: tableConstraints,
    range: SourceRange(start: startRange.start, end: endPos)
  )
  return .createTable(node)
}

private func parseColumnDefinition(_ state: inout SqlParserState) -> SqlColumnDefinition? {
  guard let colName = state.identifierText() else {
    state.diagnostics.append(Diagnostic.error(
      "Expected column name",
      at: state.currentToken.range,
      code: SqlDiagnosticCode.missingToken.rawValue
    ))
    // Skip to next comma or right paren
    while !state.isAtEnd {
      if case .comma = state.currentKind { break }
      if case .rightParen = state.currentKind { break }
      state.advance()
    }
    return nil
  }
  let startRange = state.currentToken.range
  state.advance()

  // Data type
  let dataType = parseDataType(&state)

  // Column constraints
  var constraints: [ColumnConstraint] = []
  while !state.isAtEnd {
    if case .comma = state.currentKind { break }
    if case .rightParen = state.currentKind { break }

    if state.isKeyword("PRIMARY") {
      state.advance()
      state.expect(keyword: "KEY")
      constraints.append(.primaryKey)
    } else if state.isKeyword("NOT") {
      state.advance()
      state.expect(keyword: "NULL")
      constraints.append(.notNull)
    } else if state.isKeyword("NULL") {
      // Explicit NULL (nullable) - just skip
      state.advance()
    } else if state.isKeyword("UNIQUE") {
      state.advance()
      constraints.append(.unique)
    } else if state.isKeyword("DEFAULT") {
      state.advance()
      let expr = parseExpression(&state)
      constraints.append(.defaultValue(expr))
    } else if state.isKeyword("REFERENCES") {
      state.advance()
      let refTable = state.identifierText() ?? ""
      if state.isIdentifierOrKeyword() { state.advance() }
      var refCol: String?
      if case .leftParen = state.currentKind {
        state.advance()
        refCol = state.identifierText()
        if state.isIdentifierOrKeyword() { state.advance() }
        state.expectKind(.rightParen)
      }
      constraints.append(.references(refTable, refCol))
    } else if state.isKeyword("CHECK") {
      state.advance()
      state.expectKind(.leftParen)
      let expr = parseExpression(&state)
      state.expectKind(.rightParen)
      constraints.append(.check(expr))
    } else if state.isKeyword("CONSTRAINT") {
      // Named constraint: CONSTRAINT name ...
      state.advance()
      if state.isIdentifierOrKeyword() { state.advance() } // skip constraint name
      // Continue to parse the actual constraint in next iteration
    } else {
      break
    }
  }

  let endPos = state.position > 0 ? state.tokens[state.position - 1].range.end : startRange.end
  return SqlColumnDefinition(
    name: colName,
    dataType: dataType,
    constraints: constraints,
    range: SourceRange(start: startRange.start, end: endPos)
  )
}

private func parseDataType(_ state: inout SqlParserState) -> DataType {
  // Collect the type name
  guard state.isIdentifierOrKeyword() else {
    return .unknown(name: "")
  }
  let typeName = (state.identifierText() ?? "").uppercased()

  // Stop if we hit a column constraint keyword
  if ["PRIMARY", "NOT", "NULL", "UNIQUE", "DEFAULT", "REFERENCES", "CHECK", "CONSTRAINT"].contains(typeName) {
    return .unknown(name: "")
  }

  state.advance()

  // Handle multi-word types like DOUBLE PRECISION, CHARACTER VARYING
  var fullTypeName = typeName
  if typeName == "DOUBLE" && state.isKeywordOrIdentifier("PRECISION") {
    state.advance()
    fullTypeName = "DOUBLE PRECISION"
  } else if typeName == "CHARACTER" && state.isKeywordOrIdentifier("VARYING") {
    state.advance()
    fullTypeName = "CHARACTER VARYING"
  }

  // Check for parameterized types: TYPE(n) or TYPE(p,s)
  var param1: Int?
  var param2: Int?
  if case .leftParen = state.currentKind {
    state.advance()
    if case .integerLiteral(let s) = state.currentKind {
      param1 = Int(s)
      state.advance()
    }
    if case .comma = state.currentKind {
      state.advance()
      if case .integerLiteral(let s) = state.currentKind {
        param2 = Int(s)
        state.advance()
      }
    }
    if case .rightParen = state.currentKind { state.advance() }
  }

  switch fullTypeName {
  case "INT": return .int
  case "INTEGER": return .integer
  case "BIGINT": return .bigint
  case "SMALLINT": return .smallint
  case "TINYINT": return .tinyint
  case "DECIMAL": return .decimal(precision: param1, scale: param2)
  case "NUMERIC": return .numeric(precision: param1, scale: param2)
  case "FLOAT": return .float(precision: param1)
  case "DOUBLE", "DOUBLE PRECISION": return .double
  case "REAL": return .real
  case "CHAR": return .char(length: param1)
  case "VARCHAR", "CHARACTER VARYING": return .varchar(length: param1)
  case "TEXT": return .text
  case "NCHAR": return .nchar(length: param1)
  case "NVARCHAR": return .nvarchar(length: param1)
  case "CLOB": return .clob
  case "DATE": return .date
  case "TIME": return .time
  case "TIMESTAMP": return .timestamp
  case "DATETIME": return .datetime
  case "INTERVAL": return .interval
  case "BLOB": return .blob
  case "BINARY": return .binary(length: param1)
  case "VARBINARY": return .varbinary(length: param1)
  case "BYTEA": return .bytea
  case "BOOLEAN", "BOOL": return .boolean
  case "JSON": return .json
  case "JSONB": return .jsonb
  case "SERIAL": return .serial
  case "BIGSERIAL": return .bigserial
  case "UUID": return .uuid
  case "ROWID": return .rowid
  default: return .unknown(name: fullTypeName + (param1.map { "(\($0)" + (param2.map { ",\($0))" } ?? ")") } ?? ""))
  }
}

/// Parse a data type as a raw string (for CAST expressions where we keep the string form).
func parseDataTypeString(_ state: inout SqlParserState) -> String {
  var typeParts: [String] = []

  // Collect type name (may be multi-word like DOUBLE PRECISION, CHARACTER VARYING)
  while state.isIdentifierOrKeyword() {
    // Stop if we hit a column constraint keyword
    if let text = state.identifierText() {
      let upper = text.uppercased()
      if ["PRIMARY", "NOT", "NULL", "UNIQUE", "DEFAULT", "REFERENCES", "CHECK", "CONSTRAINT"].contains(upper) {
        break
      }
      typeParts.append(text)
      state.advance()
    } else {
      break
    }
  }

  // Optional (precision, scale) e.g. VARCHAR(255), DECIMAL(10, 2)
  if case .leftParen = state.currentKind {
    var parenText = "("
    state.advance()
    var depth = 1
    while !state.isAtEnd && depth > 0 {
      if case .leftParen = state.currentKind { depth += 1 }
      if case .rightParen = state.currentKind { depth -= 1 }
      if depth > 0 {
        parenText += state.currentToken.text
        state.advance()
      }
    }
    parenText += ")"
    if case .rightParen = state.currentKind {
      state.advance()
    }
    typeParts.append(parenText)
  }

  return typeParts.joined(separator: " ")
}

private func parseTableConstraint(_ state: inout SqlParserState) -> TableConstraint? {
  // Skip optional CONSTRAINT name
  if state.isKeyword("CONSTRAINT") {
    state.advance()
    if state.isIdentifierOrKeyword() { state.advance() } // constraint name
  }

  if state.isKeyword("PRIMARY") {
    state.advance()
    state.expect(keyword: "KEY")
    state.expectKind(.leftParen)
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    return .primaryKey(cols)
  }

  if state.isKeyword("UNIQUE") {
    state.advance()
    state.expectKind(.leftParen)
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    return .unique(cols)
  }

  if state.isKeyword("FOREIGN") {
    state.advance()
    state.expect(keyword: "KEY")
    state.expectKind(.leftParen)
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    state.expectKind(.rightParen)
    state.expect(keyword: "REFERENCES")
    let refTable = state.identifierText() ?? ""
    if state.isIdentifierOrKeyword() { state.advance() }
    var refCols: [String] = []
    if case .leftParen = state.currentKind {
      state.advance()
      repeat {
        if let col = state.identifierText() {
          refCols.append(col)
          state.advance()
        }
      } while consumeComma(&state)
      state.expectKind(.rightParen)
    }
    return .foreignKey(cols, refTable, refCols)
  }

  if state.isKeyword("CHECK") {
    state.advance()
    state.expectKind(.leftParen)
    let expr = parseExpression(&state)
    state.expectKind(.rightParen)
    return .check(expr)
  }

  // Unknown constraint, skip
  state.advance()
  return nil
}

// MARK: - DROP Statement

func parseDropStatement(_ state: inout SqlParserState) -> SqlStatement {
  let startToken = state.advance() // consume DROP

  if state.isKeyword("TABLE") {
    state.advance()

    var ifExists = false
    if state.isKeyword("IF") {
      state.advance()
      state.expect(keyword: "EXISTS")
      ifExists = true
    }

    guard let tableName = state.identifierText() else {
      return recoverToNextStatement(&state, message: "Expected table name after DROP TABLE")
    }
    state.advance()

    let endPos = state.tokens[state.position - 1].range.end
    let node = DropTableNode(
      ifExists: ifExists,
      name: tableName,
      range: SourceRange(start: startToken.range.start, end: endPos)
    )
    return .dropTable(node)
  }

  if state.isKeyword("VIEW") {
    return parseDropView(&state, startRange: startToken.range)
  }

  if state.isKeyword("INDEX") {
    return parseDropIndex(&state, startRange: startToken.range)
  }

  if state.isKeyword("SCHEMA") || state.isKeyword("DATABASE") {
    return parseDropSchema(&state, startRange: startToken.range)
  }

  return recoverToNextStatement(&state, message: "Unsupported DROP statement type")
}

// MARK: - ALTER Statement

func parseAlterStatement(_ state: inout SqlParserState) -> SqlStatement {
  let start = state.currentToken.range.start
  state.advance() // ALTER
  state.expect(keyword: "TABLE")
  let tableName = readIdentifier(&state)

  var actions: [AlterTableAction] = []
  repeat {
    if state.isKeyword("ADD") {
      state.advance()
      if state.isKeyword("COLUMN") { state.advance() }
      if let col = parseColumnDefinition(&state) {
        actions.append(.addColumn(col))
      }
    } else if state.isKeyword("DROP") {
      state.advance()
      if state.isKeyword("COLUMN") { state.advance() }
      let colName = readIdentifier(&state)
      actions.append(.dropColumn(colName))
    } else if state.isKeyword("RENAME") {
      state.advance()
      if state.isKeyword("TO") {
        state.advance()
        let newName = readIdentifier(&state)
        actions.append(.renameTable(to: newName))
      } else if state.isKeyword("COLUMN") {
        state.advance()
        let oldName = readIdentifier(&state)
        state.expect(keyword: "TO")
        let newName = readIdentifier(&state)
        actions.append(.renameColumn(from: oldName, to: newName))
      } else {
        let oldName = readIdentifier(&state)
        state.expect(keyword: "TO")
        let newName = readIdentifier(&state)
        actions.append(.renameColumn(from: oldName, to: newName))
      }
    } else if state.isKeyword("MODIFY") || state.isKeywordOrIdentifier("ALTER") {
      state.advance()
      if state.isKeyword("COLUMN") { state.advance() }
      if let col = parseColumnDefinition(&state) {
        actions.append(.modifyColumn(col))
      }
    } else {
      break
    }
  } while consumeComma(&state)

  let end = state.tokens[state.position - 1].range.end
  return .alterTable(AlterTableNode(tableName: tableName, actions: actions, range: SourceRange(start: start, end: end)))
}

// MARK: - CREATE VIEW

private func parseCreateView(_ state: inout SqlParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // VIEW
  let viewName = readIdentifier(&state)
  var columns: [String]?
  if case .leftParen = state.currentKind {
    state.advance()
    var cols: [String] = []
    repeat {
      if let col = state.identifierText() {
        cols.append(col)
        state.advance()
      }
    } while consumeComma(&state)
    if case .rightParen = state.currentKind { state.advance() }
    columns = cols
  }
  state.expect(keyword: "AS")
  let query = parseStatement(&state)
  let end = state.tokens[state.position - 1].range.end
  return .createView(CreateViewNode(name: viewName, columns: columns, query: Box(query), range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - DROP VIEW

private func parseDropView(_ state: inout SqlParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // VIEW
  var ifExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "EXISTS")
    ifExists = true
  }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .dropView(DropViewNode(name: name, ifExists: ifExists, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - CREATE INDEX

private func parseCreateIndex(_ state: inout SqlParserState, startRange: SourceRange, isUnique: Bool) -> SqlStatement {
  state.advance() // INDEX
  let indexName = readIdentifier(&state)
  state.expect(keyword: "ON")
  let tableName = readIdentifier(&state)
  state.expectKind(.leftParen)
  var columns: [String] = []
  repeat {
    if let col = state.identifierText() {
      columns.append(col)
      state.advance()
      // Skip optional ASC/DESC
      if state.isKeyword("ASC") || state.isKeyword("DESC") { state.advance() }
    }
  } while consumeComma(&state)
  if case .rightParen = state.currentKind { state.advance() }
  let end = state.tokens[state.position - 1].range.end
  return .createIndex(CreateIndexNode(name: indexName, tableName: tableName, columns: columns, isUnique: isUnique, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - DROP INDEX

private func parseDropIndex(_ state: inout SqlParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // INDEX
  var ifExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "EXISTS")
    ifExists = true
  }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .dropIndex(DropIndexNode(name: name, ifExists: ifExists, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - CREATE SCHEMA

private func parseCreateSchema(_ state: inout SqlParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // SCHEMA or DATABASE
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .createSchema(CreateSchemaNode(name: name, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - DROP SCHEMA

private func parseDropSchema(_ state: inout SqlParserState, startRange: SourceRange) -> SqlStatement {
  state.advance() // SCHEMA or DATABASE
  var ifExists = false
  if state.isKeyword("IF") {
    state.advance()
    state.expect(keyword: "EXISTS")
    ifExists = true
  }
  let name = readIdentifier(&state)
  let end = state.tokens[state.position - 1].range.end
  return .dropSchema(DropSchemaNode(name: name, ifExists: ifExists, range: SourceRange(start: startRange.start, end: end)))
}

// MARK: - CREATE TRIGGER / FUNCTION / PROCEDURE

private func parseCreateProgram(_ state: inout SqlParserState, startRange: SourceRange, kind: ProgramKind) -> SqlStatement {
  state.advance() // TRIGGER / FUNCTION / PROCEDURE
  let name = readIdentifier(&state)
  // Consume everything until the end of the statement as a raw body
  var bodyTokens: [SqlToken] = []
  let bodyStart = state.currentToken.range.start
  while !state.isAtEnd && state.currentKind != .semicolon {
    bodyTokens.append(state.advance())
  }
  let bodyEnd = bodyTokens.last?.range.end ?? bodyStart
  let body = RawBodyNode(tokens: bodyTokens, range: SourceRange(start: bodyStart, end: bodyEnd))
  let end = bodyEnd
  return .createProgram(CreateProgramNode(kind: kind, name: name, body: body, range: SourceRange(start: startRange.start, end: end)))
}
