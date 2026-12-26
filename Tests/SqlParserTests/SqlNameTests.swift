import Testing
import SqlParser
import ParserCore

/// Names of tables, columns and everything else.
@Suite("SQL names")
struct SqlNameTests {
  /// The text without the marks of `read`.
  private func plain(_ text: String) -> String { text.filter { !"{}".contains($0) } }

  // MARK: - Schemas

  @Test("AC 2.1: a name can have parts, in every statement that has names", arguments: [
    "SELECT a.b.c, a.b.c.d FROM public.users AS u INNER JOIN x.y.z ON {x.y.z.id = u.id}",
    "SELECT a.b.*, u.* FROM a.b",
    "SELECT DBO.F(a.b.c), PG_CATALOG.NOW() FROM t",
    "INSERT INTO a.b (c) VALUES (1)",
    "UPDATE a.b AS x SET c = 1, x.d = 2, a.b.e = 3",
    "DELETE FROM a.b AS x WHERE {x.c = 1}",
    "MERGE INTO a.b USING c.d ON {a.b.x = c.d.x} WHEN MATCHED THEN UPDATE SET b.y = 1",
    "TRUNCATE TABLE a.b",
    "CALL a.b(1)",
    "CREATE TABLE IF NOT EXISTS a.b (c INT REFERENCES d.e (f), FOREIGN KEY (c) REFERENCES g.h (i))",
    "ALTER TABLE a.b ADD COLUMN c INT",
    "ALTER TABLE a.b RENAME TO c.d",
    "DROP TABLE a.b",
    "CREATE VIEW a.b (c) AS SELECT 1",
    "DROP VIEW IF EXISTS a.b",
    "CREATE UNIQUE INDEX a.b ON c.d (e, f)",
    "DROP INDEX a.b",
    "CREATE INDEX  ON a.b (c)",
    "CREATE SCHEMA a.b",
    "DROP SCHEMA a.b",
    "CREATE FUNCTION a.b RAW(( ) RETURNS INT)",
    "GRANT SELECT, INSERT ON a.b TO c",
    "REVOKE SELECT ON a.b FROM c",
    "DENY SELECT ON a.b TO c",
    "EXPLAIN SELECT * FROM a.b",
    "SET a.b = 1",
    "DESCRIBE a.b",
    "VACUUM a.b",
    "PRAGMA main.user_version",
  ])
  func parts(source: String) {
    let sql = plain(source).replacing("RAW(( ) RETURNS INT)", with: "() RETURNS INT")
    #expect(read(sql) == source)
  }

  @Test("AC 1.4: quotes belong to a part, not to the name")
  func quotedParts() {
    #expect(read("SELECT [a b].[c].[d] FROM [my db].[dbo].[Users]", .sqlServer) == "SELECT a b.c.d FROM my db.dbo.Users")
    #expect(read("SELECT `a`.`b` FROM `c`.d", .mysql) == "SELECT a.b FROM c.d")
    #expect(read("SELECT * FROM db..t", .sqlServer) == "SELECT * FROM db..t")
  }

  @Test("A part that has a dot itself stays in quotes, so a name has one meaning")
  func dotsInParts() {
    #expect(read(#"SELECT "a.b".c, x."y.z" FROM "s.t" JOIN "u""v.w" ON 1"#) == #"SELECT "a.b".c, x.y.z FROM "s.t" INNER JOIN "u""v.w" ON 1"#)
    #expect(read("SELECT a FROM [s.t].u", .sqlServer) == #"SELECT a FROM "s.t".u"#)
  }

  @Test("AC 2.4: the range of a name has all of its parts")
  func ranges() {
    guard case .select(let node)? = SqlParser().parse("SELECT a . b.c, a.b.* FROM x.y AS z").statements.first,
      case .expr(.qualifiedIdentifier("a.b", "c", let column), _)? = node.columns.first,
      case .qualifiedAllColumns("a.b", let all)? = node.columns.last,
      case .named("x.y", alias: "z", let table)? = node.from?.table
    else { Issue.record("wrong tree"); return }
    #expect([column.start.column, column.end.column, all.start.column, all.end.column, table.start.column, table.end.column] == [7, 14, 16, 21, 27, 35])
  }

  // MARK: - Spelling

  @Test("AC 1.3: a name that is a keyword in some dialect keeps its spelling", arguments: [
    SqlDialect.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle,
  ])
  func spelling(dialect: SqlDialect) {
    for sql in [
      "SELECT date, First, Type.level, t.Count AS last FROM Data AS row INNER JOIN Path ON {Path.id = row.Id}",
      "INSERT INTO Level (date, Text) VALUES (1, 2)",
      "UPDATE Level SET date = 1",
      "DELETE FROM Level WHERE {Date = 1}",
      "ALTER TABLE Level ADD COLUMN Date INT",
      "DROP TABLE Level",
      "WITH Level (Date) AS (SELECT 1) SELECT * FROM Level",
      "CREATE INDEX Level ON Data (Date)",
    ] {
      #expect(read(plain(sql), dialect) == sql)
    }
    #expect(read("CREATE TABLE Data (Date INT, type TEXT, PRIMARY KEY (Date))", dialect) == "CREATE TABLE Data (Date INT, type TEXT, PRIMARY KEY (Date))")
  }

  @Test("Names of functions are in capital letters, but not in quotes")
  func functions() {
    #expect(read(#"SELECT count(*), left(a, 1), Lower(b), dbo.Fn(c), "Fn"(d), x."Fn"()"#)
      == "SELECT COUNT(*), LEFT(a, 1), LOWER(b), DBO.FN(c), Fn(d), X.Fn()")
  }

  // MARK: - What is no name

  @Test("AC 3.1: words that begin the next part are no names", arguments: [
    ("SELECT a, FROM t", "SELECT a,  FROM t", "1:11 Expected an expression before 'FROM'"),
    ("SELECT FROM t", "SELECT  FROM t", "1:8 Expected an expression before 'FROM'"),
    ("SELECT , FROM t", "SELECT ,  FROM t", "1:8 Expected an expression before ','"),
    ("SELECT a + FROM t", "SELECT {a + } FROM t", "1:12 Expected an expression before 'FROM'"),
    ("SELECT f(a, ) FROM t", "SELECT F(a, ) FROM t", "1:13 Expected an expression before ')'"),
    ("SELECT a FROM t WHERE", "SELECT a FROM t WHERE ", "1:22 Expected an expression"),
    ("SELECT a FROM t WHERE GROUP BY b", "SELECT a FROM t WHERE  GROUP BY b", "1:23 Expected an expression before 'GROUP'"),
    ("SELECT a FROM t WHERE AND b", "SELECT a FROM t WHERE { AND b}", "1:23 Expected an expression before 'AND'"),
    ("SELECT a FROM t ORDER BY", "SELECT a FROM t ORDER BY ", "1:25 Expected an expression"),
    ("SELECT a FROM WHERE b", "SELECT a FROM  WHERE b", "1:15 Expected a table name before 'WHERE'"),
    ("SELECT a FROM t JOIN ON b", "SELECT a FROM t INNER JOIN  ON b", "1:22 Expected a table name before 'ON'"),
    ("SELECT 1 AS FROM t", "SELECT 1 FROM t", "1:13 Expected a name before 'FROM'"),
    ("SELECT ALL FROM t", "SELECT  FROM t", "1:12 Expected an expression before 'FROM'"),
    ("SELECT a, DISTINCT b", "SELECT a, ; ERROR(DISTINCT b)", "1:11 Expected an expression before 'DISTINCT'"),
    ("SELECT a DISTINCT FROM t", "SELECT a; ERROR(DISTINCT FROM t)", "1:10 Unexpected 'DISTINCT'"),
    ("SELECT a FROM NOT", "SELECT a FROM ; ERROR(NOT)", "1:15 Expected a table name before 'NOT'"),
    ("SELECT a FROM t JOIN NULL", "SELECT a FROM t INNER JOIN ; ERROR(NULL)", "1:22 Expected a table name before 'NULL'"),
  ])
  func reservedWords(source: String, tree: String, mistake: String) {
    #expect(mistakes(source) == [mistake])
    for dialect in [SqlDialect.ansi, .mysql, .sqlite, .sqlServer, .oracle] { // `SELECT FROM t` is a query in PostgreSQL.
      #expect(read(source, dialect) == "\(tree) !! \(mistake)", "\(dialect)")
    }
  }

  @Test("AC 3.1: a statement without the name that it needs", arguments: [
    ("UPDATE", "1:7 Expected a table name"), ("DELETE FROM", "1:12 Expected a table name"), ("INSERT INTO", "1:12 Expected a table name"),
    ("DROP TABLE;", "1:11 Expected a table name before ';'"), ("DROP INDEX", "1:11 Expected a name"), ("DROP VIEW IF EXISTS", "1:20 Expected a name"),
    ("DROP SCHEMA", "1:12 Expected a name"), ("TRUNCATE", "1:9 Expected a table name"), ("TRUNCATE TABLE", "1:15 Expected a table name"),
    ("ALTER TABLE", "1:12 Expected a table name"), ("CREATE TABLE", "1:13 Expected a table name"), ("CREATE TABLE (a INT)", "1:14 Expected a table name before '('"),
    ("CREATE VIEW AS SELECT 1", "1:13 Expected a name before 'AS'"), ("CREATE INDEX i", "1:15 Expected 'ON'"),
    ("CREATE SCHEMA", "1:14 Expected a name"), ("CALL", "1:5 Expected a name"), ("USE", "1:4 Expected a name"), ("SAVEPOINT", "1:10 Expected a name"),
    ("RELEASE SAVEPOINT", "1:18 Expected a name"), ("PRAGMA", "1:7 Expected a name"), ("DESCRIBE", "1:9 Expected a table name"),
    ("SELECT a. FROM t", "1:11 Expected a name behind 'a.'"), ("SELECT * FROM a.", "1:17 Expected a name behind 'a.'"),
  ])
  func missingNames(source: String, mistake: String) {
    #expect(mistakes(source) == [mistake])
  }

  @Test("Any word can stand behind a dot or behind AS, and a text can be a name", arguments: [
    ("SELECT a.from, a.select AS from, 1 AS order FROM t", "SELECT a.from, a.select AS from, 1 AS order FROM t"),
    ("SELECT 1 AS from", "SELECT 1 AS from"),
    ("SELECT (SELECT 1 AS from)", "SELECT (SELECT 1 AS from)"),
    ("SELECT 1 AS where; SELECT 2", "SELECT 1 AS where; SELECT 2"),
    ("SELECT a 'x', b AS 'y z' FROM 'users' 'u'", "SELECT a AS x, b AS y z FROM users AS u"),
    ("INSERT INTO 'a'.'b' ('c') VALUES (1)", "INSERT INTO a.b (c) VALUES (1)"),
    ("SELECT * FROM (WITH 'a' AS (SELECT 1) SELECT 2)", "SELECT * FROM (WITH a AS (SELECT 1) SELECT 2)"),
    ("CREATE TABLE t (select INT, from INT)", "CREATE TABLE t (select INT, from INT)"),
    ("SELECT INSERT(a, 1, 2, 'x'), UPDATE(b), COUNT(DISTINCT a, b)", "SELECT INSERT(a, 1, 2, 'x'), UPDATE(b), COUNT(DISTINCT a, b)"),
  ])
  func anyWord(source: String, tree: String) {
    #expect(read(source) == tree)
  }

  @Test("AC 2.6: LIKE is a name too in SQLite", arguments: [
    "SELECT like, a.like FROM like WHERE {{like LIKE like} AND {a NOT LIKE like}} ORDER BY like",
    "SELECT {LIKE('a%', b) LIKE c}, {like + 1}, {like IS NULL}, MAX(like) FROM t",
    "UPDATE t SET like = 2 WHERE {like = 1}",
    "INSERT INTO t (like) VALUES (1)",
  ])
  func likeAsName(source: String) {
    #expect(read(plain(source), .sqlite) == source)
  }

  @Test("AC 2.2: ISNULL and NOTNULL are names in MySQL, Oracle and SQL Server", arguments: [
    SqlDialect.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle,
  ])
  func isNullAsName(dialect: SqlDialect) {
    let isName = [.mysql, .oracle, .sqlServer].contains(dialect)
    #expect(read("SELECT a isnull, b notnull FROM t", dialect) == (isName ? "SELECT a AS isnull, b AS notnull FROM t" : "SELECT {a IS NULL}, {b IS NOT NULL} FROM t"))
  }

  @Test("AC 2.6: a text as an alias is a mistake in Oracle and PostgreSQL", arguments: [
    (SqlDialect.oracle, "SELECT a 'x', b AS 'y' FROM t", "SELECT a AS x, b AS y FROM t !! 1:10 Expected a name before ''x''; 1:20 Expected a name before ''y''"),
    (.postgresql, "SELECT f(a) 'x' FROM t AS 'u'", "SELECT F(a) AS x FROM t AS u !! 1:13 Expected a name before ''x''; 1:27 Expected a name before ''u''"),
    (.sqlServer, "SELECT a 'x', b AS 'y' FROM t", "SELECT a AS x, b AS y FROM t"),
  ])
  func textsAsAliases(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("ON is the value of a setting", arguments: [
    ("SET NOCOUNT ON", "SET NOCOUNT = ON"), ("SET a = on, b", "SET a = ROW(on, b)"), ("SET a TO OFF", "SET a = OFF"),
    ("PRAGMA foreign_keys = ON", "PRAGMA foreign_keys = ON"), ("PRAGMA foreign_keys(ON)", "PRAGMA foreign_keys = ON"),
    ("SET a", "SET a =  !! 1:6 Expected an expression"),
  ])
  func settings(source: String, tree: String) {
    #expect(read(source) == tree)
  }

  @Test("A column can have the name of a word that begins no part of a query", arguments: [
    "SELECT end, key, values, left, right, desc, set, limit FROM t",
    "SELECT first, last, next, row, rows, only, top, min, max, sum FROM t",
    "SELECT type, level, share, open, close, start, work, index, table, column, view FROM t",
    "SELECT with, (with), COUNT(with), MAX(with, a) FROM t",
  ])
  func otherWords(source: String) {
    #expect(read(source) == source)
  }
}
