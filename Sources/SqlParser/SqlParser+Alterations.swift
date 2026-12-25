import ParserCore

// MARK: - ALTER TABLE

func parseAlterStatement(_ state: inout SqlParserState) -> SqlStatement? {
  let first = state.position
  state.advance()
  _ = state.readModifiers()
  guard state.skipWord("TABLE") else { return parseObject(&state, first, "ALTER") }
  let isOptional = state.skipIfExists()
  state.skipOnly()
  guard let table = state.readName("a table name") else { return nil }
  _ = state.skip(.asterisk) // PostgreSQL: with the tables that inherit from it
  let actions = parseActions(&state)
  return .alterTable(AlterTableNode(tableName: table, ifExists: isOptional, actions: actions, range: state.range(from: first)))
}

/// Reads the changes up to the first thing that is none, which is left to the caller.
private func parseActions(_ state: inout SqlParserState) -> [AlterTableAction] {
  var actions: [AlterTableAction] = [], verb = ""
  repeat {
    if state.isWord("WITH") && (state.isWord("CHECK", at: 1) || state.isWord("NOCHECK", at: 1)) { state.advance(by: 2) } // SQL Server
    // In SQL Server all of a list is added, or all is dropped, so `comment` and `change` are columns behind `ADD a INT,`.
    let isListed = state.dialect == .sqlServer && !verb.isEmpty && !["ADD", "ALTER", "DROP"].contains(state.word)
    let isVerb = !isListed && verbs.contains(state.word), isOther = !isListed && !isVerb && state.isOtherAction
    if isVerb { verb = state.advance().text.uppercased() }
    if isOther {
      verb = ""
      actions.append(readOther(&state, from: state.position))
    } else if isVerb || verb == "ADD" || verb.hasPrefix("DROP") { // In SQL Server, a list goes on: `ADD a INT, b INT`
      parseAction(&state, &verb, into: &actions)
    } else {
      break
    }
  } while state.skip(.comma) || state.dialect == .oracle && state.isNextAction
  return actions
}

/// The words before a change that has its own case in the tree.
private let verbs: Set = ["ADD", "ALTER", "CHANGE", "DROP", "MODIFY", "RENAME"]

/// Those before the others. What has a `=` behind it is one too: `ENGINE = InnoDB`.
private let otherVerbs: Set = [
  "SET", "RESET", "ENABLE", "DISABLE", "FORCE", "VALIDATE", "OWNER", "CLUSTER", "INHERIT", "NO", "NOT", "OF", "REPLICA",
  "ATTACH", "DETACH", "CONVERT", "DEFAULT", "CHARACTER", "COLLATE", "COMMENT", "ENGINE", "ORDER", "DISCARD", "IMPORT",
  "PARTITION", "TRUNCATE", "COALESCE", "REORGANIZE", "EXCHANGE", "ANALYZE", "CHECK", "OPTIMIZE", "REBUILD", "REPAIR", "REMOVE",
  "NOCHECK", "SWITCH", "MOVE", "SPLIT", "MERGE", "SHRINK", "READ", "ROW", "STORAGE", "PCTFREE", "LOGGING", "NOLOGGING",
  "COMPRESS", "NOCOMPRESS", "CACHE", "NOCACHE", "PARALLEL", "NOPARALLEL",
]

/// - Parameter verb: What stands before the change, or before the one that this one goes on with. For `DROP`, with the kind of thing.
private func parseAction(_ state: inout SqlParserState, _ verb: inout String, into actions: inout [AlterTableAction]) {
  let first = state.position - 1
  switch verb {
  case "ADD", "MODIFY":
    if state.isPartitionList || verb == "MODIFY" && (state.isTableConstraint || state.isWord("PARTITION") && state.isName(at: 1)) {
      actions.append(readOther(&state, from: first))
      break
    }
    _ = state.skipWord("COLUMN")
    _ = state.skipIfNotExists()
    let group = state.currentKind == .leftParen ? state.openGroup() : nil
    repeat {
      if verb == "ADD" && (state.isTableConstraint || state.isWord("DEFAULT")) {
        if let constraint = parseTableConstraint(&state) { actions.append(.addConstraint(constraint)) }
      } else if let column = parseColumnDefinition(&state) {
        actions.append(verb == "ADD" ? .addColumn(column) : .modifyColumn(column))
      }
    } while group != nil && state.skip(.comma)
    if group != nil { state.closeGroup(group) }
  case "ALTER":
    actions.append(parseChangedColumn(&state).map { .modifyColumn($0) } ?? readOther(&state, from: first))
  case "CHANGE": // MySQL
    _ = state.skipWord("COLUMN")
    guard let name = state.readColumnName(), let column = parseColumnDefinition(&state) else { break }
    if name != column.name { actions.append(.renameColumn(from: name, to: column.name)) }
    actions.append(.modifyColumn(column))
  case "RENAME": actions.append(parseRename(&state, first))
  default: parseDrop(&state, &verb, into: &actions)
  }
}

/// Reads the rest of a change that the tree has only as text.
private func readOther(_ state: inout SqlParserState, from first: Int) -> AlterTableAction {
  if state.position == first { state.advance() }
  while state.currentKind != .comma && state.skipOption() {}
  return .other(state.text(from: first))
}

/// Reads what stands behind `ALTER`. Nil if it does not say what the column is like, but for example `a DROP DEFAULT`.
private func parseChangedColumn(_ state: inout SqlParserState) -> SqlColumnDefinition? {
  if ["CHECK", "CONSTRAINT"].contains(state.word) || state.isWord("INDEX") && state.dialect != .postgresql { return nil } // MySQL
  _ = state.skipWord("COLUMN")
  switch (state.word(at: 1), state.word(at: 2)) {
  case ("SET", "DEFAULT"), ("SET", "NOT"), ("SET", "DATA"), ("ADD", "GENERATED"): return parseColumnDefinition(&state, isChange: true)
  case ("DROP", _), ("RESET", _), ("RESTART", _), ("SET", _), ("ADD", _):
    state.advance(by: 2)
    return nil
  default: return parseColumnDefinition(&state, isChange: true)
  }
}

/// Reads what stands behind `RENAME`, the word at `first`.
private func parseRename(_ state: inout SqlParserState, _ first: Int) -> AlterTableAction {
  if state.skipWord("TO") || state.skipWord("AS") { return .renameTable(to: state.readName() ?? "") }
  if ["INDEX", "KEY", "CONSTRAINT", "PARTITION"].contains(state.word) && state.isWord("TO", at: 2) { return readOther(&state, from: first) }
  let isColumn = state.skipWord("COLUMN")
  if !isColumn && !state.isWord("TO", at: 1) {
    if ![.ansi, .mysql].contains(state.dialect) { state.reportMissing("'TO'") }
    return .renameTable(to: state.readName() ?? "")
  }
  let name = state.readColumnName() ?? ""
  state.expectWord("TO")
  return .renameColumn(from: name, to: state.readColumnName() ?? "")
}

/// - Parameter verb: `DROP`, or `DROP CONSTRAINT` if the name of one can stand here without that word. It becomes the one for the next name.
private func parseDrop(_ state: inout SqlParserState, _ verb: inout String, into actions: inout [AlterTableAction]) {
  let first = state.position - 1, hasName = state.isName(at: 1)
  switch state.word {
  case "PRIMARY" where state.isWord("KEY", at: 1), "INDEX" where hasName, "KEY" where hasName, "PARTITION" where hasName,
    "UNIQUE" where state.kind(at: 1) == .leftParen, "UNUSED" where state.isWord("COLUMNS", at: 1),
    "SUPPLEMENTAL" where state.isWord("LOG", at: 1), "PERIOD" where state.isWord("FOR", at: 1):
    actions.append(readOther(&state, from: first))
    return
  case "FOREIGN" where state.isWord("KEY", at: 1):
    state.advance(by: 2)
    verb = "DROP CONSTRAINT"
  case "CONSTRAINT" where hasName, "CHECK" where hasName:
    state.advance()
    verb = "DROP CONSTRAINT"
  case "COLUMN":
    state.advance()
    verb = "DROP"
  default: break
  }
  _ = state.skipIfExists()
  let isConstraint = verb == "DROP CONSTRAINT", names: [String]
  if state.currentKind == .leftParen { names = state.readColumnNames() } else {
    names = (isConstraint ? state.readConstraintName() : state.readColumnName()).map { [$0] } ?? []
  }
  actions += names.map { isConstraint ? .dropConstraint($0) : .dropColumn($0) }
  _ = state.skipRemovalOptions()
}

private extension SqlParserState {
  /// Whether a change begins here that the tree has only as text.
  var isOtherAction: Bool { otherVerbs.contains(word) || isName && kind(at: 1) == .equals }

  /// Whether another change stands here, which needs no comma in Oracle. `DROP TABLE a` is none.
  var isNextAction: Bool {
    ["ADD", "MODIFY"].contains(word)
      || isWord("DROP") && (kind(at: 1) == .leftParen || ["COLUMN", "CONSTRAINT", "PRIMARY", "UNIQUE"].contains(word(at: 1)))
  }

  /// Whether `PARTITION (…)` or `PARTITION a VALUES …` stands here. A column can have this name too.
  var isPartitionList: Bool { isWord("PARTITION") && (kind(at: 1) == .leftParen || isWord("PARTITIONS", at: 1) || isWord("VALUES", at: 2)) }
}
