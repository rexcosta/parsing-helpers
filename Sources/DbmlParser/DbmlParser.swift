import Foundation
import ParserCore

public struct DbmlParser: ParserProtocol, Sendable {
  public typealias Result = DbmlParseResult

  public init() {}

  // MARK: - ParserProtocol

  public func parse(_ source: String) -> DbmlParseResult {
    var lexer = DbmlLexer(source)
    let tokens = lexer.tokenize()
    var state = ParserState(tokens: tokens, source: source, diagnostics: lexer.diagnostics)

    // Skip whitespace/newlines/comments at start
    state.skipTrivia()

    // Empty input check
    if state.currentKind == .eof && source.isEmpty {
      state.diagnostics.append(Diagnostic.info(
        "Empty input",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.emptyInput.rawValue
      ))
      return DbmlParseResult(value: nil, ast: nil, tokens: tokens, diagnostics: state.diagnostics)
    }

    // Whitespace/comment only
    if state.currentKind == .eof {
      return DbmlParseResult(value: nil, ast: nil, tokens: tokens, diagnostics: state.diagnostics)
    }

    let (schema, ast) = parseDocument(&state)
    return DbmlParseResult(value: schema, ast: ast, tokens: tokens, diagnostics: state.diagnostics)
  }

  public func tokenize(_ source: String) -> [DbmlToken] {
    var lexer = DbmlLexer(source)
    return lexer.tokenize()
  }

  // MARK: - File I/O

  public func parseFile(at url: URL) throws -> DbmlParseResult {
    let reader = SourceFileReader()
    let source = try reader.read(at: url)
    return parse(source)
  }

  // MARK: - Convenience

  public func parseSchema(_ source: String) -> DbmlSchema {
    let result = parse(source)
    return result.schema ?? DbmlSchema()
  }

  // MARK: - Document Parsing

  private func parseDocument(_ state: inout ParserState) -> (DbmlSchema, DbmlASTNode) {
    let docStart = state.currentToken.range.start
    var astChildren: [DbmlASTNode] = []
    var projects: [ProjectDefinition] = []
    var tables: [TableDefinition] = []
    var enums: [EnumDefinition] = []
    var refs: [RelationshipDefinition] = []
    var tableGroups: [TableGroupDefinition] = []
    var tablePartials: [TablePartialDefinition] = []
    var notes: [NoteContent] = []
    var records: [RecordBlock] = []
    var seenTableNames = Set<[String?]>()
    var seenEnumNames = Set<[String?]>()
    var seenPartialNames = Set<[String?]>()

    while state.currentKind != .eof {
      state.skipTrivia()
      if state.currentKind == .eof { break }

      switch state.currentKind {
      case .kwProject:
        let (project, node) = parseProject(&state)
        if let project = project {
          projects.append(project)
        }
        if let node = node { astChildren.append(node) }

      case .kwTable:
        let (table, node) = parseTable(&state)
        if let table = table {
          reportDuplicate(&state, "table", schema: table.schema, name: table.name, at: table.range, seen: &seenTableNames)
          tables.append(table)
          // Collect inline refs from columns
          for col in table.columns {
            for setting in col.settings {
              if case .ref(let inlineRef) = setting {
                let fromEndpoint = RelEndpoint(
                  schema: table.schema, table: table.name,
                  columns: [col.name], isOptional: inlineRef.isOptional, range: col.range
                )
                let relDef = RelationshipDefinition(
                  name: nil, form: .inline,
                  leftEndpoint: fromEndpoint, rightEndpoint: inlineRef.endpoint,
                  operator: inlineRef.operator, settings: [], range: inlineRef.range
                )
                refs.append(relDef)
              }
            }
          }
        }
        if let node = node { astChildren.append(node) }

      case .kwEnum:
        let (enumDef, node) = parseEnum(&state)
        if let enumDef = enumDef {
          reportDuplicate(&state, "enum", schema: enumDef.schema, name: enumDef.name, at: enumDef.range, seen: &seenEnumNames)
          enums.append(enumDef)
        }
        if let node = node { astChildren.append(node) }

      case .kwRef, .kwRefLower:
        let refDefs = parseRef(&state)
        refs.append(contentsOf: refDefs)
        astChildren.append(contentsOf: refDefs.map { DbmlASTNode(kind: .ref, range: $0.range) })

      case .kwTableGroup:
        let (group, node) = parseTableGroup(&state)
        if let group = group {
          tableGroups.append(group)
        }
        if let node = node { astChildren.append(node) }

      case .kwTablePartial:
        let (partial, node) = parseTablePartial(&state)
        if let partial = partial {
          reportDuplicate(&state, "partial", schema: nil, name: partial.name, at: partial.range, seen: &seenPartialNames)
          tablePartials.append(partial)
        }
        if let node = node { astChildren.append(node) }

      case .kwNote, .kwNoteLower:
        let noteStart = state.currentToken.range.start
        if let fileNote = parseFileNote(&state) {
          notes.append(fileNote)
          let noteRange = SourceRange(start: noteStart, end: state.previousEndPosition)
          astChildren.append(DbmlASTNode(kind: .note, range: noteRange))
        }

      case .kwRecords:
        if let block = parseRecordBlock(&state, isInTable: false) {
          records.append(block)
          astChildren.append(DbmlASTNode(kind: .record, range: block.range))
        }

      default:
        state.reportUnexpected()
        skipToNextDefinition(&state)
      }
    }

    let docEnd = state.currentToken.range.end
    let docRange = SourceRange(start: docStart, end: docEnd)
    let ast = DbmlASTNode(kind: .document, range: docRange, children: astChildren)

    // Last project wins (AC-PRJ-009)
    let finalProject = projects.last
    if projects.count > 1 {
      for p in projects.dropLast() {
        state.report("Duplicate Project definition", .duplicateDefinition, severity: .warning, at: p.range)
      }
    }

    let schema = DbmlSchema(
      project: finalProject,
      tables: tables,
      enums: enums,
      relationships: refs,
      tableGroups: tableGroups,
      tablePartials: tablePartials,
      notes: notes,
      records: records
    )

    return (schema, ast)
  }

  /// Reports a definition with the name of an earlier one. A name without a schema is in the schema `public`.
  private func reportDuplicate(
    _ state: inout ParserState, _ kind: String, schema: String?, name: String, at range: SourceRange, seen: inout Set<[String?]>
  ) {
    let isNew = seen.insert([schema == "public" ? nil : schema, name]).inserted
    if isNew { return }
    let names = [schema, name].compactMap { $0 }.map { $0.contains(".") ? "\"\($0)\"" : $0 }
    state.report("Duplicate \(kind) definition '\(names.joined(separator: "."))'", .duplicateDefinition, severity: .warning, at: range)
  }

  // MARK: - Project

  private func parseProject(_ state: inout ParserState) -> (ProjectDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume Project
    state.skipTrivia()

    let name = readName(&state)
    guard openBlock(&state, after: "Project") else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }

    var settings: [ProjectSetting] = []
    var note: NoteContent?

    while !state.isAtBlockEnd {
      let settingStart = state.currentToken.range.start
      if state.blockPart == .kwNote {
        state.advance()
        note = parseNote(&state) ?? note
      } else if state.kind(at: state.position + 1) == .colon, let key = readName(&state) {
        if let value = readSetting(&state, readValue) {
          let settingRange = SourceRange(start: settingStart, end: state.previousEndPosition)
          settings.append(ProjectSetting(key: key.lowercased(), value: value, range: settingRange))
        }
      } else {
        skipUnexpected(&state)
      }
      state.skipTrivia()
    }
    closeBlock(&state, "Project block")

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    let project = ProjectDefinition(name: name, settings: settings, note: note, range: range)
    let ast = DbmlASTNode(kind: .project, range: range)
    return (project, ast)
  }

  // MARK: - Table

  private func parseTable(_ state: inout ParserState) -> (TableDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume Table

    guard let (schema, name) = readDefinitionName(&state, of: "table", readQualifiedName) else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }
    let alias = readAlias(&state)
    let settings = parseTableSettings(&state)
    guard openBlock(&state, after: "Table declaration") else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }
    state.table = (schema, name)
    let body = parseTableBody(&state, isPartial: false)
    state.table = nil
    closeBlock(&state, "Table block")

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    let table = TableDefinition(
      schema: schema,
      name: name,
      alias: alias,
      settings: settings,
      columns: body.columns,
      partialInjections: body.partialInjections,
      indexes: body.indexes,
      checkConstraints: body.checkConstraints,
      records: body.records,
      note: body.note ?? note(in: settings),
      range: range
    )
    let ast = DbmlASTNode(kind: .table, range: range, children: body.astChildren)
    return (table, ast)
  }

  /// Reads the body of a table or of a partial. A partial has no records, and does not use other partials.
  private func parseTableBody(_ state: inout ParserState, isPartial: Bool) -> TableBody {
    var body = TableBody()
    var seenColumnNames = Set<String>()

    while !state.isAtBlockEnd {
      switch state.blockPart {
      case .kwIndexes:
        let (indexes, node) = parseIndexes(&state)
        body.indexes.append(contentsOf: indexes)
        body.astChildren.append(node)

      case .kwChecks:
        state.advance() // consume checks
        _ = openBlock(&state, after: "checks")
        while !state.isAtBlockEnd {
          if state.currentKind == .expressionLiteral {
            body.append(parseCheck(&state))
          } else {
            skipUnexpected(&state)
          }
          state.skipTrivia()
        }
        closeBlock(&state, "checks block")

      case .kwNote:
        state.advance()
        body.note = parseNote(&state) ?? body.note

      case .kwRecords where !isPartial:
        if let block = parseRecordBlock(&state, isInTable: true) {
          body.records = block
          body.astChildren.append(DbmlASTNode(kind: .record, range: block.range))
        }

      default:
        if state.currentKind == .tilde && !isPartial {
          let injStart = state.currentToken.range.start
          state.advance()
          state.skipTrivia()
          if let pName = readName(&state) {
            let injRange = SourceRange(start: injStart, end: state.previousEndPosition)
            if !state.partialNames.contains(pName) {
              state.report("Undefined TablePartial '\(pName)'", .undefinedPartial, severity: .warning, at: injRange)
            }
            body.partialInjections.append(PartialInjection(partialName: pName, range: injRange))
            body.astChildren.append(DbmlASTNode(kind: .partialInjection, range: injRange))
          }
        } else if state.currentKind == .expressionLiteral {
          body.append(parseCheck(&state))
        } else if state.currentKind.isName {
          let (col, colNode) = parseColumn(&state)
          if let col = col {
            if !seenColumnNames.insert(col.name).inserted {
              state.report("Duplicate column '\(col.name)'", .duplicateColumnName, severity: .warning, at: col.range)
            }
            body.columns.append(col)
          }
          body.astChildren.append(colNode)
        } else {
          skipUnexpected(&state)
        }
      }
      state.skipTrivia()
    }
    return body
  }

  /// Reads a check constraint: an expression, and maybe its name in brackets.
  private func parseCheck(_ state: inout ParserState) -> CheckConstraint {
    let chkStart = state.currentToken.range.start
    let expr = state.currentToken.stringValue ?? state.currentToken.literal
    state.advance()

    var chkName: String?
    parseSettings(&state) { state in
      guard state.currentKind == .kwName else { return false }
      state.advance()
      guard let name = readSetting(&state, readText) else { return false }
      chkName = name
      return true
    }

    let chkRange = SourceRange(start: chkStart, end: state.previousEndPosition)
    return CheckConstraint(expression: expr, name: chkName, range: chkRange)
  }

  // MARK: - Table Settings

  private func parseTableSettings(_ state: inout ParserState) -> [TableSetting] {
    var settings: [TableSetting] = []

    parseSettings(&state) { state in
      let settingStart = state.currentToken.range.start
      guard let key = readName(&state), let value = readSetting(&state, readValue) else { return false }
      let settingRange = SourceRange(start: settingStart, end: state.previousEndPosition)
      settings.append(TableSetting(key: key.lowercased(), value: value, range: settingRange))
      return true
    }

    return settings
  }

  private func note(in settings: [TableSetting]) -> NoteContent? {
    guard let setting = settings.last(where: { $0.key == "note" }), case .string(let text) = setting.value else { return nil }
    return NoteContent(text: text, style: .inlineSetting, range: setting.range)
  }

  // MARK: - Column

  private func parseColumn(_ state: inout ParserState) -> (ColumnDefinition?, DbmlASTNode) {
    let startPos = state.currentToken.range.start
    let colName = readName(&state) ?? ""

    let typeToken = state.currentToken
    guard let colType = readColumnType(&state) else {
      let expected = typeToken.kind.isName ? "'type' or 'schema.type'" : "column type"
      if state.unexpectedLine != typeToken.range.start.line {
        state.report("Expected \(expected) after column name '\(colName)'", .malformedColumn, at: typeToken.range)
      }
      skipLine(&state)
      let node = DbmlASTNode(kind: .error, range: SourceRange(start: startPos, end: state.previousEndPosition))
      return (nil, node)
    }
    let settings = readOldSettings(&state) + parseColumnSettings(&state)

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    let column = ColumnDefinition(name: colName, type: colType, settings: settings, range: range)
    let ast = DbmlASTNode(kind: .column, range: range)
    return (column, ast)
  }

  /// Reads the type behind the name of a column, in the same line: `int`, `v2.status`, `varchar(10)`, `text[]`.
  private func readColumnType(_ state: inout ParserState) -> ColumnType? {
    let typeStart = state.currentToken.range.start
    let names = readNames(&state)
    guard let last = names.last, names.count <= 2 else { return nil }
    let nameEnd = state.previousEndPosition

    var args: [String] = []
    if state.currentKind == .leftParen {
      parseList(&state) { state in args.append(readArgument(&state)) }
    }

    let isArray = state.isAtArrayBrackets
    while state.isAtArrayBrackets { state.skipElement() }
    let end = state.previousEndPosition
    let arrayText = isArray ? SourceRange(start: nameEnd, end: end).substring(from: state.source) : ""

    return ColumnType(
      schema: names.count == 2 ? names[0] : nil, name: last + arrayText,
      args: args.isEmpty || isArray ? nil : args, range: SourceRange(start: typeStart, end: end)
    )
  }

  /// Reads the text up to the next comma as it is written: `10`, `-2`, `10 byte`.
  private func readArgument(_ state: inout ParserState) -> String {
    var text = ""
    while state.currentKind != .comma && state.currentKind != .eof {
      if state.hasSpaceBefore && !text.isEmpty { text += " " }
      text += state.currentToken.literal
      state.advance()
      state.skipTrivia()
    }
    return text
  }

  // MARK: - Column Settings

  /// Old texts have `pk` and `unique` at the end of the line, without brackets.
  private func readOldSettings(_ state: inout ParserState) -> [ColumnSetting] {
    var settings: [ColumnSetting] = []
    while state.currentKind == .kwPk || state.currentKind == .kwUnique {
      let next = state.kind(at: state.position + 1)
      if next.isName && next != .kwPk && next != .kwUnique { break } // A column with this name
      settings.append(state.currentKind == .kwPk ? .primaryKey : .unique)
      state.advance()
    }
    return settings
  }

  private func parseColumnSettings(_ state: inout ParserState) -> [ColumnSetting] {
    var settings: [ColumnSetting] = []

    parseSettings(&state) { state in
      let count = settings.count

      switch state.currentKind {
      case .kwPk:
        settings.append(.primaryKey)
        state.advance()
      case .kwPrimary:
        state.advance()
        state.skipTrivia()
        if state.currentKind == .kwKey {
          state.advance()
        }
        settings.append(.primaryKey)
      case .kwNot:
        state.advance()
        state.skipTrivia()
        if state.currentKind == .nullLiteral {
          state.advance()
        }
        settings.append(.notNull)
      case .nullLiteral:
        settings.append(.null)
        state.advance()
      case .kwUnique:
        settings.append(.unique)
        state.advance()
      case .kwIncrement:
        settings.append(.increment)
        state.advance()
      case .kwDefault:
        state.advance()
        if let defaultVal = readSetting(&state, readDefaultValue) {
          settings.append(.default(defaultVal))
        }
      case .kwNote, .kwNoteLower:
        state.advance()
        if let noteContent = readSetting(&state, parseInlineNoteContent) {
          settings.append(.note(noteContent))
        }
      case .kwRef, .kwRefLower:
        state.advance()
        if let inlineRef = readSetting(&state, parseInlineRef) {
          settings.append(.ref(inlineRef))
        }
      case .kwCheck:
        state.advance()
        if let expr = readSetting(&state, readExpression) {
          settings.append(.check(expr))
        }
      default:
        state.report("Unknown column setting '\(state.currentToken.literal)'", .unknownSetting, severity: .warning)
      }
      return settings.count > count
    }

    return settings
  }

  private func readDefaultValue(_ state: inout ParserState) -> DefaultValue? {
    switch readValue(&state) {
    case .string(let val)?, .hexColor(let val)?, .identifier(let val)?: return .string(val)
    case .number(let val)?: return .number(val)
    case .boolean(let val)?: return .boolean(val)
    case .expression(let val)?: return .expression(val)
    case .null?: return .null
    case nil: return nil
    }
  }

  private func parseInlineRef(_ state: inout ParserState) -> InlineRef? {
    let refStart = state.currentToken.range.start
    guard let (relOp, isLeftOptional, isRightOptional) = readRelOperator(&state),
      let endpoint = parseEndpoint(&state, isOptional: isRightOptional, expected: "endpoint in ref setting")
    else { return nil }

    let refRange = SourceRange(start: refStart, end: state.previousEndPosition)
    return InlineRef(operator: relOp, endpoint: endpoint, isOptional: isLeftOptional, range: refRange)
  }

  // MARK: - Indexes

  private func parseIndexes(_ state: inout ParserState) -> ([IndexDefinition], DbmlASTNode) {
    let startPos = state.currentToken.range.start
    state.advance() // consume indexes
    _ = openBlock(&state, after: "indexes")

    var indexes: [IndexDefinition] = []
    var astChildren: [DbmlASTNode] = []

    while !state.isAtBlockEnd {
      let idxStart = state.currentToken.range.start
      if let columns = readIndexColumns(&state) {
        let idxSettings = parseIndexSettings(&state)
        let idxRange = SourceRange(start: idxStart, end: state.previousEndPosition)
        indexes.append(IndexDefinition(columns: columns, settings: idxSettings, range: idxRange))
        astChildren.append(DbmlASTNode(kind: .index, range: idxRange))
      } else {
        skipUnexpected(&state)
      }
      state.skipTrivia()
    }
    closeBlock(&state, "indexes block")

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    let ast = DbmlASTNode(kind: .indexes, range: range, children: astChildren)
    return (indexes, ast)
  }

  /// Reads the columns of one index, with or without parentheses: `(id, name)`, `id name`. The names are in one line.
  private func readIndexColumns(_ state: inout ParserState) -> [IndexColumn]? {
    var columns: [IndexColumn] = []
    guard state.currentKind == .leftParen else {
      while let column = readIndexColumn(&state) { columns.append(column) }
      return columns.isEmpty ? nil : columns
    }

    parseList(&state) { state in
      // An expression can have parentheses of its own
      while state.currentKind == .leftParen { state.advance() }
      if let column = readIndexColumn(&state) { columns.append(column) }
      while state.currentKind == .rightParen { state.advance() }
      if state.isAtSortOrder { state.skipElement() }
    }
    return columns
  }

  private func readIndexColumn(_ state: inout ParserState) -> IndexColumn? {
    if state.currentKind == .expressionLiteral {
      return readExpression(&state).map { .expression($0) }
    }
    return readName(&state).map { .column($0) }
  }

  private func parseIndexSettings(_ state: inout ParserState) -> [IndexSetting] {
    var settings: [IndexSetting] = []

    parseSettings(&state) { state in
      let count = settings.count

      switch state.currentKind {
      case .kwUnique:
        settings.append(.unique)
        state.advance()
      case .kwPk:
        settings.append(.pk)
        state.advance()
      case .kwName:
        state.advance()
        if let val = readSetting(&state, readText) {
          settings.append(.name(val))
        }
      case .kwType:
        state.advance()
        if let val = readSetting(&state, readText) {
          settings.append(.type(IndexType(rawValue: val.lowercased()) ?? .btree))
        }
      case .kwNote, .kwNoteLower:
        state.advance()
        if let noteContent = readSetting(&state, parseInlineNoteContent) {
          settings.append(.note(noteContent))
        }
      default:
        break
      }
      return settings.count > count
    }

    return settings
  }

  // MARK: - Enum

  private func parseEnum(_ state: inout ParserState) -> (EnumDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume Enum

    guard let (schema, name) = readDefinitionName(&state, of: "enum", readQualifiedName) else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }
    let alias = readAlias(&state)
    guard openBlock(&state, after: "Enum declaration") else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }

    var values: [EnumValue] = []
    var astChildren: [DbmlASTNode] = []

    while !state.isAtBlockEnd {
      let valStart = state.currentToken.range.start
      if let valName = readName(&state) {
        let valSettings = parseEnumValueSettings(&state)
        let valRange = SourceRange(start: valStart, end: state.previousEndPosition)
        values.append(EnumValue(name: valName, settings: valSettings, range: valRange))
        astChildren.append(DbmlASTNode(kind: .enumValue, range: valRange))
      } else {
        skipUnexpected(&state)
      }
      state.skipTrivia()
    }
    closeBlock(&state, "Enum block")

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    let enumDef = EnumDefinition(schema: schema, name: name, alias: alias, values: values, range: range)
    let ast = DbmlASTNode(kind: .enumDefinition, range: range, children: astChildren)
    return (enumDef, ast)
  }

  private func parseEnumValueSettings(_ state: inout ParserState) -> [EnumValueSetting] {
    var settings: [EnumValueSetting] = []

    parseSettings(&state) { state in
      guard state.currentKind == .kwNote || state.currentKind == .kwNoteLower else { return false }
      state.advance()
      guard let noteContent = readSetting(&state, parseInlineNoteContent) else { return false }
      settings.append(.note(noteContent))
      return true
    }

    return settings
  }

  // MARK: - Ref

  /// Reads a relationship. A block has only one, but the other ones in it are kept too, each with an error.
  private func parseRef(_ state: inout ParserState) -> [RelationshipDefinition] {
    let startPos = state.currentToken.range.start
    state.advance() // consume Ref
    state.skipTrivia()

    let name = readName(&state)
    state.skipTrivia()

    if state.currentKind == .colon {
      state.advance()
      guard let ref = parseRefBody(&state, name: name, startPos: startPos, form: .shortLine) else {
        skipLine(&state)
        return []
      }
      return [ref]
    }

    guard state.currentKind == .leftBrace else {
      if name == nil {
        state.report("Expected Ref definition", .malformedRelationship)
      } else {
        state.report("Expected ':' or '{' after Ref", .expectedToken)
      }
      skipToNextDefinition(&state)
      return []
    }
    state.advance()

    var refs: [RelationshipDefinition] = []
    repeat {
      if let ref = parseRefBody(&state, name: name, startPos: state.currentToken.range.start, form: .longBlock) {
        if !refs.isEmpty {
          state.report("Expected only one relationship in a Ref block", .malformedRelationship, at: ref.range)
        }
        refs.append(ref)
      } else {
        skipLine(&state)
      }
      state.skipTrivia()
    } while !state.isAtBlockEnd
    closeBlock(&state, "Ref block")

    if let ref = refs.first {
      refs[0] = RelationshipDefinition(
        name: ref.name, form: ref.form,
        leftEndpoint: ref.leftEndpoint, rightEndpoint: ref.rightEndpoint,
        operator: ref.operator, settings: ref.settings,
        range: SourceRange(start: startPos, end: state.previousEndPosition)
      )
    }
    return refs
  }

  /// Reads the relationship behind the colon or in the braces: `posts.user_id > users.id [delete: cascade]`.
  private func parseRefBody(
    _ state: inout ParserState, name: String?, startPos: SourcePosition, form: RelationshipForm
  ) -> RelationshipDefinition? {
    guard let left = parseEndpoint(&state, isOptional: false, expected: "endpoint in Ref definition"),
      let (relOperator, isLeftOptional, isRightOptional) = readRelOperator(&state),
      let rightEndpoint = parseEndpoint(&state, isOptional: isRightOptional, expected: "right endpoint in Ref definition")
    else { return nil }

    let leftEndpoint = RelEndpoint(
      schema: left.schema, table: left.table, columns: left.columns, isOptional: isLeftOptional, range: left.range
    )
    let refSettings = parseRefSettings(&state)

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    return RelationshipDefinition(
      name: name, form: form,
      leftEndpoint: leftEndpoint, rightEndpoint: rightEndpoint,
      operator: relOperator, settings: refSettings, range: range
    )
  }

  /// Reads `<`, `>`, `-` or `<>`. A `?` on one of its sides makes this side optional.
  private func readRelOperator(_ state: inout ParserState) -> (RelOperator, isLeftOptional: Bool, isRightOptional: Bool)? {
    state.skipTrivia()
    let isLeftOptional = state.currentKind == .questionMark
    if isLeftOptional { state.advance() }

    let relOperator: RelOperator
    switch state.currentKind {
    case .lessThan: relOperator = .oneToMany
    case .greaterThan: relOperator = .manyToOne
    case .dash: relOperator = .oneToOne
    case .manyToMany: relOperator = .manyToMany
    default:
      state.report("Expected relationship operator (<, >, -, <>)", .malformedRelationship)
      return nil
    }
    state.advance()

    let isRightOptional = state.currentKind == .questionMark
    if isRightOptional { state.advance() }
    return (relOperator, isLeftOptional, isRightOptional)
  }

  /// Reads one side of a relationship: `users.id`, `core.users.id`, `users.(id, name)`. In a table, `id` alone is one of its columns.
  private func parseEndpoint(_ state: inout ParserState, isOptional: Bool, expected: String) -> RelEndpoint? {
    state.skipTrivia()
    let epStart = state.currentToken.range.start
    var names = readNames(&state)
    if names.isEmpty {
      state.report("Expected \(expected)", .malformedRelationship)
      return nil
    }

    var columns: [String] = []
    if state.currentKind == .dot && state.kind(at: state.position + 1) == .leftParen {
      state.advance()
      columns = readColumnNames(&state)
    } else if names.count > 1 {
      columns = [names.removeLast()]
    } else if let table = state.table {
      columns = names
      names = [table.schema, table.name].compactMap { $0 }
    }

    let epRange = SourceRange(start: epStart, end: state.previousEndPosition)
    if columns.isEmpty || names.count > 2 {
      state.report("Expected 'table.column' or 'schema.table.column'", .malformedRelationship, at: epRange)
    }
    guard let table = names.last, names.count <= 2 else { return nil }
    return RelEndpoint(
      schema: names.count == 2 ? names[0] : nil, table: table, columns: columns, isOptional: isOptional, range: epRange
    )
  }

  private func parseRefSettings(_ state: inout ParserState) -> [RelSetting] {
    var settings: [RelSetting] = []

    parseSettings(&state) { state in
      let key = state.currentKind
      guard key == .kwDelete || key == .kwUpdate else { return false }
      state.advance()
      guard let action = readSetting(&state, readReferentialAction) else { return false }
      settings.append(key == .kwDelete ? .onDelete(action) : .onUpdate(action))
      return true
    }

    return settings
  }

  private func readReferentialAction(_ state: inout ParserState) -> ReferentialAction? {
    let token = state.currentToken
    state.advance()
    state.skipTrivia()

    switch (token.kind, state.currentKind) {
    case (.kwCascade, _):
      return .cascade
    case (.kwRestrict, _):
      return .restrict
    case (.kwNo, .kwAction):
      state.advance()
      return .noAction
    case (.kwNo, _):
      return .noAction
    case (.kwSet, .nullLiteral):
      state.advance()
      return .setNull
    case (.kwSet, .kwDefault):
      state.advance()
      return .setDefault
    default:
      state.report("Invalid referential action '\(token.literal)'", .invalidReferentialAction, at: token.range)
      skipSetting(&state)
      return .cascade
    }
  }

  // MARK: - TableGroup

  private func parseTableGroup(_ state: inout ParserState) -> (TableGroupDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume TableGroup

    guard let groupName = readDefinitionName(&state, of: "TableGroup", readName) else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }

    var groupSettings: [TableGroupSetting] = []
    var groupNote: NoteContent?
    parseSettings(&state) { state in
      switch state.currentKind {
      case .kwColor:
        state.advance()
        guard let val = readSetting(&state, readText) else { return false }
        groupSettings.append(.color(val))
      case .kwNote, .kwNoteLower:
        state.advance()
        guard let noteContent = readSetting(&state, parseInlineNoteContent) else { return false }
        groupNote = noteContent
      default:
        return false
      }
      return true
    }

    guard openBlock(&state, after: "TableGroup declaration") else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }

    var tables: [TableReference] = []

    while !state.isAtBlockEnd {
      let refStart = state.currentToken.range.start
      if state.blockPart == .kwNote {
        state.advance()
        groupNote = parseNote(&state) ?? groupNote
      } else if let (refSchema, refName) = readQualifiedName(&state) {
        let refRange = SourceRange(start: refStart, end: state.previousEndPosition)
        tables.append(TableReference(schema: refSchema, name: refName, range: refRange))
      } else {
        skipUnexpected(&state)
      }
      state.skipTrivia()
    }
    closeBlock(&state, "TableGroup block")

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    let group = TableGroupDefinition(
      name: groupName, settings: groupSettings,
      tables: tables, note: groupNote, range: range
    )
    let ast = DbmlASTNode(kind: .tableGroup, range: range)
    return (group, ast)
  }

  // MARK: - TablePartial

  private func parseTablePartial(_ state: inout ParserState) -> (TablePartialDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume TablePartial

    guard let partialName = readDefinitionName(&state, of: "TablePartial", readName) else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }
    let partialSettings = parseTableSettings(&state)
    guard openBlock(&state, after: "TablePartial declaration") else {
      skipToNextDefinition(&state)
      return (nil, nil)
    }
    state.table = (nil, partialName)
    let body = parseTableBody(&state, isPartial: true)
    state.table = nil
    closeBlock(&state, "TablePartial block")

    let range = SourceRange(start: startPos, end: state.previousEndPosition)
    let partial = TablePartialDefinition(
      name: partialName, settings: partialSettings,
      columns: body.columns, indexes: body.indexes, checkConstraints: body.checkConstraints,
      note: body.note ?? note(in: partialSettings), range: range
    )
    let ast = DbmlASTNode(kind: .tablePartial, range: range, children: body.astChildren)
    return (partial, ast)
  }

  // MARK: - Records

  /// Reads the values of a table. A block outside of the table has its name: `Records users(id, name) { … }`.
  private func parseRecordBlock(_ state: inout ParserState, isInTable: Bool) -> RecordBlock? {
    let blockStart = state.currentToken.range.start
    state.advance() // consume Records
    state.skipTrivia()

    var table: TableReference?
    if !isInTable {
      let tableStart = state.currentToken.range.start
      guard let (schema, name) = readDefinitionName(&state, of: "table", readQualifiedName) else {
        skipToNextDefinition(&state)
        return nil
      }
      table = TableReference(schema: schema, name: name, range: SourceRange(start: tableStart, end: state.previousEndPosition))
      state.skipTrivia()
    }
    let columns = state.currentKind == .leftParen ? readColumnNames(&state) : nil
    parseSettings(&state) { _ in false } // [example]
    guard openBlock(&state, after: "Records") else {
      if isInTable { skipLine(&state) } else { skipToNextDefinition(&state) }
      return nil
    }

    var rows: [RecordRow] = []
    while !state.isAtBlockEnd {
      let row = parseRecordRow(&state)
      rows.append(row)
      let expected = columns?.count ?? rows[0].values.count
      if row.values.count != expected {
        state.report("Record row has \(row.values.count) values, expected \(expected)", .raggedRecords, severity: .warning, at: row.range)
      }
      state.skipTrivia()
    }
    closeBlock(&state, "Records block")

    return RecordBlock(table: table, columns: columns, rows: rows, range: SourceRange(start: blockStart, end: state.previousEndPosition))
  }

  /// Reads the values of one line. A field without a value is null.
  private func parseRecordRow(_ state: inout ParserState) -> RecordRow {
    let rowStart = state.currentToken.range.start
    var values: [RecordValue] = []

    while true {
      values.append(readRecordValue(&state) ?? .null)
      while !state.isAtFieldEnd { skipUnexpected(&state) }
      guard state.currentKind == .comma else { break }
      state.advance()
    }

    return RecordRow(values: values, range: SourceRange(start: rowStart, end: state.previousEndPosition))
  }

  /// Reads a value. A word without quotes is one only with the enum in front of it: `Status.active`.
  private func readRecordValue(_ state: inout ParserState) -> RecordValue? {
    let isWord = state.currentKind.isWord && state.kind(at: state.position + 1) != .dot
    if isWord || state.isAtFieldEnd || state.currentKind == .hexColorLiteral { return nil }

    switch readValue(&state) {
    case .string(let val)?, .hexColor(let val)?, .identifier(let val)?: return .string(val)
    case .number(let val)?: return .number(val)
    case .boolean(let val)?: return .boolean(val)
    case .expression(let val)?: return .expression(val)
    case .null?, nil: return .null
    }
  }

  // MARK: - Notes

  /// Reads a note outside of all blocks. It can have a name: `Note reminder { 'text' }`.
  private func parseFileNote(_ state: inout ParserState) -> NoteContent? {
    state.advance() // consume Note
    state.skipTrivia()

    let name = readName(&state)
    parseSettings(&state) { _ in false }
    guard state.currentKind == .colon || state.currentKind == .leftBrace else {
      state.report("Expected ':' or '{' after Note", .expectedToken)
      skipToNextDefinition(&state)
      return nil
    }
    return parseNote(&state, name: name)
  }

  /// Reads a note from its colon or brace on: `: 'text'`, `{ 'text' }`.
  private func parseNote(_ state: inout ParserState, name: String? = nil) -> NoteContent? {
    state.skipTrivia()
    let noteStart = state.currentToken.range.start
    let isBlock = state.currentKind == .leftBrace
    state.advance()
    state.skipTrivia()

    let isMultiLine = state.currentKind == .multiLineString
    let val = isBlock && state.isAtBlockEnd ? "" : readText(&state)
    if isBlock {
      state.skipTrivia()
      while !state.isAtBlockEnd {
        skipUnexpected(&state)
        state.skipTrivia()
      }
      closeBlock(&state, "Note block")
    }

    let noteRange = SourceRange(start: noteStart, end: state.previousEndPosition)
    let style: NoteStyle = isBlock ? .standaloneBlock : isMultiLine ? .multiLine : .standaloneShort
    return val.map { NoteContent(name: name, text: $0, style: style, range: noteRange) }
  }

  private func parseInlineNoteContent(_ state: inout ParserState) -> NoteContent? {
    let noteStart = state.currentToken.range.start
    let val = readText(&state)
    let noteRange = SourceRange(start: noteStart, end: state.previousEndPosition)
    return val.map { NoteContent(text: $0, style: .inlineSetting, range: noteRange) }
  }

  // MARK: - Blocks

  /// Goes behind the `{` of a block.
  private func openBlock(_ state: inout ParserState, after text: String) -> Bool {
    state.skipTrivia()
    guard state.currentKind == .leftBrace else {
      state.report("Expected '{' after \(text)", .expectedToken)
      return false
    }
    state.advance()
    state.skipTrivia()
    return true
  }

  /// Goes behind the `}` of a block. A block without one ends at the next definition.
  private func closeBlock(_ state: inout ParserState, _ name: String) {
    if state.currentKind == .rightBrace {
      state.advance()
    } else {
      state.report("Expected '}' to close \(name)", .unclosedBlock)
    }
  }

  // MARK: - Lists

  /// Reads the settings in brackets, if there are some.
  ///
  /// - Parameter readSetting: Reads one setting, or returns `false`. Then the rest of this setting is left out.
  private func parseSettings(_ state: inout ParserState, _ readSetting: (inout ParserState) -> Bool) {
    state.skipTrivia()
    guard state.currentKind == .leftBracket else { return }
    parseList(&state) { state in
      if !readSetting(&state) { skipSetting(&state) }
    }
  }

  /// Reads a list in brackets or parentheses, with a comma between its parts. If the closing bracket is missing, the list ends
  /// where the text makes this clear, so that it takes nothing from the text behind it.
  private func parseList(_ state: inout ParserState, _ readPart: (inout ParserState) -> Void) {
    let isInBrackets = state.currentKind == .leftBracket
    let closing = state.closingPosition
    let outerLimit = state.limit
    state.limit = closing ?? state.endOfOpenList
    state.advance()
    state.skipTrivia()

    while state.currentKind != .eof {
      let start = state.position
      readPart(&state)
      state.skipTrivia()
      if state.currentKind == .comma {
        state.advance()
      } else if state.position > start && (state.currentKind.isName || state.currentKind == .expressionLiteral) {
        state.report("Expected ',' between \(isInBrackets ? "settings" : "names")", .missingSeparator)
      } else if state.currentKind != .eof {
        skipUnexpected(&state)
      }
      state.skipTrivia()
    }

    state.limit = outerLimit
    if closing != nil {
      state.advance()
    } else {
      state.report("Expected '\(isInBrackets ? "]" : ")")'", .unclosedBlock)
    }
  }

  /// Reads the colon and the value of a setting.
  private func readSetting<Value>(_ state: inout ParserState, _ readValue: (inout ParserState) -> Value?) -> Value? {
    state.skipTrivia()
    guard state.currentKind == .colon else {
      state.report("Expected ':' after the name of a setting", .expectedToken)
      return nil
    }
    state.advance()
    state.skipTrivia()
    guard state.currentKind != .comma && state.currentKind != .rightBrace && state.currentKind != .eof else {
      state.report("Expected a value after ':'", .expectedToken)
      return nil
    }
    return readValue(&state)
  }

  /// Reads names in parentheses: `(id, name)`.
  private func readColumnNames(_ state: inout ParserState) -> [String] {
    var columns: [String] = []
    parseList(&state) { state in
      if let name = readName(&state) { columns.append(name) }
    }
    return columns
  }

  // MARK: - Names

  /// Reads the name of a definition, or reports that it is missing.
  private func readDefinitionName<Name>(_ state: inout ParserState, of kind: String, _ read: (inout ParserState) -> Name?) -> Name? {
    state.skipTrivia()
    if let name = read(&state) { return name }
    state.report("Expected \(kind) name", .expectedToken)
    return nil
  }

  /// Reads the name behind `as`.
  private func readAlias(_ state: inout ParserState) -> String? {
    state.skipTrivia()
    guard state.currentKind == .kwAs else { return nil }
    state.advance()
    state.skipTrivia()
    return readName(&state)
  }

  /// Reads a name that can have a schema: `users`, `core.users`.
  private func readQualifiedName(_ state: inout ParserState) -> (schema: String?, name: String)? {
    guard let first = readName(&state) else { return nil }
    guard state.currentKind == .dot && state.kind(at: state.position + 1).isName else { return (nil, first) }
    state.advance()
    return readName(&state).map { (first, $0) }
  }

  /// Reads all names with a dot between them: `core.users.id`.
  private func readNames(_ state: inout ParserState) -> [String] {
    guard let first = readName(&state) else { return [] }
    var names = [first]
    while state.currentKind == .dot && state.kind(at: state.position + 1).isName {
      state.advance()
      if let name = readName(&state) { names.append(name) }
    }
    return names
  }

  /// Reads a word or a name in double quotes. Keywords can be names too. The next definition is no name.
  private func readName(_ state: inout ParserState) -> String? {
    guard let name = state.currentToken.name, state.currentKind != .eof, !state.isAtNextDefinition else { return nil }
    state.advance()
    return name
  }

  // MARK: - Values

  /// Reads a value. Of names with a dot between them it is the last one: `Status.active`.
  private func readValue(_ state: inout ParserState) -> DbmlValue? {
    let token = state.currentToken
    switch state.currentKind {
    case .stringLiteral, .multiLineString:
      state.advance()
      return .string(token.stringValue ?? token.literal)
    case .quotedIdentifier where state.kind(at: state.position + 1) != .dot:
      state.advance()
      return .string(token.stringValue ?? token.literal)
    case .hexColorLiteral:
      state.advance()
      return .hexColor(token.literal)
    case .integerLiteral, .decimalLiteral, .dash, .plus:
      return readNumber(&state).map { .number($0) }
    case .boolLiteral:
      state.advance()
      return .boolean(token.stringValue == "true")
    case .nullLiteral:
      state.advance()
      return .null
    case .expressionLiteral:
      return readExpression(&state).map { .expression($0) }
    case .unknown: // The lexer has reported it
      state.advance()
      return .identifier(token.literal)
    default:
      if let name = readNames(&state).last { return .identifier(name) }
      state.reportUnexpected()
      return nil
    }
  }

  /// Reads a number with its signs: `-5`, `+0.5`.
  private func readNumber(_ state: inout ParserState) -> Double? {
    var sign = 1.0
    while state.currentKind == .dash || state.currentKind == .plus {
      if state.currentKind == .dash { sign = -sign }
      state.advance()
    }
    guard state.currentKind == .integerLiteral || state.currentKind == .decimalLiteral else {
      state.reportUnexpected()
      return nil
    }
    let number = Double(state.currentToken.literal) ?? 0
    state.advance()
    return sign * number
  }

  private func readExpression(_ state: inout ParserState) -> String? {
    guard state.currentKind == .expressionLiteral else {
      state.reportUnexpected()
      return nil
    }
    let expr = state.currentToken.stringValue ?? state.currentToken.literal
    state.advance()
    return expr
  }

  /// Reads a text in any kind of quotes, or a word or a number without them.
  private func readText(_ state: inout ParserState) -> String? {
    switch state.currentKind {
    case .stringLiteral, .multiLineString, .expressionLiteral, .integerLiteral, .decimalLiteral, .hexColorLiteral, .unknown:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return val
    default:
      if let name = readName(&state) { return name }
      state.reportUnexpected()
      return nil
    }
  }

  // MARK: - Recovery

  /// Goes to the end of a setting that is not read.
  private func skipSetting(_ state: inout ParserState) {
    while state.currentKind != .comma && state.currentKind != .eof {
      state.skipElement()
    }
  }

  /// Reports a token that does not fit here, and goes behind it. If it is a bracket, everything in the brackets is left out.
  private func skipUnexpected(_ state: inout ParserState) {
    state.reportUnexpected()
    state.skipElement()
  }

  /// Goes to the end of the line, the block or the text.
  private func skipLine(_ state: inout ParserState) {
    while ![.newline, .rightBrace, .eof].contains(state.currentKind) && !state.isAtNextDefinition {
      state.skipElement()
    }
  }

  /// Goes behind a definition that is not read: behind the line where its block ends, or to the next definition.
  private func skipToNextDefinition(_ state: inout ParserState) {
    var isBehindBlock = false
    while state.currentKind != .eof && !state.isAtNextDefinition && !(state.isAtLineStart && state.blockPart == .kwNote) {
      if isBehindBlock && (state.currentKind == .newline || state.isAtDefinition) { return }
      if state.currentKind == .leftBrace && state.closingPosition != nil { isBehindBlock = true }
      state.skipElement()
    }
  }
}

// MARK: - Table Body

/// What the body of a table or of a partial has.
private struct TableBody {
  var columns: [ColumnDefinition] = []
  var partialInjections: [PartialInjection] = []
  var indexes: [IndexDefinition] = []
  var checkConstraints: [CheckConstraint] = []
  var records: RecordBlock?
  var note: NoteContent?
  var astChildren: [DbmlASTNode] = []

  mutating func append(_ check: CheckConstraint) {
    checkConstraints.append(check)
    astChildren.append(DbmlASTNode(kind: .checkConstraint, range: check.range))
  }
}

// MARK: - Names

private extension DbmlTokenKind {
  /// Whether it is a word without quotes: an identifier or a keyword. `true`, `false` and `null` are values.
  var isWord: Bool {
    switch self {
    case .identifier, .kwProject, .kwTable, .kwEnum, .kwRef, .kwTableGroup, .kwTablePartial,
        .kwNote, .kwIndexes, .kwChecks, .kwRecords,
        .kwAs, .kwNot, .kwUnique, .kwPk, .kwPrimary, .kwKey,
        .kwIncrement, .kwDefault, .kwRefLower, .kwNoteLower, .kwType, .kwName,
        .kwCascade, .kwRestrict, .kwSet, .kwNo, .kwAction, .kwDelete, .kwUpdate,
        .kwHeadercolor, .kwColor, .kwBtree, .kwHash, .kwCheck:
      return true
    default:
      return false
    }
  }

  /// Whether it can be the name of a table, a column and so on.
  var isName: Bool {
    isWord || self == .quotedIdentifier || self == .boolLiteral || self == .nullLiteral
  }

  /// Whether it only divides the parts. The lexer has no tokens for spaces.
  var isTrivia: Bool {
    self == .newline
  }
}

private extension DbmlToken {
  var name: String? {
    guard kind.isName else { return nil }
    return kind == .quotedIdentifier ? stringValue ?? literal : literal
  }
}

// MARK: - Parser State

private struct ParserState {
  /// All tokens without the comments. One over several lines is a line break here.
  let tokens: [DbmlToken]
  let source: String
  var position: Int = 0
  /// The end of the part that is read now. A list ends at its closing bracket.
  var limit: Int
  var diagnostics: DiagnosticCollection
  /// The end of the last token that was read, without line breaks and comments.
  var previousEndPosition: SourcePosition
  /// The table or the partial whose body is read now.
  var table: (schema: String?, name: String)?
  /// The last line with a token that does not fit. There is one message for each line.
  private(set) var unexpectedLine: Int?
  /// The positions of the closing brackets, by the position of the open one.
  private let closings: [Int: Int]

  /// The names of all `TablePartial` definitions. A table can use one that comes later in the text.
  lazy var partialNames: Set<String> = Set(
    tokens.indices.filter { tokens[$0].kind == .kwTablePartial }
      .compactMap { tokens[($0 + 1)...].first { !$0.kind.isTrivia }?.name }
  )

  init(tokens: [DbmlToken], source: String, diagnostics: DiagnosticCollection) {
    let tokens = tokens.compactMap { token in
      guard token.kind == .comment else { return token }
      return token.range.end.line > token.range.start.line ? DbmlToken(kind: .newline, literal: token.literal, range: token.range) : nil
    }
    self.tokens = tokens
    self.source = source
    self.limit = tokens.count - 1
    self.diagnostics = diagnostics
    self.previousEndPosition = SourcePosition.zero
    self.closings = ParserState.closings(in: tokens)
  }

  // MARK: Tokens

  var currentToken: DbmlToken {
    tokens[position]
  }

  var currentKind: DbmlTokenKind {
    kind(at: position)
  }

  /// The kind of a token at or behind the current one. From the limit on it is `eof`.
  func kind(at index: Int) -> DbmlTokenKind {
    index < limit ? tokens[index].kind : .eof
  }

  /// The next token that is no line break and no comment.
  private func next(after index: Int) -> Int {
    var next = index + 1
    while kind(at: next).isTrivia { next += 1 }
    return next
  }

  mutating func advance() {
    guard position < limit else { return }
    if !currentKind.isTrivia { previousEndPosition = currentToken.range.end }
    position += 1
  }

  mutating func skipTrivia() {
    while currentKind.isTrivia { position += 1 }
  }

  /// Goes behind this token. If it is an open bracket, goes behind the closing one.
  mutating func skipElement() {
    if let closingPosition { position = closingPosition }
    advance()
  }

  /// Whether there is a space, a line break or a comment in front of this token.
  var hasSpaceBefore: Bool {
    guard position > 0 else { return false }
    let previous = tokens[position - 1]
    return previous.kind.isTrivia || previous.range.end.offset < currentToken.range.start.offset
  }

  // MARK: Diagnostics

  mutating func report(_ message: String, _ code: DbmlDiagnosticCode, severity: Severity = .error, at range: SourceRange? = nil) {
    diagnostics.append(Diagnostic(severity: severity, message: message, range: range ?? currentToken.range, code: code.rawValue))
  }

  /// Reports a token that does not fit here, if its line has no such message yet. The lexer has reported unknown ones.
  mutating func reportUnexpected() {
    let line = currentToken.range.start.line
    if line != unexpectedLine && currentToken.kind != .unknown {
      let token = switch currentToken.kind {
      case .eof: "end of the text"
      case .newline: "end of the line"
      default: "token '\(currentToken.literal)'"
      }
      report("Unexpected \(token)", .unexpectedToken)
    }
    unexpectedLine = line
  }

  // MARK: Blocks

  var isAtLineStart: Bool {
    position == 0 || tokens[position - 1].kind == .newline
  }

  /// Whether a definition begins here: its keyword, and in the same line its name, and then `{`, or `:` for a relationship.
  var isAtDefinition: Bool {
    let isRef = currentKind == .kwRef || currentKind == .kwRefLower
    guard isRef || [.kwProject, .kwTable, .kwEnum, .kwTableGroup, .kwTablePartial, .kwNote, .kwNoteLower, .kwRecords].contains(currentKind)
    else { return false }

    var end = position + 1
    let hasName = kind(at: end).isName
    if hasName {
      end += 1
      while kind(at: end) == .dot && kind(at: end + 1).isName { end += 2 }
      if kind(at: end) == .kwAs && kind(at: end + 1).isName { end += 2 }
    }
    if kind(at: end) == .leftParen, let closing = closings[end] { end = closing + 1 }
    if kind(at: end) == .leftBracket, let closing = closings[end] { end = closing + 1 }

    let isBlock = kind(at: next(after: end - 1)) == .leftBrace
    return isRef ? isBlock || kind(at: end) == .colon : isBlock && (hasName || currentKind == .kwProject)
  }

  /// Whether the next definition begins here, in a new line. Then the text in front of it has ended, also if its `}` is missing.
  var isAtNextDefinition: Bool {
    isAtLineStart && isAtDefinition
  }

  var isAtBlockEnd: Bool {
    currentKind == .rightBrace || currentKind == .eof || isAtNextDefinition
  }

  /// The keyword here, if it begins a part of a body, like `indexes {` or `Note:`. Else it is a name, for example of a column.
  var blockPart: DbmlTokenKind? {
    switch currentKind {
    case .kwNote, .kwNoteLower:
      return [.colon, .leftBrace].contains(kind(at: next(after: position))) ? .kwNote : nil
    case .kwIndexes, .kwChecks:
      return kind(at: next(after: position)) == .leftBrace ? currentKind : nil
    case .kwRecords:
      return [.leftBrace, .leftParen, .leftBracket].contains(kind(at: next(after: position))) ? .kwRecords : nil
    default:
      return nil
    }
  }

  /// Whether a value in the line of a record ends here.
  var isAtFieldEnd: Bool {
    [.comma, .newline, .rightBrace, .eof].contains(currentKind)
  }

  // MARK: Brackets

  /// Where the bracket here is closed.
  var closingPosition: Int? {
    closings[position].flatMap { $0 < limit ? $0 : nil }
  }

  /// Whether the brackets of an array begin here: `[]` or `[3]`. The ones of settings have a space in front or a word inside.
  var isAtArrayBrackets: Bool {
    guard currentKind == .leftBracket, !hasSpaceBefore, let closingPosition else { return false }
    return closingPosition == position + 1 || (closingPosition == position + 2 && kind(at: position + 1) == .integerLiteral)
  }

  /// Whether the order of an index column is here: `[asc]` or `[desc]`.
  var isAtSortOrder: Bool {
    currentKind == .leftBracket && closingPosition == position + 2 && ["asc", "desc"].contains(tokens[position + 1].literal.lowercased())
  }

  /// Where the list here ends, if its closing bracket is missing: at the next bracket, or at the end of a line, if the list
  /// does not go on in the next one.
  var endOfOpenList: Int {
    let isInBrackets = currentKind == .leftBracket
    var last = position
    var end = position + 1
    while end < limit {
      switch tokens[end].kind {
      case .leftBracket, .rightBracket, .leftBrace, .rightBrace, .rightParen:
        return end
      case .leftParen, .lessThan, .greaterThan, .dash, .manyToMany, .questionMark, .colon:
        guard isInBrackets else { return end }
        end = closings[end] ?? end
        last = end
      case .newline:
        let nextPart = next(after: end)
        guard last == position || tokens[last].kind == .comma, isListPart(at: nextPart) else { return end }
        end = nextPart - 1
      default:
        last = end
      }
      end += 1
    }
    return limit
  }

  /// Whether a line begins like a part of a list: `note: 'text'`, `pk,`, `not null`. A column has two words: `name varchar`.
  private func isListPart(at index: Int) -> Bool {
    let words = (kind(at: index), kind(at: index + 1))
    guard words.0.isName else { return false }
    return words == (.kwNot, .nullLiteral) || words == (.kwPrimary, .kwKey)
      || [.colon, .comma, .newline, .eof].contains(words.1)
  }

  /// Finds the closing bracket of each open one. A brace, or the next `[`, shows that the closing one is missing.
  private static func closings(in tokens: [DbmlToken]) -> [Int: Int] {
    var closings: [Int: Int] = [:]
    var open: [Int] = []
    var isInList = false // Whether there is an open `[` behind the last brace

    for (index, token) in tokens.enumerated() {
      switch token.kind {
      case .leftParen:
        open.append(index)
      case .leftBracket:
        while isInList, let last = open.popLast() { isInList = tokens[last].kind != .leftBracket }
        open.append(index)
        isInList = true
      case .rightBracket:
        while isInList, let last = open.popLast() {
          isInList = tokens[last].kind != .leftBracket
          if !isInList { closings[last] = index }
        }
      case .rightParen:
        if let last = open.last, tokens[last].kind == .leftBracket, open.count > 1, tokens[open[open.count - 2]].kind == .leftParen {
          open.removeLast()
          isInList = false
        }
        if let last = open.last, tokens[last].kind == .leftParen {
          closings[last] = index
          open.removeLast()
        }
      case .leftBrace, .rightBrace:
        while let last = open.last, tokens[last].kind != .leftBrace { open.removeLast() }
        isInList = false
        if token.kind == .leftBrace {
          open.append(index)
        } else if let last = open.popLast() {
          closings[last] = index
        }
      default:
        break
      }
    }
    return closings
  }
}
