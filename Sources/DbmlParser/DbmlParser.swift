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
    var seenTableNames = Set<String>()
    var seenEnumNames = Set<String>()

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
          let qualName = table.schema.map { "\($0).\(table.name)" } ?? table.name
          if seenTableNames.contains(qualName) {
            state.diagnostics.append(Diagnostic.warning(
              "Duplicate table definition '\(qualName)'",
              at: table.range,
              code: DbmlDiagnosticCode.duplicateDefinition.rawValue
            ))
          }
          seenTableNames.insert(qualName)
          tables.append(table)
          // Collect inline refs from columns
          for col in table.columns {
            for setting in col.settings {
              if case .ref(let inlineRef) = setting {
                let fromEndpoint = RelEndpoint(
                  schema: table.schema, table: table.name,
                  columns: [col.name], range: col.range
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
          let qualName = enumDef.schema.map { "\($0).\(enumDef.name)" } ?? enumDef.name
          if seenEnumNames.contains(qualName) {
            state.diagnostics.append(Diagnostic.warning(
              "Duplicate enum definition '\(qualName)'",
              at: enumDef.range,
              code: DbmlDiagnosticCode.duplicateDefinition.rawValue
            ))
          }
          seenEnumNames.insert(qualName)
          enums.append(enumDef)
        }
        if let node = node { astChildren.append(node) }

      case .kwRef:
        let (refDef, node) = parseRef(&state)
        if let refDef = refDef {
          refs.append(refDef)
        }
        if let node = node { astChildren.append(node) }

      case .kwTableGroup:
        let (group, node) = parseTableGroup(&state)
        if let group = group {
          tableGroups.append(group)
        }
        if let node = node { astChildren.append(node) }

      case .kwTablePartial:
        let (partial, node) = parseTablePartial(&state)
        if let partial = partial {
          tablePartials.append(partial)
        }
        if let node = node { astChildren.append(node) }

      case .kwNote, .kwNoteLower:
        let noteStart = state.currentToken.range.start
        state.advance()
        if let fileNote = parseNote(&state) {
          notes.append(fileNote)
          let noteRange = SourceRange(start: noteStart, end: state.previousEndPosition)
          astChildren.append(DbmlASTNode(kind: .note, range: noteRange))
        }

      default:
        state.diagnostics.append(Diagnostic.error(
          "Unexpected token '\(state.currentToken.literal)'",
          at: state.currentToken.range,
          code: DbmlDiagnosticCode.unexpectedToken.rawValue
        ))
        skipToNextTopLevel(&state)
      }
    }

    let docEnd = state.currentToken.range.end
    let docRange = SourceRange(start: docStart, end: docEnd)
    let ast = DbmlASTNode(kind: .document, range: docRange, children: astChildren)

    // Last project wins (AC-PRJ-009)
    let finalProject = projects.last
    if projects.count > 1 {
      for p in projects.dropLast() {
        state.diagnostics.append(Diagnostic.warning(
          "Duplicate Project definition",
          at: p.range,
          code: DbmlDiagnosticCode.duplicateDefinition.rawValue
        ))
      }
    }

    let schema = DbmlSchema(
      project: finalProject,
      tables: tables,
      enums: enums,
      relationships: refs,
      tableGroups: tableGroups,
      tablePartials: tablePartials,
      notes: notes
    )

    return (schema, ast)
  }

  // MARK: - Project

  private func parseProject(_ state: inout ParserState) -> (ProjectDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume Project
    state.skipTrivia()

    var name: String?
    if state.currentKind == .identifier || state.currentKind == .quotedIdentifier {
      name = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      state.skipTrivia()
    }

    guard state.currentKind == .leftBrace else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '{' after Project",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      return (nil, nil)
    }
    state.advance()
    state.skipTrivia()

    var settings: [ProjectSetting] = []
    var note: NoteContent?

    while state.currentKind != .rightBrace && state.currentKind != .eof {
      if state.currentKind == .kwNote || state.currentKind == .kwNoteLower {
        state.advance()
        if let parsedNote = parseNote(&state) {
          note = parsedNote
        }
      } else if state.currentKind == .identifier || isSettingKeyword(state.currentKind) {
        let settingStart = state.currentToken.range.start
        let key = state.currentToken.literal
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let value = readSettingDbmlValue(&state)
          let settingEnd = state.previousEndPosition
          let settingRange = SourceRange(start: settingStart, end: settingEnd)
          settings.append(ProjectSetting(key: key, value: value, range: settingRange))
        }
      } else {
        state.advance()
      }
      state.skipTrivia()
    }

    let endPos: SourcePosition
    if state.currentKind == .rightBrace {
      state.advance()
      endPos = state.previousEndPosition
    } else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '}' to close Project block",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.unclosedBlock.rawValue
      ))
      endPos = state.currentToken.range.start
    }

    let range = SourceRange(start: startPos, end: endPos)
    let project = ProjectDefinition(name: name, settings: settings, note: note, range: range)
    let ast = DbmlASTNode(kind: .project, range: range)
    return (project, ast)
  }

  // MARK: - Table

  private func parseTable(_ state: inout ParserState) -> (TableDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume Table
    state.skipTrivia()

    var schema: String?
    var name: String

    guard let firstName = readName(&state) else {
      state.diagnostics.append(Diagnostic.error(
        "Expected table name",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }

    name = firstName
    state.skipTrivia()

    if state.currentKind == .dot {
      state.advance()
      state.skipTrivia()
      if let tableName = readName(&state) {
        schema = firstName
        name = tableName
        state.skipTrivia()
      }
    }

    var alias: String?
    if state.currentKind == .kwAs {
      state.advance()
      state.skipTrivia()
      alias = readName(&state)
      state.skipTrivia()
    }

    var tableSettings: [TableSetting] = []
    if state.currentKind == .leftBracket {
      tableSettings = parseTableSettings(&state)
      state.skipTrivia()
    }

    guard state.currentKind == .leftBrace else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '{' after Table declaration",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }
    state.advance()
    state.skipTrivia()

    var columns: [ColumnDefinition] = []
    var indexes: [IndexDefinition] = []
    var partialInjections: [PartialInjection] = []
    var checkConstraints: [CheckConstraint] = []
    var records: RecordBlock?
    var astChildren: [DbmlASTNode] = []
    var tableNote: NoteContent?

    // Extract note from table settings
    for s in tableSettings {
      if s.key == "note" {
        if case .string(let noteText) = s.value {
          tableNote = NoteContent(text: noteText, style: .inlineSetting, range: s.range)
        }
      }
    }

    // Parse table body
    while state.currentKind != .rightBrace && state.currentKind != .eof {
      if state.currentKind == .kwIndexes {
        let (parsedIndexes, indexNode) = parseIndexes(&state)
        indexes.append(contentsOf: parsedIndexes)
        if let node = indexNode {
          astChildren.append(node)
        }
      } else if state.currentKind == .kwNote || state.currentKind == .kwNoteLower {
        state.advance()
        if let parsedNote = parseNote(&state) {
          tableNote = parsedNote
        }
      } else if state.currentKind == .kwRecords {
        if let recordBlock = parseRecordBlock(&state) {
          records = recordBlock
          astChildren.append(DbmlASTNode(kind: .record, range: recordBlock.range))
        }
      } else if state.currentKind == .tilde {
        let injStart = state.currentToken.range.start
        state.advance()
        state.skipTrivia()
        if let pName = readName(&state) {
          let injEnd = state.previousEndPosition
          let injRange = SourceRange(start: injStart, end: injEnd)
          if !state.partialNames.contains(pName) {
            state.diagnostics.append(Diagnostic.warning(
              "Undefined TablePartial '\(pName)'",
              at: injRange,
              code: DbmlDiagnosticCode.undefinedPartial.rawValue
            ))
          }
          partialInjections.append(PartialInjection(partialName: pName, range: injRange))
          astChildren.append(DbmlASTNode(kind: .partialInjection, range: injRange))
        }
      } else if state.currentKind == .expressionLiteral {
        // Check constraint at statement position
        let chkStart = state.currentToken.range.start
        let expr = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
        state.skipTrivia()

        var chkName: String?
        if state.currentKind == .leftBracket {
          state.advance()
          state.skipTrivia()
          while state.currentKind != .rightBracket && state.currentKind != .eof {
            var isSetting = false
            if state.currentKind == .kwName {
              state.advance()
              state.skipTrivia()
              if state.currentKind == .colon {
                state.advance()
                state.skipTrivia()
                chkName = readStringValue(&state)
                isSetting = true
              }
            } else {
              state.advance()
            }
            skipSeparator(&state, isAfterSetting: isSetting)
          }
          if state.currentKind == .rightBracket { state.advance() }
        }

        let chkEnd = state.previousEndPosition
        let chkRange = SourceRange(start: chkStart, end: chkEnd)
        checkConstraints.append(CheckConstraint(expression: expr, name: chkName, range: chkRange))
        astChildren.append(DbmlASTNode(kind: .checkConstraint, range: chkRange))
      } else if isColumnNameStart(state.currentKind) {
        let (col, colNode) = parseColumn(&state)
        if let col = col {
          columns.append(col)
        }
        if let node = colNode {
          astChildren.append(node)
        }
      } else {
        state.advance()
      }
      state.skipTrivia()
    }

    let endPos: SourcePosition
    if state.currentKind == .rightBrace {
      state.advance()
      endPos = state.previousEndPosition
    } else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '}' to close Table block",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.unclosedBlock.rawValue
      ))
      endPos = state.currentToken.range.start
    }

    let range = SourceRange(start: startPos, end: endPos)
    let table = TableDefinition(
      schema: schema,
      name: name,
      alias: alias,
      settings: tableSettings,
      columns: columns,
      partialInjections: partialInjections,
      indexes: indexes,
      checkConstraints: checkConstraints,
      records: records,
      note: tableNote,
      range: range
    )
    let ast = DbmlASTNode(kind: .table, range: range, children: astChildren)
    return (table, ast)
  }

  // MARK: - Table Settings

  private func parseTableSettings(_ state: inout ParserState) -> [TableSetting] {
    guard state.currentKind == .leftBracket else { return [] }
    state.advance()
    state.skipTrivia()

    var settings: [TableSetting] = []

    while state.currentKind != .rightBracket && state.currentKind != .eof {
      let count = settings.count
      let settingStart = state.currentToken.range.start
      let key = state.currentToken.literal
      state.advance()
      state.skipTrivia()

      if state.currentKind == .colon {
        state.advance()
        state.skipTrivia()
        let value = readSettingDbmlValue(&state)
        let settingEnd = state.previousEndPosition
        let settingRange = SourceRange(start: settingStart, end: settingEnd)
        settings.append(TableSetting(key: key, value: value, range: settingRange))
      }

      skipSeparator(&state, isAfterSetting: settings.count > count)
    }

    if state.currentKind == .rightBracket {
      state.advance()
    }

    return settings
  }

  // MARK: - Column

  private func parseColumn(_ state: inout ParserState) -> (ColumnDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start

    let colName: String
    if state.currentKind == .quotedIdentifier {
      colName = state.currentToken.stringValue ?? state.currentToken.literal
    } else {
      colName = state.currentToken.literal
    }
    state.advance()
    state.skipTrivia()

    guard let colType = readColumnType(&state) else {
      state.diagnostics.append(Diagnostic.error(
        "Expected column type after column name '\(colName)'",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.malformedColumn.rawValue
      ))
      skipToEndOfLine(&state)
      let endPos = state.currentToken.range.start
      let range = SourceRange(start: startPos, end: endPos)
      let node = DbmlASTNode(kind: .error, range: range)
      return (nil, node)
    }
    state.skipTrivia()

    var settings: [ColumnSetting] = []
    if state.currentKind == .leftBracket {
      settings = parseColumnSettings(&state)
    }

    let endPos = state.previousEndPosition
    let range = SourceRange(start: startPos, end: endPos)
    let column = ColumnDefinition(name: colName, type: colType, settings: settings, range: range)
    let ast = DbmlASTNode(kind: .column, range: range)
    return (column, ast)
  }

  private func readColumnType(_ state: inout ParserState) -> ColumnType? {
    let typeStart = state.currentToken.range.start
    var typeName: String?

    if state.currentKind == .quotedIdentifier {
      typeName = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
    } else if state.currentKind == .identifier || isTypeKeyword(state.currentKind) {
      typeName = state.currentToken.literal
      state.advance()
    } else {
      return nil
    }

    guard let name = typeName else { return nil }
    state.skipTrivia()

    var args: [String]?
    if state.currentKind == .leftParen {
      state.advance()
      var argList: [String] = []
      while state.currentKind != .rightParen && state.currentKind != .eof {
        let tok = state.currentToken
        if tok.kind != .comma && tok.kind != .whitespace {
          let arg = tok.literal.trimmingCharacters(in: .whitespaces)
          if !arg.isEmpty {
            argList.append(arg)
          }
        }
        state.advance()
      }
      if state.currentKind == .rightParen {
        state.advance()
      }
      args = argList.isEmpty ? nil : argList
    }

    let typeEnd = state.previousEndPosition
    let typeRange = SourceRange(start: typeStart, end: typeEnd)
    return ColumnType(name: name, args: args, range: typeRange)
  }

  // MARK: - Column Settings

  private func parseColumnSettings(_ state: inout ParserState) -> [ColumnSetting] {
    guard state.currentKind == .leftBracket else { return [] }
    state.advance()
    state.skipTrivia()

    var settings: [ColumnSetting] = []

    while state.currentKind != .rightBracket && state.currentKind != .eof {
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
        if state.currentToken.literal.lowercased() == "null" { // Old texts have `not NULL`.
          state.advance()
        }
        settings.append(.notNull)
      case .kwNull, .nullLiteral:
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
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let defaultVal = readDefaultValue(&state)
          settings.append(.default(defaultVal))
        }
      case .kwNoteLower:
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let noteContent = parseInlineNoteContent(&state)
          settings.append(.note(noteContent))
        }
      case .kwRefLower:
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          if let inlineRef = parseInlineRef(&state) {
            settings.append(.ref(inlineRef))
          }
        }
      case .kwCheck:
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          if state.currentKind == .expressionLiteral {
            let expr = state.currentToken.stringValue ?? state.currentToken.literal
            state.advance()
            settings.append(.check(expr))
          }
        }
      default:
        state.diagnostics.append(Diagnostic.warning(
          "Unknown column setting '\(state.currentToken.literal)'",
          at: state.currentToken.range,
          code: DbmlDiagnosticCode.unknownSetting.rawValue
        ))
        state.advance()
      }
      skipSeparator(&state, isAfterSetting: settings.count > count)
    }

    if state.currentKind == .rightBracket {
      state.advance()
    }

    return settings
  }

  private func readDefaultValue(_ state: inout ParserState) -> DefaultValue {
    switch state.currentKind {
    case .stringLiteral:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return .string(val)
    case .expressionLiteral:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return .expression(val)
    case .integerLiteral:
      let val = Double(state.currentToken.literal) ?? 0
      state.advance()
      return .number(val)
    case .decimalLiteral:
      let val = Double(state.currentToken.literal) ?? 0
      state.advance()
      return .number(val)
    case .boolLiteral:
      let val = state.currentToken.literal == "true"
      state.advance()
      return .boolean(val)
    case .nullLiteral, .kwNull:
      state.advance()
      return .null
    default:
      let val = state.currentToken.literal
      state.advance()
      return .string(val)
    }
  }

  private func parseInlineRef(_ state: inout ParserState) -> InlineRef? {
    let refStart = state.currentToken.range.start

    let relOp: RelOperator
    switch state.currentKind {
    case .lessThan: relOp = .oneToMany; state.advance()
    case .greaterThan: relOp = .manyToOne; state.advance()
    case .dash: relOp = .oneToOne; state.advance()
    case .manyToMany: relOp = .manyToMany; state.advance()
    default: return nil
    }
    state.skipTrivia()

    guard let endpoint = parseEndpoint(&state) else { return nil }

    let refEnd = state.previousEndPosition
    let refRange = SourceRange(start: refStart, end: refEnd)
    return InlineRef(operator: relOp, endpoint: endpoint, range: refRange)
  }

  // MARK: - Indexes

  private func parseIndexes(_ state: inout ParserState) -> ([IndexDefinition], DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume indexes
    state.skipTrivia()

    guard state.currentKind == .leftBrace else {
      return ([], nil)
    }
    state.advance()
    state.skipTrivia()

    var indexes: [IndexDefinition] = []
    var astChildren: [DbmlASTNode] = []

    while state.currentKind != .rightBrace && state.currentKind != .eof {
      let idxStart = state.currentToken.range.start

      var columns: [IndexColumn] = []

      if state.currentKind == .leftParen {
        state.advance()
        state.skipTrivia()

        while state.currentKind != .rightParen && state.currentKind != .eof {
          if state.currentKind == .expressionLiteral {
            let expr = state.currentToken.stringValue ?? state.currentToken.literal
            columns.append(.expression(expr))
            state.advance()
          } else if state.currentKind == .identifier || state.currentKind == .quotedIdentifier || isAnyKeyword(state.currentKind) {
            columns.append(.column(state.currentToken.stringValue ?? state.currentToken.literal))
            state.advance()
          } else if state.currentKind == .leftParen {
            state.advance()
            state.skipTrivia()
            if state.currentKind == .expressionLiteral {
              let expr = state.currentToken.stringValue ?? state.currentToken.literal
              columns.append(.expression(expr))
              state.advance()
            }
            state.skipTrivia()
            if state.currentKind == .rightParen {
              state.advance()
            }
          } else {
            state.advance()
          }
          state.skipTrivia()
          if state.currentKind == .comma {
            state.advance()
            state.skipTrivia()
          }
        }

        if state.currentKind == .rightParen {
          state.advance()
        }
      } else if state.currentKind == .expressionLiteral {
        let expr = state.currentToken.stringValue ?? state.currentToken.literal
        columns.append(.expression(expr))
        state.advance()
      } else if state.currentKind == .identifier || state.currentKind == .quotedIdentifier || isAnyKeyword(state.currentKind) {
        columns.append(.column(state.currentToken.stringValue ?? state.currentToken.literal))
        state.advance()
      } else {
        state.advance()
        state.skipTrivia()
        continue
      }

      state.skipTrivia()

      var idxSettings: [IndexSetting] = []
      if state.currentKind == .leftBracket {
        idxSettings = parseIndexSettings(&state)
      }

      let idxEnd = state.previousEndPosition
      let idxRange = SourceRange(start: idxStart, end: idxEnd)
      let idx = IndexDefinition(columns: columns, settings: idxSettings, range: idxRange)
      indexes.append(idx)
      astChildren.append(DbmlASTNode(kind: .index, range: idxRange))

      state.skipTrivia()
    }

    let endPos: SourcePosition
    if state.currentKind == .rightBrace {
      state.advance()
      endPos = state.previousEndPosition
    } else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '}' to close indexes block",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.unclosedBlock.rawValue
      ))
      endPos = state.currentToken.range.start
    }

    let range = SourceRange(start: startPos, end: endPos)
    let ast = DbmlASTNode(kind: .indexes, range: range, children: astChildren)
    return (indexes, ast)
  }

  private func parseIndexSettings(_ state: inout ParserState) -> [IndexSetting] {
    guard state.currentKind == .leftBracket else { return [] }
    state.advance()
    state.skipTrivia()

    var settings: [IndexSetting] = []

    while state.currentKind != .rightBracket && state.currentKind != .eof {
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
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let val = readStringValue(&state)
          settings.append(.name(val))
        }
      case .kwType:
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let val = state.currentToken.literal
          state.advance()
          if let indexType = IndexType(rawValue: val) {
            settings.append(.type(indexType))
          } else {
            settings.append(.type(.btree))
          }
        }
      case .kwNoteLower:
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let noteContent = parseInlineNoteContent(&state)
          settings.append(.note(noteContent))
        }
      default:
        state.advance()
      }
      skipSeparator(&state, isAfterSetting: settings.count > count)
    }

    if state.currentKind == .rightBracket {
      state.advance()
    }

    return settings
  }

  // MARK: - Enum

  private func parseEnum(_ state: inout ParserState) -> (EnumDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume Enum
    state.skipTrivia()

    var schema: String?
    guard let firstName = readName(&state) else {
      state.diagnostics.append(Diagnostic.error(
        "Expected enum name",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }
    var name = firstName
    state.skipTrivia()

    if state.currentKind == .dot {
      state.advance()
      state.skipTrivia()
      if let enumName = readName(&state) {
        schema = firstName
        name = enumName
        state.skipTrivia()
      }
    }

    guard state.currentKind == .leftBrace else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '{' after Enum declaration",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }
    state.advance()
    state.skipTrivia()

    var values: [EnumValue] = []
    var astChildren: [DbmlASTNode] = []

    while state.currentKind != .rightBrace && state.currentKind != .eof {
      let valStart = state.currentToken.range.start

      let valName: String
      if state.currentKind == .quotedIdentifier {
        valName = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      } else if state.currentKind == .identifier || isAnyKeyword(state.currentKind) {
        valName = state.currentToken.literal
        state.advance()
      } else {
        state.advance()
        state.skipTrivia()
        continue
      }

      state.skipTrivia()

      var enumValueSettings: [EnumValueSetting] = []

      if state.currentKind == .leftBracket {
        state.advance()
        state.skipTrivia()

        while state.currentKind != .rightBracket && state.currentKind != .eof {
          let count = enumValueSettings.count
          if state.currentKind == .kwNoteLower {
            state.advance()
            state.skipTrivia()
            if state.currentKind == .colon {
              state.advance()
              state.skipTrivia()
              let noteContent = parseInlineNoteContent(&state)
              enumValueSettings.append(.note(noteContent))
            }
          } else {
            state.advance()
          }
          skipSeparator(&state, isAfterSetting: enumValueSettings.count > count)
        }

        if state.currentKind == .rightBracket {
          state.advance()
        }
      }

      let valEnd = state.previousEndPosition
      let valRange = SourceRange(start: valStart, end: valEnd)
      let enumVal = EnumValue(name: valName, settings: enumValueSettings, range: valRange)
      values.append(enumVal)
      astChildren.append(DbmlASTNode(kind: .enumValue, range: valRange))

      state.skipTrivia()
    }

    let endPos: SourcePosition
    if state.currentKind == .rightBrace {
      state.advance()
      endPos = state.previousEndPosition
    } else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '}' to close Enum block",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.unclosedBlock.rawValue
      ))
      endPos = state.currentToken.range.start
    }

    let range = SourceRange(start: startPos, end: endPos)
    let enumDef = EnumDefinition(schema: schema, name: name, values: values, range: range)
    let ast = DbmlASTNode(kind: .enumDefinition, range: range, children: astChildren)
    return (enumDef, ast)
  }

  // MARK: - Ref

  private func parseRef(_ state: inout ParserState) -> (RelationshipDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume Ref
    state.skipTrivia()

    if state.currentKind == .colon {
      state.advance()
      state.skipTrivia()
      return parseRefBody(&state, name: nil, startPos: startPos, form: .shortLine)
    } else if state.currentKind == .identifier || state.currentKind == .quotedIdentifier {
      let possibleName = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      state.skipTrivia()

      if state.currentKind == .colon {
        state.advance()
        state.skipTrivia()
        return parseRefBody(&state, name: possibleName, startPos: startPos, form: .shortLine)
      } else if state.currentKind == .leftBrace {
        state.advance()
        state.skipTrivia()
        let result = parseRefBody(&state, name: possibleName, startPos: startPos, form: .longBlock)
        state.skipTrivia()
        if state.currentKind == .rightBrace {
          state.advance()
        }
        if let ref = result.0 {
          let updatedRange = SourceRange(start: startPos, end: state.previousEndPosition)
          let updatedRef = RelationshipDefinition(
            name: ref.name, form: ref.form,
            leftEndpoint: ref.leftEndpoint, rightEndpoint: ref.rightEndpoint,
            operator: ref.operator, settings: ref.settings, range: updatedRange
          )
          let ast = DbmlASTNode(kind: .ref, range: updatedRange)
          return (updatedRef, ast)
        }
        return result
      } else {
        state.diagnostics.append(Diagnostic.error(
          "Expected ':' or '{' after Ref",
          at: state.currentToken.range,
          code: DbmlDiagnosticCode.expectedToken.rawValue
        ))
        return (nil, nil)
      }
    } else if state.currentKind == .leftBrace {
      state.advance()
      state.skipTrivia()
      let result = parseRefBody(&state, name: nil, startPos: startPos, form: .longBlock)
      state.skipTrivia()
      if state.currentKind == .rightBrace {
        state.advance()
      }
      if let ref = result.0 {
        let updatedRange = SourceRange(start: startPos, end: state.previousEndPosition)
        let updatedRef = RelationshipDefinition(
          name: ref.name, form: ref.form,
          leftEndpoint: ref.leftEndpoint, rightEndpoint: ref.rightEndpoint,
          operator: ref.operator, settings: ref.settings, range: updatedRange
        )
        let ast = DbmlASTNode(kind: .ref, range: updatedRange)
        return (updatedRef, ast)
      }
      return result
    }

    state.diagnostics.append(Diagnostic.error(
      "Expected Ref definition",
      at: state.currentToken.range,
      code: DbmlDiagnosticCode.malformedRelationship.rawValue
    ))
    return (nil, nil)
  }

  private func parseRefBody(_ state: inout ParserState, name: String?, startPos: SourcePosition, form: RelationshipForm) -> (RelationshipDefinition?, DbmlASTNode?) {
    guard let leftEndpoint = parseEndpoint(&state) else {
      state.diagnostics.append(Diagnostic.error(
        "Expected endpoint in Ref definition",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.malformedRelationship.rawValue
      ))
      if form == .longBlock { skipToClosingBrace(&state) }
      return (nil, nil)
    }

    state.skipTrivia()

    let relOperator: RelOperator
    switch state.currentKind {
    case .lessThan: relOperator = .oneToMany; state.advance()
    case .greaterThan: relOperator = .manyToOne; state.advance()
    case .dash: relOperator = .oneToOne; state.advance()
    case .manyToMany: relOperator = .manyToMany; state.advance()
    default:
      state.diagnostics.append(Diagnostic.error(
        "Expected relationship operator (<, >, -, <>)",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.malformedRelationship.rawValue
      ))
      if form == .longBlock { skipToClosingBrace(&state) }
      return (nil, nil)
    }

    state.skipTrivia()

    guard let rightEndpoint = parseEndpoint(&state) else {
      state.diagnostics.append(Diagnostic.error(
        "Expected right endpoint in Ref definition",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.malformedRelationship.rawValue
      ))
      if form == .longBlock { skipToClosingBrace(&state) }
      return (nil, nil)
    }

    state.skipTrivia()

    var refSettings: [RelSetting] = []
    if state.currentKind == .leftBracket {
      refSettings = parseRefSettings(&state)
    }

    let endPos = state.previousEndPosition
    let range = SourceRange(start: startPos, end: endPos)
    let ref = RelationshipDefinition(
      name: name, form: form,
      leftEndpoint: leftEndpoint, rightEndpoint: rightEndpoint,
      operator: relOperator, settings: refSettings, range: range
    )
    let ast = DbmlASTNode(kind: .ref, range: range)
    return (ref, ast)
  }

  private func parseEndpoint(_ state: inout ParserState) -> RelEndpoint? {
    let epStart = state.currentToken.range.start
    var parts: [String] = []

    guard let first = readName(&state) else { return nil }
    parts.append(first)

    while state.currentKind == .dot {
      state.advance()
      state.skipTrivia()

      if state.currentKind == .leftParen {
        state.advance()
        state.skipTrivia()
        var columns: [String] = []
        while state.currentKind != .rightParen && state.currentKind != .eof {
          if let colName = readName(&state) {
            columns.append(colName)
          } else {
            state.advance()
          }
          state.skipTrivia()
          if state.currentKind == .comma {
            state.advance()
            state.skipTrivia()
          }
        }
        if state.currentKind == .rightParen {
          state.advance()
        }

        let epEnd = state.previousEndPosition
        let epRange = SourceRange(start: epStart, end: epEnd)
        if parts.count == 1 {
          return RelEndpoint(schema: nil, table: parts[0], columns: columns, range: epRange)
        } else {
          return RelEndpoint(schema: parts[0], table: parts[1], columns: columns, range: epRange)
        }
      }

      if let nextPart = readName(&state) {
        parts.append(nextPart)
      } else {
        break
      }
      state.skipTrivia()
    }

    let epEnd = state.previousEndPosition
    let epRange = SourceRange(start: epStart, end: epEnd)

    switch parts.count {
    case 1:
      return RelEndpoint(schema: nil, table: parts[0], columns: [], range: epRange)
    case 2:
      return RelEndpoint(schema: nil, table: parts[0], columns: [parts[1]], range: epRange)
    case 3:
      return RelEndpoint(schema: parts[0], table: parts[1], columns: [parts[2]], range: epRange)
    default:
      if parts.count >= 3 {
        return RelEndpoint(schema: parts[0], table: parts[1], columns: [parts[2]], range: epRange)
      }
      return nil
    }
  }

  private func parseRefSettings(_ state: inout ParserState) -> [RelSetting] {
    guard state.currentKind == .leftBracket else { return [] }
    state.advance()
    state.skipTrivia()

    var settings: [RelSetting] = []

    while state.currentKind != .rightBracket && state.currentKind != .eof {
      let count = settings.count

      if state.currentKind == .kwDelete {
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let action = readReferentialAction(&state)
          settings.append(.onDelete(action))
        }
      } else if state.currentKind == .kwUpdate {
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let action = readReferentialAction(&state)
          settings.append(.onUpdate(action))
        }
      } else {
        state.advance()
      }
      skipSeparator(&state, isAfterSetting: settings.count > count)
    }

    if state.currentKind == .rightBracket {
      state.advance()
    }

    return settings
  }

  private func readReferentialAction(_ state: inout ParserState) -> ReferentialAction {
    switch state.currentKind {
    case .kwCascade:
      state.advance()
      return .cascade
    case .kwRestrict:
      state.advance()
      return .restrict
    case .kwNo:
      state.advance()
      state.skipTrivia()
      if state.currentKind == .kwAction {
        state.advance()
      }
      return .noAction
    case .kwSet:
      state.advance()
      state.skipTrivia()
      if state.currentKind == .kwNull || state.currentKind == .nullLiteral {
        state.advance()
        return .setNull
      } else if state.currentKind == .kwDefault {
        state.advance()
        return .setDefault
      }
      return .cascade
    default:
      let val = state.currentToken.literal
      state.diagnostics.append(Diagnostic.error(
        "Invalid referential action '\(val)'",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.invalidReferentialAction.rawValue
      ))
      state.advance()
      return .cascade
    }
  }

  // MARK: - TableGroup

  private func parseTableGroup(_ state: inout ParserState) -> (TableGroupDefinition?, DbmlASTNode?) {
    let startPos = state.currentToken.range.start
    state.advance() // consume TableGroup
    state.skipTrivia()

    guard let groupName = readName(&state) else {
      state.diagnostics.append(Diagnostic.error(
        "Expected TableGroup name",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }
    state.skipTrivia()

    var groupSettings: [TableGroupSetting] = []
    if state.currentKind == .leftBracket {
      state.advance()
      state.skipTrivia()
      while state.currentKind != .rightBracket && state.currentKind != .eof {
        var isSetting = false
        let key = state.currentToken.literal
        state.advance()
        state.skipTrivia()
        if state.currentKind == .colon {
          state.advance()
          state.skipTrivia()
          let val = state.currentToken.literal
          state.advance()
          if key == "color" {
            groupSettings.append(.color(val))
          }
          isSetting = true
        }
        skipSeparator(&state, isAfterSetting: isSetting)
      }
      if state.currentKind == .rightBracket { state.advance() }
      state.skipTrivia()
    }

    guard state.currentKind == .leftBrace else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '{' after TableGroup declaration",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }
    state.advance()
    state.skipTrivia()

    var tables: [TableReference] = []
    var groupNote: NoteContent?

    while state.currentKind != .rightBrace && state.currentKind != .eof {
      if state.currentKind == .kwNote || state.currentKind == .kwNoteLower {
        state.advance()
        if let parsedNote = parseNote(&state) {
          groupNote = parsedNote
        }
      } else if state.currentKind == .identifier || state.currentKind == .quotedIdentifier || isAnyKeyword(state.currentKind) {
        let refStart = state.currentToken.range.start
        var refSchema: String?
        var refName = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
        state.skipTrivia()

        if state.currentKind == .dot {
          state.advance()
          state.skipTrivia()
          if let tblName = readName(&state) {
            refSchema = refName
            refName = tblName
          }
        }

        let refEnd = state.previousEndPosition
        let refRange = SourceRange(start: refStart, end: refEnd)
        tables.append(TableReference(schema: refSchema, name: refName, range: refRange))
      } else {
        state.advance()
      }
      state.skipTrivia()
    }

    let endPos: SourcePosition
    if state.currentKind == .rightBrace {
      state.advance()
      endPos = state.previousEndPosition
    } else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '}' to close TableGroup block",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.unclosedBlock.rawValue
      ))
      endPos = state.currentToken.range.start
    }

    let range = SourceRange(start: startPos, end: endPos)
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
    state.skipTrivia()

    guard let partialName = readName(&state) else {
      state.diagnostics.append(Diagnostic.error(
        "Expected TablePartial name",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }
    state.skipTrivia()

    var partialSettings: [TableSetting] = []
    if state.currentKind == .leftBracket {
      partialSettings = parseTableSettings(&state)
      state.skipTrivia()
    }

    guard state.currentKind == .leftBrace else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '{' after TablePartial declaration",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.expectedToken.rawValue
      ))
      skipToNextTopLevel(&state)
      return (nil, nil)
    }
    state.advance()
    state.skipTrivia()

    var columns: [ColumnDefinition] = []
    var indexes: [IndexDefinition] = []
    var astChildren: [DbmlASTNode] = []

    while state.currentKind != .rightBrace && state.currentKind != .eof {
      if state.currentKind == .kwIndexes {
        let (parsedIndexes, indexNode) = parseIndexes(&state)
        indexes.append(contentsOf: parsedIndexes)
        if let node = indexNode { astChildren.append(node) }
      } else if isColumnNameStart(state.currentKind) {
        let (col, colNode) = parseColumn(&state)
        if let col = col { columns.append(col) }
        if let node = colNode { astChildren.append(node) }
      } else {
        state.advance()
      }
      state.skipTrivia()
    }

    let endPos: SourcePosition
    if state.currentKind == .rightBrace {
      state.advance()
      endPos = state.previousEndPosition
    } else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '}' to close TablePartial block",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.unclosedBlock.rawValue
      ))
      endPos = state.currentToken.range.start
    }

    let range = SourceRange(start: startPos, end: endPos)
    let partial = TablePartialDefinition(
      name: partialName, settings: partialSettings,
      columns: columns, indexes: indexes, range: range
    )
    let ast = DbmlASTNode(kind: .tablePartial, range: range, children: astChildren)
    return (partial, ast)
  }

  // MARK: - Records

  private func parseRecordBlock(_ state: inout ParserState) -> RecordBlock? {
    let blockStart = state.currentToken.range.start
    state.advance() // consume Records
    state.skipTrivia()

    guard state.currentKind == .leftBrace else { return nil }
    state.advance()
    state.skipTrivia()

    var rows: [RecordRow] = []
    var expectedColumnCount: Int?

    while state.currentKind != .rightBrace && state.currentKind != .eof {
      let rowStart = state.currentToken.range.start
      var values: [RecordValue] = []

      while state.currentKind != .newline && state.currentKind != .rightBrace && state.currentKind != .eof {
        switch state.currentKind {
        case .stringLiteral:
          values.append(.string(state.currentToken.stringValue ?? state.currentToken.literal))
          state.advance()
        case .integerLiteral:
          values.append(.number(Double(state.currentToken.literal) ?? 0))
          state.advance()
        case .decimalLiteral:
          values.append(.number(Double(state.currentToken.literal) ?? 0))
          state.advance()
        case .boolLiteral:
          values.append(.boolean(state.currentToken.literal == "true"))
          state.advance()
        case .nullLiteral, .kwNull:
          values.append(.null)
          state.advance()
        case .expressionLiteral:
          values.append(.expression(state.currentToken.stringValue ?? state.currentToken.literal))
          state.advance()
        case .comma, .whitespace:
          state.advance()
          continue
        default:
          state.advance()
          continue
        }

        while state.currentKind == .whitespace { state.advance() }
        if state.currentKind == .comma {
          state.advance()
          while state.currentKind == .whitespace { state.advance() }
        }
      }

      if !values.isEmpty {
        let rowEnd = state.previousEndPosition
        let rowRange = SourceRange(start: rowStart, end: rowEnd)
        rows.append(RecordRow(values: values, range: rowRange))

        if let expected = expectedColumnCount {
          if values.count != expected {
            state.diagnostics.append(Diagnostic.warning(
              "Record row has \(values.count) values, expected \(expected)",
              at: rowRange,
              code: DbmlDiagnosticCode.raggedRecords.rawValue
            ))
          }
        } else {
          expectedColumnCount = values.count
        }
      }

      state.skipTrivia()
    }

    let endPos: SourcePosition
    if state.currentKind == .rightBrace {
      state.advance()
      endPos = state.previousEndPosition
    } else {
      endPos = state.currentToken.range.start
    }

    let blockRange = SourceRange(start: blockStart, end: endPos)
    return RecordBlock(rows: rows, range: blockRange)
  }

  // MARK: - Notes

  private func parseNote(_ state: inout ParserState) -> NoteContent? {
    let noteStart = state.currentToken.range.start
    state.skipTrivia()

    if state.currentKind == .colon {
      state.advance()
      state.skipTrivia()

      if state.currentKind == .multiLineString {
        let val = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
        let noteEnd = state.previousEndPosition
        return NoteContent(text: val, style: .multiLine, range: SourceRange(start: noteStart, end: noteEnd))
      } else {
        let val = readStringValue(&state)
        let noteEnd = state.previousEndPosition
        return NoteContent(text: val, style: .standaloneShort, range: SourceRange(start: noteStart, end: noteEnd))
      }
    } else if state.currentKind == .leftBrace {
      state.advance()
      state.skipTrivia()
      let val = readStringValue(&state)
      state.skipTrivia()
      if state.currentKind == .rightBrace {
        state.advance()
      }
      let noteEnd = state.previousEndPosition
      return NoteContent(text: val, style: .standaloneBlock, range: SourceRange(start: noteStart, end: noteEnd))
    }

    return nil
  }

  private func parseInlineNoteContent(_ state: inout ParserState) -> NoteContent {
    let noteStart = state.currentToken.range.start
    let val = readStringValue(&state)
    let noteEnd = state.previousEndPosition
    return NoteContent(text: val, style: .inlineSetting, range: SourceRange(start: noteStart, end: noteEnd))
  }

  // MARK: - Helpers

  /// Goes to the next setting of a list, and reports a missing comma between two of them.
  private func skipSeparator(_ state: inout ParserState, isAfterSetting: Bool) {
    state.skipTrivia()
    if state.currentKind == .comma {
      state.advance()
      state.skipTrivia()
    } else if isAfterSetting && (state.currentKind == .identifier || isAnyKeyword(state.currentKind)) {
      state.diagnostics.append(Diagnostic.error(
        "Expected ',' between settings",
        at: state.currentToken.range,
        code: DbmlDiagnosticCode.missingSeparator.rawValue
      ))
    }
  }

  private func readName(_ state: inout ParserState) -> String? {
    switch state.currentKind {
    case .identifier:
      let name = state.currentToken.literal
      state.advance()
      return name
    case .quotedIdentifier:
      let name = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return name
    default:
      if isAnyKeyword(state.currentKind) {
        let name = state.currentToken.literal
        state.advance()
        return name
      }
      return nil
    }
  }

  private func readStringValue(_ state: inout ParserState) -> String {
    switch state.currentKind {
    case .stringLiteral:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return val
    case .multiLineString:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return val
    case .quotedIdentifier:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return val
    default:
      let val = state.currentToken.literal
      state.advance()
      return val
    }
  }

  private func readSettingDbmlValue(_ state: inout ParserState) -> DbmlValue {
    switch state.currentKind {
    case .stringLiteral:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return .string(val)
    case .hexColorLiteral:
      let val = state.currentToken.literal
      state.advance()
      return .hexColor(val)
    case .integerLiteral:
      let val = Double(state.currentToken.literal) ?? 0
      state.advance()
      return .number(val)
    case .decimalLiteral:
      let val = Double(state.currentToken.literal) ?? 0
      state.advance()
      return .number(val)
    case .boolLiteral:
      let val = state.currentToken.literal == "true"
      state.advance()
      return .boolean(val)
    case .nullLiteral, .kwNull:
      state.advance()
      return .null
    case .expressionLiteral:
      let val = state.currentToken.stringValue ?? state.currentToken.literal
      state.advance()
      return .expression(val)
    default:
      let val = state.currentToken.literal
      state.advance()
      return .identifier(val)
    }
  }

  private func isSettingKeyword(_ kind: DbmlTokenKind) -> Bool {
    switch kind {
    case .kwHeadercolor, .kwColor, .kwType, .kwName, .kwNoteLower, .kwNote:
      return true
    default:
      return false
    }
  }

  private func isTypeKeyword(_ kind: DbmlTokenKind) -> Bool {
    switch kind {
    case .kwNull, .kwNot, .kwUnique, .kwPk, .kwPrimary, .kwKey, .kwIncrement,
        .kwDefault, .kwRefLower, .kwNoteLower, .kwType, .kwName,
        .kwCascade, .kwRestrict, .kwSet, .kwNo, .kwAction,
        .kwDelete, .kwUpdate, .kwTrue, .kwFalse,
        .kwBtree, .kwHash, .kwTable, .kwCheck, .kwAs:
      return true
    default:
      return false
    }
  }

  private func isAnyKeyword(_ kind: DbmlTokenKind) -> Bool {
    switch kind {
    case .kwProject, .kwTable, .kwEnum, .kwRef, .kwTableGroup, .kwTablePartial,
        .kwNote, .kwIndexes, .kwChecks, .kwRecords,
        .kwAs, .kwNull, .kwNot, .kwUnique, .kwPk, .kwPrimary, .kwKey,
        .kwIncrement, .kwDefault, .kwRefLower, .kwNoteLower, .kwType, .kwName,
        .kwCascade, .kwRestrict, .kwSet, .kwNo, .kwAction, .kwDelete, .kwUpdate,
        .kwHeadercolor, .kwColor, .kwTrue, .kwFalse, .kwBtree, .kwHash, .kwCheck,
        .boolLiteral, .nullLiteral:
      return true
    default:
      return false
    }
  }

  private func isColumnNameStart(_ kind: DbmlTokenKind) -> Bool {
    switch kind {
    case .identifier, .quotedIdentifier:
      return true
    default:
      if kind == .kwIndexes || kind == .kwNote || kind == .kwNoteLower || kind == .kwRecords || kind == .kwChecks {
        return false
      }
      return isAnyKeyword(kind)
    }
  }

  private func isTopLevelKeyword(_ kind: DbmlTokenKind) -> Bool {
    switch kind {
    case .kwProject, .kwTable, .kwEnum, .kwRef, .kwTableGroup, .kwTablePartial, .kwNote, .kwNoteLower:
      return true
    default:
      return false
    }
  }

  private func skipToNextTopLevel(_ state: inout ParserState) {
    while state.currentKind != .eof {
      if isTopLevelKeyword(state.currentKind) {
        return
      }
      state.advance()
    }
  }

  private func skipToEndOfLine(_ state: inout ParserState) {
    while state.currentKind != .eof && state.currentKind != .newline {
      state.advance()
    }
  }

  private func skipToClosingBrace(_ state: inout ParserState) {
    var depth = 1
    while state.currentKind != .eof && depth > 0 {
      if state.currentKind == .leftBrace { depth += 1 }
      if state.currentKind == .rightBrace { depth -= 1 }
      if depth > 0 { state.advance() }
    }
  }
}

// MARK: - Parser State

private struct ParserState {
  let tokens: [DbmlToken]
  let source: String
  var position: Int = 0
  var diagnostics: DiagnosticCollection
  var previousEndPosition: SourcePosition

  /// The names of all `TablePartial` definitions. A table can use one that comes later in the text.
  lazy var partialNames: Set<String> = Set(
    tokens.indices.filter { tokens[$0].kind == .kwTablePartial }
      .compactMap { tokens[($0 + 1)...].first { ![.whitespace, .newline, .comment].contains($0.kind) } }
      .map { $0.stringValue ?? $0.literal }
  )

  init(tokens: [DbmlToken], source: String, diagnostics: DiagnosticCollection) {
    self.tokens = tokens
    self.source = source
    self.diagnostics = diagnostics
    self.previousEndPosition = SourcePosition.zero
  }

  var currentToken: DbmlToken {
    tokens[position]
  }

  var currentKind: DbmlTokenKind {
    tokens[position].kind
  }

  mutating func advance() {
    if position < tokens.count - 1 {
      previousEndPosition = tokens[position].range.end
      position += 1
    }
  }

  mutating func skipTrivia() {
    while position < tokens.count - 1 {
      let kind = tokens[position].kind
      if kind == .newline || kind == .whitespace || kind == .comment {
        previousEndPosition = tokens[position].range.end
        position += 1
      } else {
        break
      }
    }
  }
}
