import ParserCore
import SqlParser

/// What the parser reads, as one line of SQL. Operators stand with their operands in `{}`, so `()` is only where
/// the text has it. An alias always has its `AS`. Errors and warnings are at the end, behind `!!`.
func read(_ source: String, _ dialect: SqlDialect = .ansi) -> String {
  let result = SqlParser(dialect: dialect).parse(source)
  return result.statements.map(SqlText.statement).joined(separator: "; ") + behind(mistakes(in: result.diagnostics))
}

/// The same for a text that is an expression.
func readExpression(_ source: String, _ dialect: SqlDialect = .ansi) -> String {
  let result = SqlParser(dialect: dialect).parseExpression(source)
  return (result.expression.map(SqlText.expression) ?? "nil") + behind(mistakes(in: result.diagnostics))
}

private func behind(_ mistakes: [String]) -> String { mistakes.isEmpty ? "" : " !! " + mistakes.joined(separator: "; ") }

/// The place, counted from 1, and the text of each error and warning.
func mistakes(_ source: String, _ dialect: SqlDialect = .ansi) -> [String] {
  mistakes(in: SqlParser(dialect: dialect).parse(source).diagnostics)
}

private func mistakes(in diagnostics: DiagnosticCollection) -> [String] {
  diagnostics.filter { $0.severity != .info }.map {
    "\($0.range.start.line + 1):\($0.range.start.column + 1) \($0.message)"
  }
}

enum SqlText {
  private static func list<T>(_ items: [T], _ text: (T) -> String) -> String { items.map(text).joined(separator: ", ") }
  private static func list(_ items: [SqlExpression]) -> String { list(items, expression) }
  /// `text` behind `word`, or nothing if there is no value.
  private static func part<T>(_ word: String, _ value: T?, _ text: (T) -> String) -> String { value.map { " \(word) \(text($0))" } ?? "" }
  private static func columns(_ names: [String]?) -> String { names.map { " (\($0.joined(separator: ", ")))" } ?? "" }

  static func expression(_ expression: SqlExpression) -> String {
    let text = Self.expression
    switch expression {
    case .identifier(let name, _): return name
    case .qualifiedIdentifier(let table, let column, _): return "\(table).\(column)"
    case .stringLiteral(let value, _): return "'\(value)'"
    case .integerLiteral(let value, _), .decimalLiteral(let value, _): return value
    case .boolLiteral(let value, _): return value ? "TRUE" : "FALSE"
    case .nullLiteral: return "NULL"
    case .binary(let left, let op, let right, _): return "{\(text(left)) \(op) \(text(right))}"
    case .unary(let op, let operand, _): return "{\(op) \(text(operand))}"
    case .parenthesized(let inner, _): return "(\(text(inner)))"
    case .functionCall(let name, let arguments, let isDistinct, _): return "\(name)(\(isDistinct ? "DISTINCT " : "")\(list(arguments)))"
    case .aggregate(let name, let argument, let isDistinct, _): return "\(name)(\(isDistinct ? "DISTINCT " : "")\(argument.map(text) ?? "*"))"
    case .star: return "*"
    case .qualifiedStar(let table, _): return "\(table).*"
    case .caseExpr(let operand, let clauses, let otherwise, _):
      let clauses = clauses.map { " WHEN \(text($0.condition)) THEN \(text($0.result))" }.joined()
      return "CASE\(operand.map { " " + text($0) } ?? "")\(clauses)\(part("ELSE", otherwise, text)) END"
    case .cast(let value, let type, _): return "CAST(\(text(value)) AS \(type))"
    case .inList(let value, let items, let isNegated, _): return "{\(text(value))\(isNegated ? " NOT" : "") IN (\(list(items)))}"
    case .inSubquery(let value, let query, let isNegated, _): return "{\(text(value))\(isNegated ? " NOT" : "") IN (\(statement(query.value)))}"
    case .between(let value, let low, let high, let isNegated, _):
      return "{\(text(value))\(isNegated ? " NOT" : "") BETWEEN \(text(low)) AND \(text(high))}"
    case .like(let value, let pattern, let escape, let isNegated, _):
      return "{\(text(value))\(isNegated ? " NOT" : "") LIKE \(text(pattern))\(part("ESCAPE", escape, text))}"
    case .isNull(let value, let isNegated, _): return "{\(text(value)) IS\(isNegated ? " NOT" : "") NULL}"
    case .exists(let query, _): return "EXISTS (\(statement(query.value)))"
    case .subquery(let query, _): return "(\(statement(query.value)))"
    case .placeholder(let name, _): return name.hasPrefix("$") || name == "?" ? name : ":\(name)"
    case .hexLiteral(let value, _): return value.hasPrefix("0x") ? value : "X'\(value)'"
    case .bitLiteral(let value, _): return value.hasPrefix("0b") ? value : "B'\(value)'"
    case .interval(let value, let unit, _): return "INTERVAL \(text(value))\(unit.map { " \($0)" } ?? "")"
    case .row(let items, _): return "ROW(\(list(items)))"
    case .array(let items, _): return "ARRAY[\(list(items))]"
    case .element(let value, let index, _): return "\(text(value))[\(text(index))]"
    case .slice(let value, let first, let last, _): return "\(text(value))[\(first.map(text) ?? ""):\(last.map(text) ?? "")]"
    case .pattern(let value, let name, let pattern, let escape, let isNegated, _):
      return "{\(text(value))\(isNegated ? " NOT" : "") \(name) \(text(pattern))\(part("ESCAPE", escape, text))}"
    case .call(let function, let options, _): return call(text(function), options)
    case .aliased(let value, let name, _): return "\(text(value)) AS \(name)"
    }
  }

  private static func call(_ function: String, _ options: SqlCallOptions) -> String {
    let order = options.orderBy.isEmpty ? "" : " ORDER BY \(order(options.orderBy))"
    var text = function.dropLast() + order + part("SEPARATOR", options.separator, expression) + ")"
    if !options.withinGroup.isEmpty { text += " WITHIN GROUP (ORDER BY \(Self.order(options.withinGroup)))" }
    text += part("FILTER", options.filter) { "(WHERE \(expression($0)))" }
    if let ignoresNulls = options.ignoresNulls { text += ignoresNulls ? " IGNORE NULLS" : " RESPECT NULLS" }
    return text + part("OVER", options.window) { "(\(window($0)))" }
  }

  static func window(_ window: SqlWindow) -> String {
    var parts = window.name.map { [$0] } ?? []
    if !window.partitionBy.isEmpty { parts.append("PARTITION BY \(list(window.partitionBy))") }
    if !window.orderBy.isEmpty { parts.append("ORDER BY \(order(window.orderBy))") }
    if let frame = window.frame {
      let start = bound(frame.start), rows = frame.end.map { "BETWEEN \(start) AND \(bound($0))" } ?? start
      parts.append("\(frame.unit.rawValue) \(rows)\(part("EXCLUDE", frame.exclusion) { $0.rawValue })")
    }
    return parts.joined(separator: " ")
  }

  private static func bound(_ bound: SqlFrameBound) -> String {
    switch bound {
    case .unboundedPreceding: "UNBOUNDED PRECEDING"
    case .preceding(let distance): "\(expression(distance)) PRECEDING"
    case .currentRow: "CURRENT ROW"
    case .following(let distance): "\(expression(distance)) FOLLOWING"
    case .unboundedFollowing: "UNBOUNDED FOLLOWING"
    }
  }

  static func table(_ table: TableRef) -> String {
    switch table {
    case .named(let name, let alias, _): return name + part("AS", alias) { $0 }
    case .subquery(let query, let alias, _): return "(\(statement(query.value)))" + part("AS", alias) { $0 }
    case .function(let call, let alias, _): return expression(call) + part("AS", alias) { $0 }
    case .lateral(let table, _): return "LATERAL \(Self.table(table))"
    case .joined(let table, let joins, let alias, _): return "(\(Self.table(table))\(Self.joins(joins)))" + part("AS", alias) { $0 }
    case .renamed(let table, let columns, _): return "\(Self.table(table)) (\(list(columns) { $0.name + ($0.type.map { " \($0)" } ?? "") }))"
    }
  }

  static func joins(_ joins: [JoinClause]) -> String {
    joins.map { join in
      let condition = switch join.condition {
      case .on(let expression): " ON \(Self.expression(expression))"
      case .using(let columns): " USING (\(columns.joined(separator: ", ")))"
      case .natural, nil: ""
      }
      let name = join.joinType.rawValue + (join.joinType == .crossApply || join.joinType == .outerApply ? "" : " JOIN")
      return "\(join.condition == .natural ? " NATURAL" : "") \(name) \(table(join.table))\(condition)"
    }.joined()
  }

  static func with(_ clause: WithClause?) -> String {
    guard let clause else { return "" }
    return "WITH\(clause.isRecursive ? " RECURSIVE" : "") " + list(clause.ctes) { "\($0.name)\(columns($0.columns)) AS (\(statement($0.query.value)))" } + " "
  }

  static func order(_ items: [OrderByItem]) -> String {
    list(items) {
      expression($0.expression) + ($0.direction.map { " \($0.rawValue)" } ?? "") + ($0.nulls.map { " NULLS \($0.rawValue)" } ?? "")
    }
  }

  static func select(_ node: SelectNode) -> String {
    let selected = list(node.columns) { column in
      switch column {
      case .expr(let value, let alias): expression(value) + (alias.map { " AS \($0)" } ?? "")
      case .allColumns: "*"
      case .qualifiedAllColumns(let table, _): "\(table).*"
      }
    }
    let distinct = !node.distinctOn.isEmpty ? "DISTINCT ON (\(list(node.distinctOn))) " : node.isDistinct ? "DISTINCT " : ""
    var text = with(node.withClause)
    if let nested = node.nested {
      text += "(\(select(nested.value)))"
    } else {
      text += node.values.isEmpty ? "SELECT \(distinct)\(selected)" : "VALUES " + list(node.values) { "(\(list($0)))" }
    }
    if !node.into.isEmpty { text += " INTO \(list(node.into))" }
    text += part("FROM", node.from) { table($0.table) } + joins(node.joins)
    text += part("WHERE", node.whereClause, expression)
    if let hierarchy = node.hierarchy {
      text += part("START WITH", hierarchy.start, expression) + " CONNECT BY \(hierarchy.isNoCycle ? "NOCYCLE " : "")\(expression(hierarchy.condition))"
    }
    text += part("GROUP BY", node.groupBy) { list($0) }
    text += part("HAVING", node.having, expression)
    if !node.windows.isEmpty { text += " WINDOW \(list(node.windows) { "\($0.name) AS (\(window($0.window)))" })" }
    text += part(node.ordersSiblings ? "ORDER SIBLINGS BY" : "ORDER BY", node.orderBy, order)
    text += part("LIMIT", node.limit) { expression($0) + (node.isLimitPercent ? " PERCENT" : "") + (node.isLimitWithTies ? " WITH TIES" : "") }
    text += part("OFFSET", node.offset, expression) + (node.locks ?? []).map(lock).joined() + part("FOR", node.format) { $0 }
    return text + (node.setOperation?.value).map { " \($0.kind.rawValue)\($0.all ? " ALL" : "") \(select($0.right.value))" }.orEmpty
  }

  private static func lock(_ lock: SqlRowLock) -> String {
    let wait = switch lock.wait {
    case .noWait: " NOWAIT"
    case .skipLocked: " SKIP LOCKED"
    case .wait(let time, let unit): " WAIT \(expression(time))" + (unit.map { " \($0)" } ?? "")
    case nil: ""
    }
    return " FOR \(lock.strength.rawValue)" + (lock.names.isEmpty ? "" : " OF \(lock.names.joined(separator: ", "))") + wait
  }

  // MARK: - Changes

  private static func insert(_ node: InsertNode) -> String {
    var text = "\(with(node.withClause))INSERT\(or(node.orAction)) INTO \(node.table)\(part("AS", node.alias) { $0 })\(columns(node.columns)) \(source(node.source))"
    text += part("AS", node.rowAlias) { $0 } + columns(node.rowColumns)
    text += node.conflicts.map { conflict in
      let target = conflict.target.isEmpty ? "" : " (\(order(conflict.target)))"
      let change = conflict.setClauses.isEmpty ? "NOTHING" : "UPDATE SET \(changes(conflict.setClauses))"
      return " ON CONFLICT\(target)\(part("WHERE", conflict.targetCondition, expression))\(part("ON CONSTRAINT", conflict.constraint) { $0 }) DO \(change)"
        + part("WHERE", conflict.whereClause, expression)
    }.joined()
    return text + limit(node.limit, node.isLimitPercent) + returning(node.returning)
  }

  private static func source(_ source: InsertSource) -> String {
    switch source {
    case .values(let rows): "VALUES " + list(rows) { "(\(list($0)))" }
    case .select(let query): select(query.value)
    case .defaultValues: "DEFAULT VALUES"
    case .execute(let statement): Self.statement(statement)
    }
  }

  private static func update(_ node: UpdateNode) -> String {
    let joins = joins(node.joins)
    var text = "\(with(node.withClause))UPDATE\(or(node.orAction)) \(node.table)\(part("AS", node.alias) { $0 })\(node.from == nil ? joins : "")"
    text += " SET \(changes(node.setClauses))\(part("FROM", node.from) { table($0.table) + joins })\(part("WHERE", node.whereClause, expression))"
    return text + part("ORDER BY", node.orderBy, order) + limit(node.limit, node.isLimitPercent) + part("OFFSET", node.offset, expression) + returning(node.returning)
  }

  private static func delete(_ node: DeleteNode) -> String {
    var text = "\(with(node.withClause))DELETE\(or(node.orAction)) FROM \(([node.table] + node.otherTables).joined(separator: ", "))\(part("AS", node.alias) { $0 })"
    text += part("USING", node.from) { table($0.table) + joins(node.joins) } + part("WHERE", node.whereClause, expression)
    return text + part("ORDER BY", node.orderBy, order) + limit(node.limit, node.isLimitPercent) + part("OFFSET", node.offset, expression) + returning(node.returning)
  }

  private static func merge(_ node: MergeNode) -> String {
    let clauses = node.clauses.map { clause in
      let action = switch clause.action {
      case .update(let clauses, let condition): "UPDATE SET \(changes(clauses))\(part("DELETE WHERE", condition, expression))"
      case .delete: "DELETE"
      case .insert(let names, let source): "INSERT\(columns(names)) \(Self.source(source))"
      case .doNothing: "DO NOTHING"
      }
      return " WHEN \(clause.match.rawValue)\(part("AND", clause.condition, expression)) THEN \(action)"
    }
    let target = "\(with(node.withClause))MERGE INTO \(node.targetTable)\(part("AS", node.alias) { $0 })"
    return "\(target) USING \(table(node.sourceTable)) ON \(expression(node.onCondition))\(clauses.joined())" + limit(node.limit, node.isLimitPercent)
      + returning(node.returning)
  }

  private static func or(_ action: SqlOrAction?) -> String { action.map { $0 == .mysqlIgnore ? " IGNORE" : " OR \($0.rawValue.uppercased())" } ?? "" }
  private static func limit(_ limit: SqlExpression?, _ isPercent: Bool) -> String { part("LIMIT", limit) { expression($0) + (isPercent ? " PERCENT" : "") } }
  private static func changes(_ clauses: [SetClause]) -> String {
    list(clauses) { ($0.columns.count == 1 ? $0.column : "(\($0.columns.joined(separator: ", ")))") + " \($0.op) \(expression($0.value))" }
  }
  private static func returning(_ clause: ReturningClauseNode?) -> String {
    part("RETURNING", clause) { list($0.columns) + ($0.into.isEmpty ? "" : " INTO \(list($0.into))") + columns($0.intoColumns) }
  }

  // MARK: - Tables

  private static func column(_ column: SqlColumnDefinition) -> String {
    "\(column.name) \(column.dataType)" + column.constraints.map { constraint in
      switch constraint {
      case .primaryKey: " PRIMARY KEY"
      case .notNull: " NOT NULL"
      case .unique: " UNIQUE"
      case .defaultValue(let value): " DEFAULT \(expression(value))"
      case .references(let table, let column, let onDelete, let onUpdate): " " + reference(table, column.map { [$0] } ?? [], onDelete, onUpdate)
      case .check(let condition): " CHECK (\(expression(condition)))"
      case .autoIncrement: " AUTO_INCREMENT"
      case .generated(let value): " AS (\(expression(value)))"
      case .collate(let name): " COLLATE \(name)"
      case .comment(let text): " COMMENT '\(text)'"
      }
    }.joined()
  }

  private static func constraint(_ constraint: TableConstraint) -> String {
    switch constraint {
    case .primaryKey(let names): "PRIMARY KEY\(columns(names))"
    case .unique(let names): "UNIQUE\(columns(names))"
    case .foreignKey(let names, let table, let others, let onDelete, let onUpdate): "FOREIGN KEY\(columns(names)) \(reference(table, others, onDelete, onUpdate))"
    case .check(let condition): "CHECK (\(expression(condition)))"
    case .index(let name, let names): "INDEX\(name.map { " \($0)" } ?? "")\(columns(names))"
    case .defaultValue(let value, let column): "DEFAULT \(expression(value)) FOR \(column)"
    case .other(let text): text
    }
  }

  private static func reference(_ table: String, _ names: [String], _ onDelete: SqlReferenceAction?, _ onUpdate: SqlReferenceAction?) -> String {
    "REFERENCES \(table)\(names.isEmpty ? "" : columns(names))\(part("ON DELETE", onDelete) { $0.rawValue })\(part("ON UPDATE", onUpdate) { $0.rawValue })"
  }

  private static func action(_ action: AlterTableAction) -> String {
    switch action {
    case .addColumn(let definition): "ADD COLUMN \(column(definition))"
    case .addConstraint(let constraint): "ADD \(Self.constraint(constraint))"
    case .dropColumn(let name): "DROP COLUMN \(name)"
    case .dropConstraint(let name): "DROP CONSTRAINT \(name)"
    case .other(let text): text
    case .renameColumn(let old, let new): "RENAME COLUMN \(old) TO \(new)"
    case .renameTable(let name): "RENAME TO \(name)"
    case .modifyColumn(let definition): "MODIFY COLUMN \(column(definition))"
    }
  }

  private static func drop(_ kind: String, _ ifExists: Bool, _ names: [String], _ isCascade: Bool) -> String {
    "DROP \(kind) \(ifExists ? "IF EXISTS " : "")\(names.joined(separator: ", "))\(isCascade ? " CASCADE" : "")"
  }

  static func statement(_ statement: SqlStatement) -> String {
    switch statement {
    case .select(let node): return select(node)
    case .insert(let node): return insert(node)
    case .update(let node): return update(node)
    case .delete(let node): return delete(node)
    case .createTable(let node):
      let parts = node.columns.map(column) + node.constraints.map(constraint), isOther = !node.likeTables.isEmpty || node.query != nil
      let text = "CREATE \(node.isTemporary ? "TEMPORARY " : "")TABLE \(node.ifNotExists ? "IF NOT EXISTS " : "")\(node.name)"
      return text + (parts.isEmpty && isOther ? "" : " (\(parts.joined(separator: ", ")))") + part("LIKE", node.likeTables.isEmpty ? nil : node.likeTables) { $0.joined(separator: ", ") }
        + part("AS", node.query) { Self.statement($0.value) }
    case .dropTable(let node): return drop("TABLE", node.ifExists, [node.name] + node.otherNames, node.isCascade)
    case .empty: return "EMPTY"
    case .error(let node): return "ERROR(\(node.rawTokens.map(\.text).joined(separator: " ")))"
    case .raw(let tokens): return "RAW(\(tokens.map(\.text).joined(separator: " ")))"
    case .truncateTable(let node): return "TRUNCATE TABLE \(([node.tableName] + node.otherTables).joined(separator: ", "))"
    case .call(let node): return "CALL \(node.procedureName)(\(list(node.arguments)))\(part("INTO", node.into, expression))"
    case .merge(let node): return merge(node)
    case .executeImmediate(let node):
      return "EXECUTE IMMEDIATE \(expression(node.dynamicSql))\(part("INTO", node.intoVariables) { list($0) })\(part("USING", node.usingArguments) { list($0) })"
    case .alterTable(let node): return "ALTER TABLE \(node.ifExists ? "IF EXISTS " : "")\(node.tableName) \(list(node.actions, action))"
    case .createView(let node):
      let text = "CREATE \(node.isTemporary ? "TEMPORARY " : "")\(node.isMaterialized ? "MATERIALIZED " : "")VIEW \(node.ifNotExists ? "IF NOT EXISTS " : "")"
      return "\(text)\(node.name)\(columns(node.columns)) AS \(Self.statement(node.query.value))"
    case .dropView(let node): return drop("VIEW", node.ifExists, [node.name] + node.otherNames, node.isCascade)
    case .createIndex(let node):
      let text = "CREATE \(node.isUnique ? "UNIQUE " : "")INDEX \(node.ifNotExists ? "IF NOT EXISTS " : "")\(node.name) ON \(node.tableName)"
      return text + part("USING", node.method) { $0 } + " (\(order(node.parts)))" + (node.included.isEmpty ? "" : " INCLUDE\(columns(node.included))")
        + part("WHERE", node.whereClause, expression)
    case .dropIndex(let node): return drop("INDEX", node.ifExists, [node.name] + node.otherNames, node.isCascade) + part("ON", node.tableName) { $0 }
    case .createSchema(let node): return "CREATE SCHEMA \(node.ifNotExists ? "IF NOT EXISTS " : "")\(node.name)"
    case .dropSchema(let node): return drop("SCHEMA", node.ifExists, [node.name] + node.otherNames, node.isCascade)
    case .createProgram(let node): return "CREATE \(node.kind.rawValue.uppercased()) \(node.name) RAW(\(node.body.tokens.map(\.text).joined(separator: " ")))"
    case .grant(let node):
      return "GRANT " + rights(node.privileges, node.objectType, node.onObject, node.otherObjects, "TO", [node.toGrantee] + node.otherGrantees)
        + (node.isGrantable ? " WITH GRANT OPTION" : "")
    case .revoke(let node):
      return (node.isOptionOnly ? "REVOKE GRANT OPTION FOR " : "REVOKE ")
        + rights(node.privileges, node.objectType, node.onObject, node.otherObjects, "FROM", [node.fromGrantee] + node.otherGrantees) + (node.isCascade ? " CASCADE" : "")
    case .deny(let node):
      return "DENY " + rights(node.privileges, node.objectType, node.onObject, node.otherObjects, "TO", [node.toGrantee] + node.otherGrantees)
        + (node.isCascade ? " CASCADE" : "")
    case .beginTransaction: return "BEGIN"
    case .commit: return "COMMIT"
    case .rollback(let node): return "ROLLBACK\(part("TO", node.toSavepoint) { $0 })"
    case .savepoint(let node): return "SAVEPOINT \(node.name)"
    case .releaseSavepoint(let node): return "RELEASE SAVEPOINT \(node.name)"
    case .explain(let node): return "EXPLAIN \(node.isAnalyze ? "ANALYZE " : "")\(options(node.options))\(Self.statement(node.statement.value))"
    case .use(let node): return "USE \(node.databaseName)"
    case .set(let node):
      return "SET " + ([node] + node.others).map { "\($0.scope.map { "\($0) " } ?? "")\($0.variable) \($0.op) \(expression($0.value))" }.joined(separator: ", ")
    case .show(let node): return "SHOW \(node.objectType)\(node.rest.map { " [\($0)]" } ?? "")"
    case .describe(let node): return "DESCRIBE \(node.tableName)\(node.column.map { " \($0)" } ?? "")"
    case .vacuum(let node):
      let tables = (node.tableName.map { [$0] } ?? []) + node.otherTables
      return "VACUUM" + (node.options.isEmpty ? "" : " [\(node.options.joined(separator: ", "))]") + (tables.isEmpty ? "" : " ")
        + tables.joined(separator: ", ") + part("INTO", node.into, expression)
    case .pragma(let node): return "PRAGMA \(node.name)\(part("=", node.value, expression))"
    }
  }
}

private extension SqlText {
  static func options(_ options: [String]) -> String { options.isEmpty ? "" : "[\(options.joined(separator: ", "))] " }

  static func rights(_ privileges: [String], _ type: String?, _ object: String?, _ others: [String], _ word: String, _ users: [String]) -> String {
    let objects = object.map { " ON " + (type.map { "\($0) " } ?? "") + ([$0] + others).joined(separator: ", ") } ?? ""
    return "\(privileges.joined(separator: ", "))\(objects) \(word) \(users.joined(separator: ", "))"
  }
}

private extension Optional where Wrapped == String {
  var orEmpty: String { self ?? "" }
}
