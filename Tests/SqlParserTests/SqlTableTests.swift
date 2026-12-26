import ParserCore
import SqlParser
import Testing

/// The tables of a query: what stands behind `FROM` and `JOIN`.
@Suite("SQL tables")
struct SqlTableTests {
  /// Adds what is the same in all these texts and trees.
  private func readTables(_ source: String, _ dialect: SqlDialect) -> String {
    let text = read("SELECT * FROM " + source, dialect), head = "SELECT * FROM "
    return text.hasPrefix(head) ? String(text.dropFirst(head.count)) : text
  }

  // MARK: - Lists

  @Test("AC 2.1: a comma joins two tables, and binds less than a join", arguments: [
    (SqlDialect.ansi, "a, b c, (SELECT 1) d", "a CROSS JOIN b AS c CROSS JOIN (SELECT 1) AS d"),
    (.ansi, "a, b JOIN c ON b.x = c.x, d", "a CROSS JOIN (b INNER JOIN c ON {b.x = c.x}) CROSS JOIN d"),
    (.postgresql, "a LEFT JOIN b USING (x), c NATURAL JOIN d", "a LEFT JOIN b USING (x) CROSS JOIN (c NATURAL INNER JOIN d)"),
    (.sqlite, "a, b JOIN c ON b.x = c.x, d", "a CROSS JOIN b INNER JOIN c ON {b.x = c.x} CROSS JOIN d"),
  ])
  func lists(dialect: SqlDialect, source: String, tree: String) {
    #expect(readTables(source, dialect) == tree)
  }

  @Test("AC 3.2: a hint at each comma between tables, but not before a function, which can use the table before it")
  func implicitCrossJoin() {
    #expect(SqlParser().parse("SELECT * FROM a, json_each(a.b) c, LATERAL (SELECT a.d) e").diagnostics.isEmpty)
    let hints = SqlParser().parse("SELECT a, b FROM c, d x, (SELECT 1 FROM e, f)").diagnostics.all
    #expect(hints.map(\.severity) == [.info, .info, .info])
    #expect(hints.map(\.code) == Array(repeating: SqlDiagnosticCode.implicitCrossJoin.rawValue, count: 3))
    #expect(hints.map(\.range.start.offset).sorted() == [18, 23, 41])
    #expect(hints.first?.message == "',' joins each row with every other one; use 'CROSS JOIN' or 'JOIN … ON'")
  }

  // MARK: - Joins

  @Test("AC 2.1: joins", arguments: [
    (SqlDialect.ansi, "a JOIN b ON x INNER JOIN c ON y", "a INNER JOIN b ON x INNER JOIN c ON y"),
    (.ansi, "a LEFT OUTER JOIN b ON x RIGHT OUTER JOIN c USING (y, z) FULL OUTER JOIN d ON x", "a LEFT JOIN b ON x RIGHT JOIN c USING (y, z) FULL JOIN d ON x"),
    (.ansi, "a NATURAL JOIN b NATURAL LEFT JOIN c NATURAL INNER JOIN d NATURAL FULL OUTER JOIN e",
      "a NATURAL INNER JOIN b NATURAL LEFT JOIN c NATURAL INNER JOIN d NATURAL FULL JOIN e"),
    (.mysql, "a CROSS JOIN b ON x JOIN c STRAIGHT_JOIN d ON y", "a CROSS JOIN b ON x INNER JOIN c INNER JOIN d ON y"),
    (.sqlServer, "a INNER HASH JOIN b ON x LEFT LOOP JOIN c ON y LEFT OUTER MERGE JOIN d ON z", "a INNER JOIN b ON x LEFT JOIN c ON y LEFT JOIN d ON z"),
    (.sqlServer, "a CROSS APPLY f(a.x) b OUTER APPLY (SELECT a.y) AS c WHERE x", "a CROSS APPLY F(a.x) AS b OUTER APPLY (SELECT a.y) AS c WHERE x"),
    (.postgresql, "a LEFT JOIN LATERAL f(a.x) b ON true, LATERAL (SELECT a.y) c", "a LEFT JOIN LATERAL F(a.x) AS b ON TRUE CROSS JOIN LATERAL (SELECT a.y) AS c"),
  ])
  func joins(dialect: SqlDialect, source: String, tree: String) {
    #expect(readTables(source, dialect) == tree)
  }

  @Test("AC 2.1: joins in parentheses", arguments: [
    ("(a JOIN b ON x) JOIN c ON y", "(a INNER JOIN b ON x) INNER JOIN c ON y"),
    ("a LEFT JOIN (b JOIN c ON x) ON y", "a LEFT JOIN (b INNER JOIN c ON x) ON y"),
    ("((a JOIN b ON x) JOIN c ON y)", "((a INNER JOIN b ON x) INNER JOIN c ON y)"),
    ("a LEFT JOIN (b, c d) ON x", "a LEFT JOIN (b CROSS JOIN c AS d) ON x"),
    ("(a JOIN b USING (x)) AS c WHERE y", "(a INNER JOIN b USING (x)) AS c WHERE y"),
    ("(a)", "a"), ("((a b)) JOIN c ON x", "a AS b INNER JOIN c ON x"), ("(a) b", "(a) AS b"), ("(a) AS b", "(a) AS b"),
    ("((SELECT 1) CROSS JOIN b) c", "((SELECT 1) CROSS JOIN b) AS c"),
    ("((SELECT 1) a JOIN b ON x)", "((SELECT 1) AS a INNER JOIN b ON x)"), ("(((SELECT 1))) a JOIN b ON x", "(SELECT 1) AS a INNER JOIN b ON x"),
  ])
  func joinsInParentheses(source: String, tree: String) {
    #expect(readTables(source, .ansi) == tree)
    #expect(readTables(source, .mysql) == tree)
  }

  @Test("AC 2.1: a second condition in a row belongs to the join before", arguments: [
    ("a LEFT JOIN b JOIN c ON x ON y", "a LEFT JOIN (b INNER JOIN c ON x) ON y"),
    ("a JOIN b JOIN c JOIN d ON x ON y ON z WHERE w", "a INNER JOIN (b INNER JOIN (c INNER JOIN d ON x) ON y) ON z WHERE w"),
    ("a JOIN b CROSS JOIN c JOIN d ON x ON y", "a INNER JOIN (b CROSS JOIN c INNER JOIN d ON x) ON y"),
    ("a JOIN b JOIN c USING (x) USING (y) JOIN d ON z", "a INNER JOIN (b INNER JOIN c USING (x)) USING (y) INNER JOIN d ON z"),
  ])
  func nestedConditions(source: String, tree: String) {
    #expect(readTables(source, .sqlServer) == tree)
  }

  // MARK: - Functions and names

  @Test("AC 2.1: functions that give a table", arguments: [
    (SqlDialect.postgresql, "generate_series(1, 10) AS n", "GENERATE_SERIES(1, 10) AS n"),
    (.postgresql, "a, unnest(a.b) WITH ORDINALITY AS u(c, n) WHERE x", "a CROSS JOIN {WITH ORDINALITY UNNEST(a.b)} AS u (c, n) WHERE x"),
    (.postgresql, "json_to_record(a) AS (b int, c numeric(4, 2)[], \"d e\" text)", "JSON_TO_RECORD(a) (b INT, c NUMERIC(4,2)[], d e TEXT)"),
    (.postgresql, "json_to_record(a) x(b int, c timestamp with time zone)", "JSON_TO_RECORD(a) AS x (b INT, c TIMESTAMP WITH TIME ZONE)"),
    (.sqlite, "a, json_each(a.b, '$.c') j", "a CROSS JOIN JSON_EACH(a.b, '$.c') AS j"),
    (.oracle, "TABLE(f(1)) t", "TABLE(F(1)) AS t"), (.oracle, "TABLE(SELECT a FROM b) t", "TABLE((SELECT a FROM b)) AS t"),
    (.oracle, "THE(SELECT a FROM b)", "THE((SELECT a FROM b))"),
    (.sqlServer, "dbo.f(1, 'x') AS t WITH (NOLOCK)", "DBO.F(1, 'x') AS t"), (.sqlServer, "f(a) WITH (NOLOCK)", "F(a)"), (.postgresql, "f(a) AS ordinality", "F(a) AS ordinality"),
    (.sqlServer, "OPENJSON(@a, '$.b') WITH (c int '$.c', d nvarchar(max) '$.d' AS JSON, e date) AS t JOIN u ON x",
      "OPENJSON(:a, '$.b') AS t (c INT, d NVARCHAR(MAX), e DATE) INNER JOIN u ON x"),
    (.sqlServer, "@a.nodes('/b/c') AS t(d)", "@A.NODES('/b/c') AS t (d)"),
  ])
  func functions(dialect: SqlDialect, source: String, tree: String) {
    #expect(readTables(source, dialect) == tree)
  }

  @Test("AC 2.1: names for the columns of a table", arguments: [
    ("a AS b (c, d)", "a AS b (c, d)"), ("a b(c) JOIN d ON x", "a AS b (c) INNER JOIN d ON x"),
    ("(SELECT 1, 2) AS a(b, \"c d\")", "(SELECT 1, 2) AS a (b, c d)"), ("(a JOIN b ON x) AS c(d, e)", "(a INNER JOIN b ON x) AS c (d, e)"),
    ("LATERAL (SELECT 1) a(b)", "LATERAL (SELECT 1) AS a (b)"),
  ])
  func columnNames(source: String, tree: String) {
    #expect(readTables(source, .postgresql) == tree)
  }

  @Test("AC 2.1: a query needs no alias")
  func queryWithoutAlias() {
    #expect(readTables("(SELECT 1) WHERE x", .sqlite) == "(SELECT 1) WHERE x")
    #expect(readTables("(SELECT 1) subquery", .sqlite) == "(SELECT 1) AS subquery")
  }

  @Test("AC 2.6: a variable is a table too in SQL Server", arguments: [
    ("SELECT * FROM @a b JOIN @c ON x", "SELECT * FROM @a AS b INNER JOIN @c ON x"), ("INSERT INTO @a (b) VALUES (1)", "INSERT INTO @a (b) VALUES (1)"),
    ("UPDATE @a SET b = 1", "UPDATE @a SET b = 1"), ("DELETE FROM @a WHERE b = 1", "DELETE FROM @a WHERE {b = 1}"),
  ])
  func tableVariables(source: String, tree: String) {
    #expect(read(source, .sqlServer) == tree)
  }

  @Test("AC 2.6: a parameter in the place of a table, as in the scripts of psql", arguments: [SqlDialect.ansi, .postgresql])
  func tableParameters(dialect: SqlDialect) {
    #expect(readTables(":a b JOIN :c ON x", dialect) == ":a AS b INNER JOIN :c ON x")
    #expect(read("DELETE FROM :a WHERE b", dialect) == "DELETE FROM :a WHERE b")
  }

  @Test("AC 2.6: a table of another database in Oracle")
  func databaseLinks() {
    #expect(readTables("a.b@c.d e, f@g WHERE x", .oracle) == "a.b@c.d AS e CROSS JOIN f@g WHERE x")
    #expect(read("INSERT INTO a@b (c) VALUES (1)", .oracle) == "INSERT INTO a@b (c) VALUES (1)")
  }

  @Test("AC 2.1: hints are left out", arguments: [
    (SqlDialect.sqlServer, "a WITH (NOLOCK) JOIN b c WITH (NOLOCK, INDEX(d)) ON x WHERE y", "a INNER JOIN b AS c ON x WHERE y"),
    (.sqlServer, "a (NOLOCK) JOIN b c (nolock) ON x", "a INNER JOIN b AS c ON x"), (.sqlServer, "a WITH (TABLOCK) AS b", "a AS b"),
    (.mysql, "a USE INDEX (b, c) IGNORE INDEX FOR ORDER BY (d) WHERE x", "a WHERE x"),
    (.mysql, "a b FORCE KEY FOR JOIN (c) JOIN d IGNORE INDEX () ON x", "a AS b INNER JOIN d ON x"),
    (.sqlite, "a INDEXED BY b WHERE x", "a WHERE x"), (.sqlite, "a b NOT INDEXED JOIN c INDEXED BY d ON x", "a AS b INNER JOIN c ON x"),
    (.postgresql, "ONLY a JOIN ONLY (b) ON x", "a INNER JOIN b ON x"), (.ansi, "ONLY a JOIN ONLY (b) ON x JOIN only ON y", "a INNER JOIN b ON x INNER JOIN only ON y"), (.ansi, "a only", "a AS only"), (.mysql, "only a", "only AS a"), (.ansi, "a AS key", "a AS key"),
    (.ansi, "a\nWITH b AS (SELECT 1) SELECT 2", "a; WITH b AS (SELECT 1) SELECT 2"),
  ])
  func hints(dialect: SqlDialect, source: String, tree: String) {
    #expect(readTables(source, dialect) == tree)
  }

  @Test("AC 2.6: a word that goes on with the query in one place is a name in another", arguments: [
    "start", "connect", "use", "force", "ignore", "indexed", "apply", "lateral", "partition", "pivot", "hash", "sample", "table", "ordinality", "option", "window",
  ])
  func words(word: String) {
    #expect(readTables("(SELECT 1 FROM a \(word)) AS b", .ansi) == "(SELECT 1 FROM a AS \(word)) AS b")
    #expect(readTables("(SELECT 1) \(word) (a) WHERE x", .postgresql) == "(SELECT 1) AS \(word) (a) WHERE x")
    #expect(readTables("outer, a outer WHERE x", .ansi) == "outer CROSS JOIN a AS outer WHERE x")
    #expect(readTables("\(word) a, b \(word) WHERE x", .ansi) == "\(word) AS a CROSS JOIN b AS \(word) WHERE x")
    #expect(readTables("\(word), a \(word) JOIN \(word) ON x", .ansi) == "\(word) CROSS JOIN (a AS \(word) INNER JOIN \(word) ON x)")
  }

  @Test("AC 2.6: words that only one dialect has, and only before a group, are names there too", arguments: [
    (SqlDialect.mysql, "partition"), (.oracle, "partition"), (.oracle, "sample"), (.oracle, "pivot"), (.oracle, "unpivot"), (.sqlServer, "option"), (.sqlServer, "pivot"),
  ])
  func groupWords(dialect: SqlDialect, word: String) {
    #expect(read("SELECT a \(word), b \(word) FROM c \(word)", dialect) == "SELECT a AS \(word), b AS \(word) FROM c AS \(word)")
  }

  // MARK: - Mistakes

  @Test("AC 3.2: one message for a mistake in a table", arguments: [
    ("SELECT * FROM a, WHERE b", "SELECT * FROM a CROSS JOIN  WHERE b !! 1:18 Expected a table name before 'WHERE'"),
    ("SELECT * FROM a, LEFT JOIN b ON c, INNER JOIN d ON e, f", "SELECT * FROM a LEFT JOIN b ON c INNER JOIN d ON e CROSS JOIN f !! 1:16 Unexpected ','; 1:34 Unexpected ','"),
    ("SELECT * FROM a, RIGHT OUTER JOIN b ON c", "SELECT * FROM a RIGHT JOIN b ON c !! 1:16 Unexpected ','"),
    ("SELECT * FROM (a, NATURAL JOIN b), JOIN c", "SELECT * FROM (a NATURAL INNER JOIN b) INNER JOIN c !! 1:17 Unexpected ','; 1:34 Unexpected ','"),
    ("SELECT * FROM a, CROSS APPLY f(b)", "SELECT * FROM a CROSS APPLY F(b) !! 1:16 Unexpected ','"),
    ("SELECT * FROM a JOIN ON b", "SELECT * FROM a INNER JOIN  ON b !! 1:22 Expected a table name before 'ON'"),
    ("SELECT * FROM a LEFT b ON c", "SELECT * FROM a LEFT JOIN b ON c !! 1:22 Expected 'JOIN' before 'b'"),
    ("SELECT * FROM a NATURAL b", "SELECT * FROM a NATURAL INNER JOIN b !! 1:25 Expected 'JOIN' before 'b'"),
    ("SELECT * FROM (a JOIN b ON c WHERE d", "SELECT * FROM (a INNER JOIN b ON c) WHERE d !! 1:30 Expected ')' before 'WHERE'"),
    ("SELECT * FROM (a b c) WHERE d", "SELECT * FROM a AS b WHERE d !! 1:20 Expected ')' before 'c'"),
    ("SELECT * FROM () WHERE d", "SELECT * FROM  WHERE d !! 1:16 Expected a table name before ')'"),
    ("SELECT * FROM a NATURAL JOIN b USING (c) WHERE d", "SELECT * FROM a NATURAL INNER JOIN b WHERE d !! 1:32 A natural join has no 'USING'"),
    ("SELECT * FROM a NATURAL LEFT JOIN b ON c = d", "SELECT * FROM a NATURAL LEFT JOIN b !! 1:37 A natural join has no 'ON'"),
    ("SELECT * FROM a OUTER JOIN b ON c", "SELECT * FROM a; ERROR(OUTER JOIN b ON c) !! 1:17 Unexpected 'OUTER'"),
    ("SELECT * FROM a JOIN b ON c ON d", "SELECT * FROM a INNER JOIN b ON c; ERROR(ON d) !! 1:29 Unexpected 'ON'"),
    ("SELECT * FROM a b(c,) WHERE d", "SELECT * FROM a AS b (c) WHERE d !! 1:21 Expected a column name before ')'"),
    ("SELECT * FROM a WITH (NOLOCK WHERE d", "SELECT * FROM a AS NOLOCK WHERE d !! 1:23 Expected ')' before 'NOLOCK'"),
    ("SELECT * FROM LATERAL (SELECT 1 b", "SELECT * FROM LATERAL (SELECT 1 AS b) !! 1:34 Expected ')'"),
    ("SELECT * FROM a INNER OUTER JOIN b ON c", "SELECT * FROM a INNER JOIN OUTER INNER JOIN b ON c !! 1:23 Expected 'JOIN' before 'OUTER'"),
    ("SELECT * FROM a INNER x JOIN b ON c", "SELECT * FROM a INNER JOIN x INNER JOIN b ON c !! 1:23 Expected 'JOIN' before 'x'"),
    ("SELECT * FROM (SELECT 1) (b)", "SELECT * FROM (SELECT 1); ERROR(( b )) !! 1:26 Unexpected '('"), ("SELECT * FROM a NOT b", "SELECT * FROM a; ERROR(NOT b) !! 1:17 Unexpected 'NOT'"),
    ("SELECT * FROM OPENJSON(a) WITH (b int AS c)", "SELECT * FROM OPENJSON(a) (b INT) !! 1:42 Expected 'JSON' before 'c'"),
  ])
  func messages(source: String, tree: String) {
    #expect(read(source, .postgresql) == tree)
  }

  @Test("AC-GAP-004: what the parser does not know is no alias", arguments: [
    (.sqlServer, "PIVOT (SUM(b) FOR c IN (1, 2)) d"), (.oracle, "PIVOT (SUM(b) FOR c IN (1, 2))"), (.sqlServer, "UNPIVOT (b FOR c IN (d, e)) f"),
    (.oracle, "UNPIVOT (b FOR c IN (d, e))"), (.mysql, "PARTITION (b) c"), (.oracle, "PARTITION (b) c"), (.oracle, "SAMPLE (10)"),
    (.ansi, "TABLESAMPLE SYSTEM (10)"),
  ] as [(SqlDialect, String)])
  func leftOut(dialect: SqlDialect, part: String) {
    let source = "SELECT * FROM a \(part); SELECT 1", word = part.prefix { $0 != " " }
    #expect(read(source, dialect).hasPrefix("SELECT * FROM a; ERROR("))
    #expect(mistakes(source, dialect) == ["1:17 Unexpected '\(word)'"])
  }
}
