import ParserCore

// MARK: - Dialect Enum

public enum SqlDialect: String, Sendable, Equatable, Codable {
  case ansi
  case mysql
  case postgresql
  case sqlite
  case sqlServer
  case oracle
}

extension SqlDialect {
  /// Whether this is one of `dialects`. `.ansi` is, as it reads the scripts of all.
  func isAny(of dialects: SqlDialect...) -> Bool { self == .ansi || dialects.contains(self) }
}

// MARK: - String Escape Style

public enum StringEscapeStyle: Sendable, Equatable, Codable {
  case doubledSingleQuote      // ANSI: ''
  case backslashAndDoubled     // MySQL: \' or ''
}

// MARK: - Dialect Configuration Protocol

public protocol SqlDialectConfiguration: Sendable {
  var dialect: SqlDialect { get }
  var reservedKeywords: Set<String> { get }
  var supportsNestedBlockComments: Bool { get }
  var identifierQuoteStyles: [Character] { get }
  var stringEscapeStyle: StringEscapeStyle { get }
}

// MARK: - Shared Keyword Sets

private let ansiBaseKeywords: Set<String> = [
  "SELECT", "FROM", "WHERE", "JOIN", "INNER", "LEFT", "RIGHT", "FULL",
  "OUTER", "CROSS", "ON", "AS", "AND", "OR", "NOT", "IN", "BETWEEN",
  "LIKE", "IS", "NULL", "TRUE", "FALSE", "INSERT", "INTO", "VALUES",
  "UPDATE", "SET", "DELETE", "CREATE", "TABLE", "DROP", "ALTER",
  "INDEX", "VIEW", "GRANT", "REVOKE", "BEGIN", "COMMIT", "ROLLBACK",
  "ORDER", "BY", "GROUP", "HAVING", "UNION", "INTERSECT", "EXCEPT",
  "ALL", "DISTINCT", "EXISTS", "CASE", "WHEN", "THEN", "ELSE", "END",
  "CAST", "PRIMARY", "KEY", "FOREIGN", "REFERENCES", "UNIQUE", "CHECK",
  "DEFAULT", "CONSTRAINT", "IF", "ASC", "DESC", "WITH", "RECURSIVE",
  "TRUNCATE", "CALL", "NATURAL", "USING", "FETCH", "FIRST", "NEXT",
  "ROWS", "ONLY", "ROW", "MERGE", "MATCHED", "TOP", "PERCENT",
  "SAVEPOINT", "RELEASE", "TRANSACTION", "ISOLATION", "LEVEL",
  "ADD", "COLUMN", "RENAME", "MODIFY", "CASCADE", "RESTRICT",
  "SCHEMA", "DATABASE", "TRIGGER", "FUNCTION", "PROCEDURE",
  "EXPLAIN", "ANALYZE", "EXECUTE", "IMMEDIATE",
  "COUNT", "SUM", "AVG", "MIN", "MAX",
  "OVER", "PARTITION", "WINDOW", "RANGE", "UNBOUNDED", "PRECEDING",
  "FOLLOWING", "CURRENT", "NULLS", "LAST", "INTERVAL",
  "ANY", "SOME", "LIKE", "ESCAPE", "COLLATE",
  "CROSS", "APPLY", "FOR", "NO", "SHARE",
  "TYPE", "ENUM", "RETURNS", "RETURN", "DECLARE", "CURSOR",
  "OPEN", "CLOSE", "DEALLOCATE", "PREPARE",
  "COALESCE", "NULLIF", "GREATEST", "LEAST",
  "START", "EXEC", "DENY", "SHOW", "DESCRIBE", "USE",
  "VACUUM", "PRAGMA", "RETURNING", "TO", "WORK"
]

// MARK: - Concrete Dialect Configurations

public struct AnsiDialectConfig: SqlDialectConfiguration, Sendable {
  public let dialect: SqlDialect = .ansi
  public let reservedKeywords: Set<String> = ansiBaseKeywords
  public let supportsNestedBlockComments: Bool = false
  public let identifierQuoteStyles: [Character] = ["\""]
  public let stringEscapeStyle: StringEscapeStyle = .doubledSingleQuote

  public init() {}
}

public struct MySQLDialectConfig: SqlDialectConfiguration, Sendable {
  public let dialect: SqlDialect = .mysql
  public let reservedKeywords: Set<String> = ansiBaseKeywords.union([
    "LIMIT", "OFFSET", "SHOW", "DESCRIBE", "USE", "REPLACE",
    "IGNORE", "FORCE", "STRAIGHT_JOIN", "DUAL", "OUTFILE",
    "INFILE", "LOAD", "DATA", "LOCAL", "ENCLOSED", "TERMINATED",
    "OPTIONALLY", "LINES", "STARTING", "BINARY", "VARBINARY",
    "TINYINT", "SMALLINT", "MEDIUMINT", "BIGINT", "FLOAT",
    "DOUBLE", "DECIMAL", "NUMERIC", "DATE", "TIME", "DATETIME",
    "TIMESTAMP", "YEAR", "CHAR", "VARCHAR", "TEXT", "BLOB",
    "TINYTEXT", "MEDIUMTEXT", "LONGTEXT", "TINYBLOB", "MEDIUMBLOB",
    "LONGBLOB", "BOOLEAN", "BOOL", "JSON", "AUTO_INCREMENT",
    "ENGINE", "CHARSET", "CHARACTER", "UNSIGNED", "ZEROFILL",
    "GROUP_CONCAT", "SEPARATOR"
  ])
  public let supportsNestedBlockComments: Bool = false
  public let identifierQuoteStyles: [Character] = ["`"]
  public let stringEscapeStyle: StringEscapeStyle = .backslashAndDoubled

  public init() {}
}

public struct PostgreSQLDialectConfig: SqlDialectConfiguration, Sendable {
  public let dialect: SqlDialect = .postgresql
  public let reservedKeywords: Set<String> = ansiBaseKeywords.union([
    "LIMIT", "OFFSET", "RETURNING", "ILIKE", "SIMILAR", "LATERAL",
    "VACUUM", "NOTIFY", "LISTEN", "UNLISTEN", "COPY",
    "SERIAL", "BIGSERIAL", "SMALLSERIAL", "BOOLEAN", "BOOL",
    "BYTEA", "JSON", "JSONB", "UUID", "ARRAY", "TEXT",
    "INTEGER", "INT", "SMALLINT", "BIGINT", "REAL",
    "DOUBLE", "PRECISION", "NUMERIC", "DECIMAL", "CHAR",
    "VARCHAR", "DATE", "TIME", "TIMESTAMP", "INTERVAL",
    "MONEY", "CIDR", "INET", "MACADDR", "POINT", "LINE",
    "LSEG", "BOX", "PATH", "POLYGON", "CIRCLE", "BIT",
    "VARBIT", "TSQUERY", "TSVECTOR", "XML", "HSTORE",
    "STRING_AGG", "CONFLICT", "DO", "NOTHING"
  ])
  public let supportsNestedBlockComments: Bool = true
  public let identifierQuoteStyles: [Character] = ["\""]
  public let stringEscapeStyle: StringEscapeStyle = .doubledSingleQuote

  public init() {}
}

public struct SQLiteDialectConfig: SqlDialectConfiguration, Sendable {
  public let dialect: SqlDialect = .sqlite
  public let reservedKeywords: Set<String> = ansiBaseKeywords.union([
    "LIMIT", "OFFSET", "PRAGMA", "VACUUM", "ATTACH", "DETACH",
    "REINDEX", "AUTOINCREMENT", "GLOB", "REPLACE", "ABORT",
    "FAIL", "IGNORE", "INSTEAD", "PLAN", "QUERY", "EXPLAIN",
    "INDEXED", "VIRTUAL", "WITHOUT", "ROWID",
    "INTEGER", "REAL", "TEXT", "BLOB", "NUMERIC",
    "BOOLEAN", "DATE", "DATETIME"
  ])
  public let supportsNestedBlockComments: Bool = false
  public let identifierQuoteStyles: [Character] = ["\"", "`", "["]
  public let stringEscapeStyle: StringEscapeStyle = .doubledSingleQuote

  public init() {}
}

public struct SQLServerDialectConfig: SqlDialectConfiguration, Sendable {
  public let dialect: SqlDialect = .sqlServer
  public let reservedKeywords: Set<String> = ansiBaseKeywords.union([
    "TOP", "PERCENT", "IDENTITY", "NCHAR", "NVARCHAR",
    "NTEXT", "MONEY", "SMALLMONEY", "UNIQUEIDENTIFIER",
    "BIT", "IMAGE", "SQL_VARIANT", "HIERARCHYID",
    "GEOGRAPHY", "GEOMETRY", "DATETIMEOFFSET", "DATETIME2",
    "SMALLDATETIME", "TINYINT", "SMALLINT", "BIGINT",
    "FLOAT", "REAL", "DECIMAL", "NUMERIC", "CHAR", "VARCHAR",
    "TEXT", "BINARY", "VARBINARY", "DATE", "TIME", "DATETIME",
    "TIMESTAMP", "INT", "INTEGER",
    "EXEC", "NOLOCK", "HOLDLOCK", "UPDLOCK", "ROWLOCK",
    "TABLOCK", "TABLOCKX", "PAGLOCK", "READPAST",
    "DENY", "COMPUTE", "PRINT", "RAISERROR",
    "OUTPUT", "INSERTED", "DELETED", "CROSS", "OUTER",
    "PIVOT", "UNPIVOT", "OFFSET", "FETCH"
  ])
  public let supportsNestedBlockComments: Bool = false
  public let identifierQuoteStyles: [Character] = ["\"", "["]
  public let stringEscapeStyle: StringEscapeStyle = .doubledSingleQuote

  public init() {}
}

public struct OracleDialectConfig: SqlDialectConfiguration, Sendable {
  public let dialect: SqlDialect = .oracle
  public let reservedKeywords: Set<String> = ansiBaseKeywords.union([
    "RETURNING", "ROWNUM", "ROWID", "SYSDATE", "SYSTIMESTAMP",
    "DUAL", "CONNECT", "START", "PRIOR", "LEVEL",
    "NOCYCLE", "SIBLINGS", "PIVOT", "UNPIVOT", "MODEL",
    "DIMENSION", "MEASURES", "RULES", "ITERATE", "UNTIL",
    "NUMBER", "VARCHAR2", "NVARCHAR2", "CHAR", "NCHAR",
    "CLOB", "NCLOB", "BLOB", "BFILE", "RAW", "LONG",
    "DATE", "TIMESTAMP", "INTERVAL", "BINARY_FLOAT",
    "BINARY_DOUBLE", "BOOLEAN",
    "PLS_INTEGER", "BINARY_INTEGER", "NATURAL", "POSITIVE",
    "LISTAGG", "WITHIN", "KEEP", "DENSE_RANK",
    "FLASHBACK", "VERSIONS", "SCN", "MINUS",
    "PACKAGE", "BODY", "REPLACE"
  ])
  public let supportsNestedBlockComments: Bool = false
  public let identifierQuoteStyles: [Character] = ["\""]
  public let stringEscapeStyle: StringEscapeStyle = .doubledSingleQuote

  public init() {}
}

// MARK: - Factory

extension SqlDialect {
  public func makeConfiguration() -> any SqlDialectConfiguration {
    switch self {
    case .ansi: return AnsiDialectConfig()
    case .mysql: return MySQLDialectConfig()
    case .postgresql: return PostgreSQLDialectConfig()
    case .sqlite: return SQLiteDialectConfig()
    case .sqlServer: return SQLServerDialectConfig()
    case .oracle: return OracleDialectConfig()
    }
  }
}
