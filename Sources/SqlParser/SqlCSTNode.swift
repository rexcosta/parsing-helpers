import ParserCore

// MARK: - Indirect Box for recursive types

/// A value-type wrapper that lets SQL nodes contain themselves (a `SELECT` inside a `SELECT`).
///
/// The wrapped value is held in an `indirect` enum case, which gives the indirection
/// recursive structs need without a class. `Box` encodes and decodes as the wrapped
/// value itself, with no wrapper key.
public struct Box<T: Sendable & Equatable & Codable>: Sendable, Equatable, Codable {
  private indirect enum Storage: Sendable, Equatable {
    case wrapped(T)
  }

  private let storage: Storage

  public var value: T {
    switch storage {
    case .wrapped(let value): return value
    }
  }

  public init(_ value: T) {
    self.storage = .wrapped(value)
  }

  public func encode(to encoder: Encoder) throws {
    try value.encode(to: encoder)
  }

  public init(from decoder: Decoder) throws {
    self.init(try T(from: decoder))
  }
}

// MARK: - CASE WHEN pair (replaces tuple for Codable support)

public struct WhenClause: Sendable, Equatable, Codable {
  public let condition: SqlExpression
  public let result: SqlExpression

  public init(condition: SqlExpression, result: SqlExpression) {
    self.condition = condition
    self.result = result
  }
}

// MARK: - Root Node

public struct SqlCSTRootNode: ASTNodeProtocol, Sendable, Equatable, Codable {
  public let statements: [SqlStatement]
  public let range: SourceRange

  public init(statements: [SqlStatement], range: SourceRange) {
    self.statements = statements
    self.range = range
  }
}

// MARK: - Statement

/// `indirect` because of the size of the nodes: a value takes 8 bytes where it would take 400, on the stack too.
public indirect enum SqlStatement: Sendable, Equatable, Codable {
  case select(SelectNode)
  case insert(InsertNode)
  case update(UpdateNode)
  case delete(DeleteNode)
  case createTable(CreateTableNode)
  case dropTable(DropTableNode)
  case empty(SourceRange)
  case error(ErrorNode)
  case raw([SqlToken])

  // DML additions
  case truncateTable(TruncateTableNode)
  case call(CallNode)
  case merge(MergeNode)
  case executeImmediate(ExecuteImmediateNode)

  // DDL additions
  case alterTable(AlterTableNode)
  case createView(CreateViewNode)
  case dropView(DropViewNode)
  case createIndex(CreateIndexNode)
  case dropIndex(DropIndexNode)
  case createSchema(CreateSchemaNode)
  case dropSchema(DropSchemaNode)
  case createProgram(CreateProgramNode)

  // DCL
  case grant(GrantNode)
  case revoke(RevokeNode)
  case deny(DenyNode)

  // TCL
  case beginTransaction(BeginTransactionNode)
  case commit(CommitNode)
  case rollback(RollbackNode)
  case savepoint(SavepointNode)
  case releaseSavepoint(ReleaseSavepointNode)

  // Utility
  case explain(ExplainNode)
  case use(UseNode)
  case set(SetNode)
  case show(ShowNode)
  case describe(DescribeNode)
  case vacuum(VacuumNode)
  case pragma(PragmaNode)

  /// From the first to the last token, without the `;` behind it. That of an empty statement is its `;`.
  public var range: SourceRange {
    switch self {
    case .empty(let range): range
    case .raw(let tokens): tokens.last.map { SourceRange(start: tokens[0].range.start, end: $0.range.end) } ?? .empty
    case .select(let node): node.range
    case .insert(let node): node.range
    case .update(let node): node.range
    case .delete(let node): node.range
    case .createTable(let node): node.range
    case .dropTable(let node): node.range
    case .truncateTable(let node): node.range
    case .call(let node): node.range
    case .merge(let node): node.range
    case .executeImmediate(let node): node.range
    case .alterTable(let node): node.range
    case .createView(let node): node.range
    case .dropView(let node): node.range
    case .createIndex(let node): node.range
    case .dropIndex(let node): node.range
    case .createSchema(let node): node.range
    case .dropSchema(let node): node.range
    case .createProgram(let node): node.range
    case .grant(let node): node.range
    case .revoke(let node): node.range
    case .deny(let node): node.range
    case .beginTransaction(let node): node.range
    case .commit(let node): node.range
    case .rollback(let node): node.range
    case .savepoint(let node): node.range
    case .releaseSavepoint(let node): node.range
    case .explain(let node): node.range
    case .use(let node): node.range
    case .set(let node): node.range
    case .show(let node): node.range
    case .describe(let node): node.range
    case .vacuum(let node): node.range
    case .pragma(let node): node.range
    case .error(let node): node.range
    }
  }
}

// MARK: - Error Node

public struct ErrorNode: Sendable, Equatable, Codable {
  public let rawTokens: [SqlToken]
  public let range: SourceRange
  public let expectedKinds: [String]
  public let diagnostic: Diagnostic

  public init(rawTokens: [SqlToken], range: SourceRange, expectedKinds: [String], diagnostic: Diagnostic) {
    self.rawTokens = rawTokens
    self.range = range
    self.expectedKinds = expectedKinds
    self.diagnostic = diagnostic
  }
}

// MARK: - DataType

public enum DataType: Sendable, Equatable, Hashable, Codable, CustomStringConvertible {
  // Numeric
  case int, integer, bigint, smallint, tinyint
  case decimal(precision: Int?, scale: Int?)
  case numeric(precision: Int?, scale: Int?)
  case float(precision: Int?)
  case double, real

  // String
  case char(length: Int?), varchar(length: Int?)
  case text, nchar(length: Int?), nvarchar(length: Int?), clob

  // Date/Time
  case date, time, timestamp, datetime, interval

  // Binary
  case blob, binary(length: Int?), varbinary(length: Int?), bytea

  // Boolean
  case boolean

  // JSON
  case json, jsonb

  // Dialect-specific
  case serial, bigserial, uuid, rowid

  // Fallback
  case unknown(name: String)

  public var description: String {
    switch self {
    case .int: return "INT"
    case .integer: return "INTEGER"
    case .bigint: return "BIGINT"
    case .smallint: return "SMALLINT"
    case .tinyint: return "TINYINT"
    case .decimal(let p, let s):
      if let p = p, let s = s { return "DECIMAL(\(p),\(s))" }
      if let p = p { return "DECIMAL(\(p))" }
      return "DECIMAL"
    case .numeric(let p, let s):
      if let p = p, let s = s { return "NUMERIC(\(p),\(s))" }
      if let p = p { return "NUMERIC(\(p))" }
      return "NUMERIC"
    case .float(let p):
      if let p = p { return "FLOAT(\(p))" }
      return "FLOAT"
    case .double: return "DOUBLE"
    case .real: return "REAL"
    case .char(let n):
      if let n = n { return "CHAR(\(n))" }
      return "CHAR"
    case .varchar(let n):
      if let n = n { return "VARCHAR(\(n))" }
      return "VARCHAR"
    case .text: return "TEXT"
    case .nchar(let n):
      if let n = n { return "NCHAR(\(n))" }
      return "NCHAR"
    case .nvarchar(let n):
      if let n = n { return "NVARCHAR(\(n))" }
      return "NVARCHAR"
    case .clob: return "CLOB"
    case .date: return "DATE"
    case .time: return "TIME"
    case .timestamp: return "TIMESTAMP"
    case .datetime: return "DATETIME"
    case .interval: return "INTERVAL"
    case .blob: return "BLOB"
    case .binary(let n):
      if let n = n { return "BINARY(\(n))" }
      return "BINARY"
    case .varbinary(let n):
      if let n = n { return "VARBINARY(\(n))" }
      return "VARBINARY"
    case .bytea: return "BYTEA"
    case .boolean: return "BOOLEAN"
    case .json: return "JSON"
    case .jsonb: return "JSONB"
    case .serial: return "SERIAL"
    case .bigserial: return "BIGSERIAL"
    case .uuid: return "UUID"
    case .rowid: return "ROWID"
    case .unknown(let name): return name
    }
  }
}

// MARK: - SELECT

/// The parser fills it clause by clause.
public struct SelectNode: Sendable, Equatable, Codable {
  public internal(set) var withClause: WithClause?
  public internal(set) var isDistinct: Bool
  /// `SELECT DISTINCT ON (a, b) c` in PostgreSQL
  public internal(set) var distinctOn: [SqlExpression] = []
  public internal(set) var columns: [SelectColumn]
  /// `SELECT a INTO b FROM c`: a new table, or variables
  public internal(set) var into: [SqlExpression] = []
  public internal(set) var from: FromClause?
  /// What joins the first table. A table behind a comma is a `cross` join.
  public internal(set) var joins: [JoinClause]
  public internal(set) var whereClause: SqlExpression?
  public internal(set) var hierarchy: SqlHierarchy?
  public internal(set) var groupBy: [SqlExpression]?
  public internal(set) var having: SqlExpression?
  /// `WINDOW w AS (…)`
  public internal(set) var windows: [SqlNamedWindow] = []
  public internal(set) var orderBy: [OrderByItem]?
  /// `ORDER SIBLINGS BY a` in Oracle
  public internal(set) var ordersSiblings = false
  /// The number in `LIMIT 5`, `TOP 5` or `FETCH FIRST 5 ROWS ONLY`. Without one in `FETCH FIRST ROW ONLY`, it is 1 with an
  /// empty range.
  public internal(set) var limit: SqlExpression?
  /// `TOP 5 PERCENT`
  public internal(set) var isLimitPercent = false
  /// `FETCH FIRST 5 ROWS WITH TIES`: with all rows that are equal to the last one
  public internal(set) var isLimitWithTies = false
  public internal(set) var offset: SqlExpression?
  /// `FOR UPDATE`, `FOR SHARE` and the like, in the order of the text. Nil if the query locks nothing.
  public internal(set) var locks: [SqlRowLock]?
  /// What stands behind `FOR` in SQL Server: `XML PATH('a')`, `JSON AUTO`
  public internal(set) var format: String?
  /// The rows of `VALUES (1, 2), (3, 4)`, which is a query too. Then there are no columns.
  public internal(set) var values: [[SqlExpression]] = []
  /// The query in the parentheses of `(SELECT a ORDER BY b) LIMIT 1`. Then there are no columns, and the order, the limit and the
  /// locks of this node are those behind the parentheses.
  public internal(set) var nested: Box<SelectNode>?
  /// What goes on with this query. All of them are in the order of the text, whichever binds more.
  public internal(set) var setOperation: Box<SetOperation>?
  public internal(set) var range: SourceRange

  public init(
    withClause: WithClause? = nil,
    isDistinct: Bool = false,
    columns: [SelectColumn],
    from: FromClause? = nil,
    joins: [JoinClause] = [],
    whereClause: SqlExpression? = nil,
    groupBy: [SqlExpression]? = nil,
    having: SqlExpression? = nil,
    orderBy: [OrderByItem]? = nil,
    limit: SqlExpression? = nil,
    offset: SqlExpression? = nil,
    locks: [SqlRowLock]? = nil,
    setOperation: SetOperation? = nil,
    range: SourceRange
  ) {
    self.withClause = withClause
    self.isDistinct = isDistinct
    self.columns = columns
    self.from = from
    self.joins = joins
    self.whereClause = whereClause
    self.groupBy = groupBy
    self.having = having
    self.orderBy = orderBy
    self.limit = limit
    self.offset = offset
    self.locks = locks
    self.setOperation = setOperation.map { Box($0) }
    self.range = range
  }
}

// MARK: - SELECT Helpers

/// `START WITH a IS NULL CONNECT BY NOCYCLE PRIOR b = a` in Oracle
public struct SqlHierarchy: Sendable, Equatable, Codable {
  public let start: SqlExpression?
  public let condition: SqlExpression
  public let isNoCycle: Bool
  public let range: SourceRange
}

public enum SelectColumn: Sendable, Equatable, Codable {
  case expr(SqlExpression, alias: String?)
  case allColumns(SourceRange)                          // *
  case qualifiedAllColumns(String, SourceRange)         // table.*
}

public struct FromClause: Sendable, Equatable, Codable {
  public let table: TableRef
  public let range: SourceRange

  public init(table: TableRef, range: SourceRange) {
    self.table = table
    self.range = range
  }
}

/// What stands behind `FROM` or `JOIN`.
public indirect enum TableRef: Sendable, Equatable, Codable {
  case named(String, alias: String?, SourceRange)
  case subquery(Box<SqlStatement>, alias: String?, SourceRange)
  /// `json_each(a) AS b`. If `WITH ORDINALITY` follows, the call is the operand of a unary operator with this name.
  case function(SqlExpression, alias: String?, SourceRange)
  /// `LATERAL (SELECT …) AS a`
  case lateral(TableRef, SourceRange)
  /// `(a JOIN b ON …)` or `(a, b)`. The same for a table behind a comma that has joins of its own: `x, a JOIN b ON …`.
  case joined(TableRef, [JoinClause], alias: String?, SourceRange)
  /// A table with names for its columns: `a AS b (c, d)`
  case renamed(TableRef, [SqlColumnAlias], SourceRange)
}

extension TableRef {
  public var range: SourceRange {
    switch self {
    case .named(_, _, let range), .subquery(_, _, let range), .function(_, _, let range), .lateral(_, let range), .joined(_, _, _, let range),
      .renamed(_, _, let range):
      range
    }
  }
}

/// A name for a column of a table. Some functions need the type too: `json_to_record(a) AS b (c int, d text)`.
public struct SqlColumnAlias: Sendable, Equatable, Codable {
  public let name: String
  public let type: String?
  public let range: SourceRange
}

public struct JoinClause: Sendable, Equatable, Codable {
  public let joinType: JoinType
  public let table: TableRef
  public let condition: JoinCondition?
  public let range: SourceRange

  public init(joinType: JoinType, table: TableRef, condition: JoinCondition?, range: SourceRange) {
    self.joinType = joinType
    self.table = table
    self.condition = condition
    self.range = range
  }
}

public enum JoinType: String, Sendable, Equatable, Codable {
  case inner = "INNER"
  case left = "LEFT"
  case right = "RIGHT"
  case full = "FULL"
  case cross = "CROSS"
  /// `CROSS APPLY f(a.b)` in SQL Server and Oracle
  case crossApply = "CROSS APPLY"
  case outerApply = "OUTER APPLY"
}

public enum JoinCondition: Sendable, Equatable, Codable {
  case on(SqlExpression)
  case using([String])
  /// `NATURAL JOIN`, `NATURAL LEFT JOIN`
  case natural
}

public struct OrderByItem: Sendable, Equatable, Codable {
  public let expression: SqlExpression
  public let direction: SortDirection?
  /// `NULLS FIRST` or `NULLS LAST`
  public let nulls: SqlNullsOrder?
  public let range: SourceRange

  public init(expression: SqlExpression, direction: SortDirection?, nulls: SqlNullsOrder? = nil, range: SourceRange) {
    self.expression = expression
    self.direction = direction
    self.nulls = nulls
    self.range = range
  }
}

public enum SqlNullsOrder: String, Sendable, Equatable, Codable {
  case first = "FIRST"
  case last = "LAST"
}

public enum SortDirection: String, Sendable, Equatable, Codable {
  case asc = "ASC"
  case desc = "DESC"
}

/// `FOR UPDATE OF a, b SKIP LOCKED`: the query locks the rows that it finds.
public struct SqlRowLock: Sendable, Equatable, Codable {
  public let strength: SqlLockStrength
  /// The names behind `OF`: tables, or columns in Oracle. Empty without it, so the lock is for all tables of the query.
  public let names: [String]
  /// What to do with rows that are locked already. Nil if nothing is said, so the query waits for them.
  public let wait: SqlLockWait?
  public let range: SourceRange

  public init(strength: SqlLockStrength, names: [String] = [], wait: SqlLockWait? = nil, range: SourceRange) {
    self.strength = strength
    self.names = names
    self.wait = wait
    self.range = range
  }
}

public enum SqlLockStrength: String, Sendable, Equatable, Codable {
  case update = "UPDATE"
  case noKeyUpdate = "NO KEY UPDATE"
  /// `FOR SHARE`, or `LOCK IN SHARE MODE` in MySQL
  case share = "SHARE"
  case keyShare = "KEY SHARE"
}

public enum SqlLockWait: Sendable, Equatable, Codable {
  /// `NOWAIT`: the query fails.
  case noWait
  /// `SKIP LOCKED`: the query leaves them out.
  case skipLocked
  /// `WAIT 5` in Oracle and MariaDB: the query fails after this time. The unit in `WAIT 5 MILLISECONDS` is in capital letters. Without
  /// one, these are seconds.
  case wait(SqlExpression, unit: String?)
}

public struct SetOperation: Sendable, Equatable, Codable {
  public let kind: SetOperationKind
  public let all: Bool
  public let right: Box<SelectNode>
  public let range: SourceRange

  public init(kind: SetOperationKind, all: Bool, right: SelectNode, range: SourceRange) {
    self.kind = kind
    self.all = all
    self.right = Box(right)
    self.range = range
  }
}

public enum SetOperationKind: String, Sendable, Equatable, Codable {
  case union = "UNION"
  case intersect = "INTERSECT"
  case except = "EXCEPT"
  case minus = "MINUS"
}

// MARK: - WITH (CTE)

public struct WithClause: Sendable, Equatable, Codable {
  public let isRecursive: Bool
  public let ctes: [CommonTableExpression]
  public let range: SourceRange

  public init(isRecursive: Bool, ctes: [CommonTableExpression], range: SourceRange) {
    self.isRecursive = isRecursive
    self.ctes = ctes
    self.range = range
  }
}

public struct CommonTableExpression: Sendable, Equatable, Codable {
  public let name: String
  public let columns: [String]?
  /// A query. In PostgreSQL also a change: `WITH a AS (DELETE FROM b RETURNING *)`.
  public let query: Box<SqlStatement>
  public let range: SourceRange

  public init(name: String, columns: [String]?, query: SqlStatement, range: SourceRange) {
    self.name = name
    self.columns = columns
    self.query = Box(query)
    self.range = range
  }
}

// MARK: - INSERT

public struct InsertNode: Sendable, Equatable, Codable {
  public internal(set) var withClause: WithClause?
  public internal(set) var orAction: SqlOrAction?
  /// The number in `INSERT TOP (5) INTO a` in SQL Server
  public internal(set) var limit: SqlExpression?
  public internal(set) var isLimitPercent = false
  public internal(set) var table: String
  public internal(set) var alias: String?
  public internal(set) var columns: [String]?
  public internal(set) var source: InsertSource
  /// `new` in `VALUES (1, 2) AS new (a, b)`: what MySQL calls the new row in `ON DUPLICATE KEY UPDATE`.
  public internal(set) var rowAlias: String?
  public internal(set) var rowColumns: [String]?
  /// What to do with a row that is there already. SQLite can have more than one.
  public internal(set) var conflicts: [SqlConflictClause] = []
  public internal(set) var returning: ReturningClauseNode?
  public internal(set) var range: SourceRange

  public init(table: String, columns: [String]?, source: InsertSource, returning: ReturningClauseNode? = nil, range: SourceRange) {
    self.table = table
    self.columns = columns
    self.source = source
    self.returning = returning
    self.range = range
  }
}

public enum InsertSource: Sendable, Equatable, Codable {
  /// `INSERT INTO a SET b = 1` of MySQL is the same as `INSERT INTO a (b) VALUES (1)`.
  case values([[SqlExpression]])
  case select(Box<SelectNode>)
  /// `DEFAULT VALUES`
  case defaultValues
  /// `INSERT INTO a EXEC b` in SQL Server: the rows that a procedure gives
  case execute(SqlStatement)
}

/// What to do with a row that cannot be written: `INSERT OR IGNORE` in SQLite, `INSERT IGNORE` in MySQL.
public enum SqlOrAction: String, Sendable, Equatable, Codable {
  /// `REPLACE INTO` too
  case replace
  case ignore, abort, fail, rollback
  case mysqlIgnore
}

/// `ON CONFLICT (a) DO UPDATE SET b = 1`, or `ON DUPLICATE KEY UPDATE b = 1` in MySQL
public struct SqlConflictClause: Sendable, Equatable, Codable {
  /// The columns in parentheses. Empty if any conflict is meant.
  public internal(set) var target: [OrderByItem] = []
  /// The condition of the index: `ON CONFLICT (a) WHERE b DO …`
  public internal(set) var targetCondition: SqlExpression?
  /// `ON CONFLICT ON CONSTRAINT a`
  public internal(set) var constraint: String?
  /// Empty in `DO NOTHING`.
  public internal(set) var setClauses: [SetClause] = []
  public internal(set) var whereClause: SqlExpression?
  public internal(set) var range: SourceRange
}

// MARK: - UPDATE

public struct UpdateNode: Sendable, Equatable, Codable {
  public internal(set) var withClause: WithClause?
  public internal(set) var orAction: SqlOrAction?
  public internal(set) var table: String
  public internal(set) var alias: String?
  public internal(set) var setClauses: [SetClause]
  public internal(set) var from: FromClause?
  /// What joins the first table behind `FROM`. Without a `FROM`, what joins `table`: `UPDATE a JOIN b ON … SET …` in MySQL.
  public internal(set) var joins: [JoinClause] = []
  public internal(set) var whereClause: SqlExpression?
  public internal(set) var orderBy: [OrderByItem]?
  /// The number in `LIMIT 5`, or in `UPDATE TOP (5) a`
  public internal(set) var limit: SqlExpression?
  public internal(set) var isLimitPercent = false
  public internal(set) var offset: SqlExpression?
  public internal(set) var returning: ReturningClauseNode?
  public internal(set) var range: SourceRange

  public init(table: String, alias: String? = nil, setClauses: [SetClause], whereClause: SqlExpression? = nil, returning: ReturningClauseNode? = nil, range: SourceRange) {
    self.table = table
    self.alias = alias
    self.setClauses = setClauses
    self.whereClause = whereClause
    self.returning = returning
    self.range = range
  }
}

public struct SetClause: Sendable, Equatable, Codable {
  /// More than one in `(a, b) = (1, 2)`. An element of an array stands there as in the text: `a[1]`.
  public let columns: [String]
  /// `=`, or in SQL Server also `+=` and the like
  public let op: String
  public let value: SqlExpression
  public let range: SourceRange

  /// The first of the columns
  public var column: String { columns.first ?? "" }

  public init(columns: [String], op: String = "=", value: SqlExpression, range: SourceRange) {
    self.columns = columns
    self.op = op
    self.value = value
    self.range = range
  }

  public init(column: String, value: SqlExpression, range: SourceRange) {
    self.init(columns: [column], value: value, range: range)
  }
}

// MARK: - DELETE

public struct DeleteNode: Sendable, Equatable, Codable {
  public internal(set) var withClause: WithClause?
  public internal(set) var orAction: SqlOrAction?
  public internal(set) var table: String
  public internal(set) var alias: String?
  /// `b` in `DELETE a, b FROM …` or `DELETE FROM a, b USING …` of MySQL
  public internal(set) var otherTables: [String] = []
  /// The first table behind `USING`, or behind the `FROM` in `DELETE a FROM b`
  public internal(set) var from: FromClause?
  public internal(set) var joins: [JoinClause] = []
  public internal(set) var whereClause: SqlExpression?
  public internal(set) var orderBy: [OrderByItem]?
  /// The number in `LIMIT 5`, or in `DELETE TOP (5) FROM a`
  public internal(set) var limit: SqlExpression?
  public internal(set) var isLimitPercent = false
  public internal(set) var offset: SqlExpression?
  public internal(set) var returning: ReturningClauseNode?
  public internal(set) var range: SourceRange

  public init(table: String, alias: String? = nil, whereClause: SqlExpression? = nil, returning: ReturningClauseNode? = nil, range: SourceRange) {
    self.table = table
    self.alias = alias
    self.whereClause = whereClause
    self.returning = returning
    self.range = range
  }
}

// MARK: - CREATE TABLE

public struct CreateTableNode: Sendable, Equatable, Codable {
  public internal(set) var ifNotExists: Bool
  public internal(set) var isTemporary = false
  public internal(set) var name: String
  public internal(set) var columns: [SqlColumnDefinition]
  public internal(set) var constraints: [TableConstraint]
  /// The tables whose columns this one has too: `LIKE a`, `INHERITS (a)`, `PARTITION OF a`
  public internal(set) var likeTables: [String] = []
  /// The query of `CREATE TABLE a AS SELECT …`
  public internal(set) var query: Box<SqlStatement>?
  public internal(set) var range: SourceRange

  public init(ifNotExists: Bool = false, name: String, columns: [SqlColumnDefinition], constraints: [TableConstraint] = [], range: SourceRange) {
    self.ifNotExists = ifNotExists
    self.name = name
    self.columns = columns
    self.constraints = constraints
    self.range = range
  }
}

public struct SqlColumnDefinition: Sendable, Equatable, Codable {
  public let name: String
  public let dataType: DataType
  public let constraints: [ColumnConstraint]
  public let range: SourceRange

  public init(name: String, dataType: DataType, constraints: [ColumnConstraint] = [], range: SourceRange) {
    self.name = name
    self.dataType = dataType
    self.constraints = constraints
    self.range = range
  }
}

public enum ColumnConstraint: Sendable, Equatable, Codable {
  case primaryKey
  case notNull
  case unique
  case defaultValue(SqlExpression)
  /// The table and its column, if it is named
  case references(String, String?, onDelete: SqlReferenceAction? = nil, onUpdate: SqlReferenceAction? = nil)
  case check(SqlExpression)
  /// `AUTO_INCREMENT`, `AUTOINCREMENT`, `IDENTITY(1, 1)`, `GENERATED ALWAYS AS IDENTITY`
  case autoIncrement
  /// `GENERATED ALWAYS AS (a + b)`, or only `AS (a + b)`
  case generated(SqlExpression)
  case collate(String)
  case comment(String)
}

/// In a list of columns, what is no column stands as its text: `lower(name)`.
public enum TableConstraint: Sendable, Equatable, Codable {
  case primaryKey([String])
  case unique([String])
  /// The columns, the other table, and its columns
  case foreignKey([String], String, [String], onDelete: SqlReferenceAction? = nil, onUpdate: SqlReferenceAction? = nil)
  case check(SqlExpression)
  /// `KEY a (b)` or `INDEX a (b)`: the name, if it has one, and the columns
  case index(String?, [String])
  /// `DEFAULT 1 FOR a` in the `ALTER TABLE` of SQL Server: the value and the column
  case defaultValue(SqlExpression, String)
  /// Any other, as its text: `EXCLUDE USING gist (a WITH &&)`
  case other(String)
}

/// What happens to a row when the one is deleted or changed that it refers to
public enum SqlReferenceAction: String, Sendable, Equatable, Codable {
  case cascade = "CASCADE"
  case restrict = "RESTRICT"
  case noAction = "NO ACTION"
  case setNull = "SET NULL"
  case setDefault = "SET DEFAULT"
}

// MARK: - DROP TABLE

public struct DropTableNode: Sendable, Equatable, Codable {
  public internal(set) var ifExists: Bool
  public internal(set) var name: String
  /// `b` and `c` in `DROP TABLE a, b, c`
  public internal(set) var otherNames: [String] = []
  public internal(set) var isCascade = false
  public internal(set) var range: SourceRange

  public init(ifExists: Bool = false, name: String, range: SourceRange) {
    self.ifExists = ifExists
    self.name = name
    self.range = range
  }
}

// MARK: - Expression

/// Names have no quotes. Where an expression is missing, there is an `identifier` with an empty name and an empty range.
public indirect enum SqlExpression: Sendable, Equatable, Codable {
  case identifier(String, SourceRange)
  case qualifiedIdentifier(String, String, SourceRange)       // table.column, schema.table.column
  case stringLiteral(String, SourceRange)
  case integerLiteral(String, SourceRange)
  case decimalLiteral(String, SourceRange)
  case boolLiteral(Bool, SourceRange)
  case nullLiteral(SourceRange)
  /// left op right. More than 100 operands with `AND`, `OR` or `||` between them are a balanced tree. Any other chain goes
  /// from left to right.
  case binary(SqlExpression, String, SqlExpression, SourceRange)
  case unary(String, SqlExpression, SourceRange)                     // op expr
  case parenthesized(SqlExpression, SourceRange)
  case functionCall(String, [SqlExpression], Bool, SourceRange)  // name, args, isDistinct, range
  case aggregate(String, SqlExpression?, Bool, SourceRange)      // COUNT(*), SUM(DISTINCT x)
  case star(SourceRange)                                          // *
  case qualifiedStar(String, SourceRange)                         // table.*
  case caseExpr(SqlExpression?, [WhenClause], SqlExpression?, SourceRange)
  case cast(SqlExpression, String, SourceRange)                   // CAST(e AS type)
  case inList(SqlExpression, [SqlExpression], Bool, SourceRange)       // expr [NOT] IN (...)
  case inSubquery(SqlExpression, Box<SqlStatement>, Bool, SourceRange)
  case between(SqlExpression, SqlExpression, SqlExpression, Bool, SourceRange)  // expr [NOT] BETWEEN a AND b
  case like(SqlExpression, SqlExpression, SqlExpression?, Bool, SourceRange)    // expr [NOT] LIKE pat [ESCAPE e]
  case isNull(SqlExpression, Bool, SourceRange)                   // expr IS [NOT] NULL
  case exists(Box<SqlStatement>, SourceRange)                     // EXISTS (select)
  case subquery(Box<SqlStatement>, SourceRange)                   // (select)
  case placeholder(String, SourceRange)                           // ?, $1, :name
  case hexLiteral(String, SourceRange)                            // 0xFF as it stands there, the digits of X'FF'
  case bitLiteral(String, SourceRange)                            // the same for 0b101 and B'101'
  case interval(SqlExpression, String?, SourceRange)              // INTERVAL '1' DAY
  case row([SqlExpression], SourceRange)                          // (a, b), ROW(a, b)
  case array([SqlExpression], SourceRange)                        // ARRAY[a, b]
  case element(SqlExpression, SqlExpression, SourceRange)         // a[1]
  case slice(SqlExpression, SqlExpression?, SqlExpression?, SourceRange)  // a[1:2], a[:2]
  /// expr [NOT] op pat [ESCAPE e], where op is `ILIKE`, `SIMILAR TO`, `GLOB`, `MATCH`, `REGEXP` or `RLIKE`
  case pattern(SqlExpression, String, SqlExpression, SqlExpression?, Bool, SourceRange)
  case call(SqlExpression, SqlCallOptions, SourceRange)           // a function or aggregate with options
  case aliased(SqlExpression, String, SourceRange)                // expr AS name, as an argument
}

extension SqlExpression {
  public var range: SourceRange {
    switch self {
    case .identifier(_, let range), .qualifiedIdentifier(_, _, let range), .stringLiteral(_, let range), .integerLiteral(_, let range),
      .decimalLiteral(_, let range), .boolLiteral(_, let range), .nullLiteral(let range), .binary(_, _, _, let range), .unary(_, _, let range),
      .parenthesized(_, let range), .functionCall(_, _, _, let range), .aggregate(_, _, _, let range), .star(let range),
      .qualifiedStar(_, let range), .caseExpr(_, _, _, let range), .cast(_, _, let range), .inList(_, _, _, let range),
      .inSubquery(_, _, _, let range), .between(_, _, _, _, let range), .like(_, _, _, _, let range), .isNull(_, _, let range),
      .exists(_, let range), .subquery(_, let range), .placeholder(_, let range), .hexLiteral(_, let range), .bitLiteral(_, let range),
      .interval(_, _, let range), .row(_, let range), .array(_, let range), .element(_, _, let range), .slice(_, _, _, let range),
      .pattern(_, _, _, _, _, let range), .call(_, _, let range), .aliased(_, _, let range):
      range
    }
  }
}

// MARK: - StatementListNode

public struct StatementListNode: Sendable, Equatable, Codable {
  public let statements: [SqlStatement]
  public let range: SourceRange

  public init(statements: [SqlStatement], range: SourceRange) {
    self.statements = statements
    self.range = range
  }
}

// MARK: - DML Additions

public struct TruncateTableNode: Sendable, Equatable, Codable {
  public internal(set) var tableName: String
  /// `b` and `c` in `TRUNCATE a, b, c`
  public internal(set) var otherTables: [String] = []
  public internal(set) var range: SourceRange
}

/// `CALL a(1)`, `EXEC a 1` (SQL Server), `EXECUTE a USING @b` (a prepared statement in MySQL)
public struct CallNode: Sendable, Equatable, Codable {
  public internal(set) var procedureName: String
  /// In SQL Server, `@b OUTPUT` is a `unary` with this word.
  public internal(set) var arguments: [SqlExpression]
  /// What gets the result: `EXEC @a = b` (SQL Server), `CALL b() INTO :a` (Oracle)
  public internal(set) var into: SqlExpression?
  public internal(set) var range: SourceRange
}

public struct MergeNode: Sendable, Equatable, Codable {
  public internal(set) var withClause: WithClause?
  /// The number in `MERGE TOP (5) INTO a` in SQL Server
  public internal(set) var limit: SqlExpression?
  public internal(set) var isLimitPercent = false
  public internal(set) var targetTable: String
  public internal(set) var alias: String?
  public internal(set) var sourceTable: TableRef
  public internal(set) var onCondition: SqlExpression
  public internal(set) var clauses: [MergeClause] = []
  public internal(set) var returning: ReturningClauseNode?
  public internal(set) var range: SourceRange
}

/// `WHEN MATCHED AND a THEN UPDATE SET b = 1`
public struct MergeClause: Sendable, Equatable, Codable {
  public let match: SqlMergeMatch
  /// What stands behind `AND`, or in Oracle behind the `WHERE` of the action
  public let condition: SqlExpression?
  public let action: SqlMergeAction
  public let range: SourceRange
}

public enum SqlMergeMatch: String, Sendable, Equatable, Codable {
  case matched = "MATCHED"
  /// Rows of the source without one in the target. `NOT MATCHED BY TARGET` is the same.
  case notMatched = "NOT MATCHED"
  case notMatchedBySource = "NOT MATCHED BY SOURCE"
}

public enum SqlMergeAction: Sendable, Equatable, Codable {
  /// Oracle deletes the rows for which `deleteCondition` is true after the change.
  case update([SetClause], deleteCondition: SqlExpression?)
  case delete
  case insert(columns: [String]?, source: InsertSource)
  case doNothing
}

/// `RETURNING a, b AS c`, or `OUTPUT a, b AS c` in SQL Server
public struct ReturningClauseNode: Sendable, Equatable, Codable {
  /// One with a name is `aliased`.
  public let columns: [SqlExpression]
  /// The variables in `RETURNING a, b INTO :c, :d`, or the table in `OUTPUT a INTO b (c)`
  public internal(set) var into: [SqlExpression] = []
  /// `c` in `OUTPUT a INTO b (c)`
  public internal(set) var intoColumns: [String]?
  public internal(set) var range: SourceRange
}

public struct ExecuteImmediateNode: Sendable, Equatable, Codable {
  public let dynamicSql: SqlExpression
  public let intoVariables: [SqlExpression]?
  public let usingArguments: [SqlExpression]?
  public let range: SourceRange
}

// MARK: - DDL Additions

public struct AlterTableNode: Sendable, Equatable, Codable {
  public internal(set) var tableName: String
  public internal(set) var ifExists = false
  public internal(set) var actions: [AlterTableAction]
  public internal(set) var range: SourceRange
}

public enum AlterTableAction: Sendable, Equatable, Codable {
  case addColumn(SqlColumnDefinition)
  case addConstraint(TableConstraint)
  /// `DROP CONSTRAINT a`, also the `DROP FOREIGN KEY a` and `DROP CHECK a` of MySQL
  case dropConstraint(String)
  /// Any other, as its text: `OWNER TO a`
  case other(String)
  case dropColumn(String)
  case renameColumn(from: String, to: String)
  case renameTable(to: String)
  case modifyColumn(SqlColumnDefinition)
}

public struct CreateViewNode: Sendable, Equatable, Codable {
  public internal(set) var name: String
  public internal(set) var ifNotExists = false
  public internal(set) var isTemporary = false
  public internal(set) var isMaterialized = false
  public internal(set) var columns: [String]?
  public internal(set) var query: Box<SqlStatement>
  public internal(set) var range: SourceRange
}

public struct DropViewNode: Sendable, Equatable, Codable {
  public internal(set) var name: String
  /// `b` and `c` in `DROP VIEW a, b, c`
  public internal(set) var otherNames: [String] = []
  public internal(set) var ifExists: Bool
  public internal(set) var isCascade = false
  public internal(set) var range: SourceRange
}

public struct CreateIndexNode: Sendable, Equatable, Codable {
  /// Empty if it has none. PostgreSQL finds a name itself then.
  public internal(set) var name: String
  public internal(set) var ifNotExists = false
  public internal(set) var tableName: String
  /// The names of `parts`. What is no column has its text here: `lower(name)`.
  public internal(set) var columns: [String]
  /// What the index sorts by
  public internal(set) var parts: [OrderByItem] = []
  /// The columns that it only carries along: `INCLUDE (a)`
  public internal(set) var included: [String] = []
  public internal(set) var isUnique: Bool
  /// The kind of index in capital letters: `GIN` in `USING gin`, `FULLTEXT` in `CREATE FULLTEXT INDEX`
  public internal(set) var method: String?
  /// The rows that are in it, if not all are
  public internal(set) var whereClause: SqlExpression?
  public internal(set) var range: SourceRange
}

public struct DropIndexNode: Sendable, Equatable, Codable {
  public internal(set) var name: String
  /// `b` and `c` in `DROP INDEX a, b, c`
  public internal(set) var otherNames: [String] = []
  public internal(set) var ifExists: Bool
  public internal(set) var isCascade = false
  /// The table, if it is named: `DROP INDEX a ON b`
  public internal(set) var tableName: String?
  public internal(set) var range: SourceRange
}

public struct CreateSchemaNode: Sendable, Equatable, Codable {
  public internal(set) var name: String
  public internal(set) var ifNotExists = false
  public internal(set) var range: SourceRange
}

public struct DropSchemaNode: Sendable, Equatable, Codable {
  public internal(set) var name: String
  /// `b` and `c` in `DROP SCHEMA a, b, c`
  public internal(set) var otherNames: [String] = []
  public internal(set) var ifExists: Bool
  public internal(set) var isCascade = false
  public internal(set) var range: SourceRange
}

public struct CreateProgramNode: Sendable, Equatable, Codable {
  public let kind: ProgramKind
  public let name: String
  public let body: RawBodyNode
  public let range: SourceRange
}

public enum ProgramKind: String, Sendable, Equatable, Codable {
  case trigger, function, procedure
}

public struct RawBodyNode: Sendable, Equatable, Codable {
  public let tokens: [SqlToken]
  public let range: SourceRange
}

// MARK: - DCL

public struct GrantNode: Sendable, Equatable, Codable {
  /// In capital letters, with the columns if there are any: `SELECT`, `UPDATE (a, b)`, `CREATE ANY TABLE`. A role is one too.
  public internal(set) var privileges: [String]
  /// The words before the name: `SCHEMA`, `ALL TABLES IN SCHEMA`. Nil if there are none.
  public internal(set) var objectType: String?
  /// `a.b`, `a.*`, `f(int, text)`. Nil if the privileges are for no single thing: `GRANT CREATE SESSION TO a`
  public internal(set) var onObject: String?
  /// `b` and `c` in `GRANT SELECT ON a, b, c TO d`
  public internal(set) var otherObjects: [String] = []
  /// `app`, or `root@localhost` in MySQL
  public internal(set) var toGrantee: String
  /// `c` and `d` in `GRANT SELECT ON a TO b, c, d`
  public internal(set) var otherGrantees: [String] = []
  /// `WITH GRANT OPTION`, or `WITH ADMIN OPTION` for a role
  public internal(set) var isGrantable = false
  public internal(set) var range: SourceRange
}

/// The names are the same as in `GrantNode`.
public struct RevokeNode: Sendable, Equatable, Codable {
  public internal(set) var privileges: [String]
  public internal(set) var objectType: String?
  public internal(set) var onObject: String?
  public internal(set) var otherObjects: [String] = []
  public internal(set) var fromGrantee: String
  public internal(set) var otherGrantees: [String] = []
  /// `REVOKE GRANT OPTION FOR SELECT`: they keep the privilege, but can no longer give it to others.
  public internal(set) var isOptionOnly = false
  public internal(set) var isCascade = false
  public internal(set) var range: SourceRange
}

/// The names are the same as in `GrantNode`.
public struct DenyNode: Sendable, Equatable, Codable {
  public internal(set) var privileges: [String]
  public internal(set) var objectType: String?
  public internal(set) var onObject: String?
  public internal(set) var otherObjects: [String] = []
  public internal(set) var toGrantee: String
  public internal(set) var otherGrantees: [String] = []
  public internal(set) var isCascade = false
  public internal(set) var range: SourceRange
}

// MARK: - TCL

public struct BeginTransactionNode: Sendable, Equatable, Codable {
  public let range: SourceRange
}

public struct CommitNode: Sendable, Equatable, Codable {
  public let range: SourceRange
}

public struct RollbackNode: Sendable, Equatable, Codable {
  public let toSavepoint: String?
  public let range: SourceRange
}

public struct SavepointNode: Sendable, Equatable, Codable {
  public let name: String
  public let range: SourceRange
}

public struct ReleaseSavepointNode: Sendable, Equatable, Codable {
  public let name: String
  public let range: SourceRange
}

// MARK: - Utility

public struct ExplainNode: Sendable, Equatable, Codable {
  public internal(set) var isAnalyze = false
  /// In capital letters, but without `ANALYZE`: `VERBOSE`, `FORMAT JSON`, `QUERY PLAN` (SQLite), `PLAN` (Oracle)
  public internal(set) var options: [String] = []
  public internal(set) var statement: Box<SqlStatement>
  public internal(set) var range: SourceRange
}

public struct UseNode: Sendable, Equatable, Codable {
  public let databaseName: String
  public let range: SourceRange
}

public struct SetNode: Sendable, Equatable, Codable {
  /// `GLOBAL`, `SESSION`, `LOCAL` and the like in capital letters, if it stands before the name
  public internal(set) var scope: String?
  /// `a.b`, `@a`, `NAMES`, `TIME ZONE`
  public internal(set) var variable: String
  /// `=`, `:=`, or in SQL Server also `+=` and the like. Where the text has no sign, it is `=`.
  public internal(set) var op = "="
  /// A list is a `row`: `SET search_path = a, b`. What is no expression is an `identifier` with its text: the
  /// `ISOLATION LEVEL READ COMMITTED` behind `SET TRANSACTION`.
  public internal(set) var value: SqlExpression
  /// The settings behind the first one: `b = 2` in `SET a = 1, b = 2`
  public internal(set) var others: [SetNode] = []
  public internal(set) var range: SourceRange
}

public struct ShowNode: Sendable, Equatable, Codable {
  /// In capital letters: `FULL COLUMNS`, `CREATE TABLE`, `SEARCH_PATH`
  public internal(set) var objectType: String
  /// What follows, as it is written: `FROM a LIKE 'b'`, or the name in `SHOW CREATE TABLE a`
  public internal(set) var rest: String?
  public internal(set) var range: SourceRange
}

public struct DescribeNode: Sendable, Equatable, Codable {
  public internal(set) var tableName: String
  /// The column, or a pattern for the names of columns (MySQL): `DESCRIBE a b`
  public internal(set) var column: String?
  public internal(set) var range: SourceRange
}

public struct VacuumNode: Sendable, Equatable, Codable {
  /// In capital letters: `FULL`, `ANALYZE` (PostgreSQL)
  public internal(set) var options: [String] = []
  /// The table, or the schema in SQLite. Nil for the whole database
  public internal(set) var tableName: String?
  /// `b` and `c` in `VACUUM a, b, c`
  public internal(set) var otherTables: [String] = []
  /// The name of the new file: `VACUUM INTO 'a'` (SQLite)
  public internal(set) var into: SqlExpression?
  public internal(set) var range: SourceRange
}

public struct PragmaNode: Sendable, Equatable, Codable {
  public let name: String
  public let value: SqlExpression?
  public let range: SourceRange
}
