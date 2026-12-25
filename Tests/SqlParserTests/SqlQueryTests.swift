import ParserCore
import SqlParser
import Testing

/// Queries as a whole: limits, set operations, `VALUES` and `WITH`. In the trees, each limit is `LIMIT … OFFSET …`.
@Suite("SQL queries")
struct SqlQueryTests {

  // MARK: - Limits

  @Test("AC 2.1: a limit in each dialect", arguments: [
    (SqlDialect.sqlServer, "SELECT TOP 10 a, b FROM t ORDER BY a", "SELECT a, b FROM t ORDER BY a LIMIT 10"),
    (.sqlServer, "SELECT TOP 3 * FROM t", "SELECT * FROM t LIMIT 3"), (.sqlServer, "SELECT TOP 2.5 PERCENT a FROM t", "SELECT a FROM t LIMIT 2.5 PERCENT"),
    (.sqlServer, "SELECT DISTINCT TOP (@a + 5) PERCENT WITH TIES b FROM t", "SELECT DISTINCT b FROM t LIMIT ({:a + 5}) PERCENT WITH TIES"),
    (.sqlServer, "SELECT TOP (1) -a, b", "SELECT {- a}, b LIMIT (1)"), (.sqlServer, "SELECT ALL TOP @a b FROM t", "SELECT b FROM t LIMIT :a"),
    (.ansi, "SELECT TOP 10 a FROM t", "SELECT a FROM t LIMIT 10"), (.ansi, "SELECT TOP (10) a FROM t", "SELECT TOP(10) AS a FROM t"),
    (.sqlServer, "SELECT a FROM t ORDER BY a OFFSET 5 ROWS FETCH NEXT 10 ROWS ONLY", "SELECT a FROM t ORDER BY a LIMIT 10 OFFSET 5"),
    (.sqlServer, "SELECT a FROM t ORDER BY a OFFSET @b ROW", "SELECT a FROM t ORDER BY a OFFSET :b"),
    (.oracle, "SELECT a FROM t FETCH FIRST 10 PERCENT ROWS WITH TIES", "SELECT a FROM t LIMIT 10 PERCENT WITH TIES"),
    (.ansi, "SELECT a FROM t FETCH FIRST ROW ONLY", "SELECT a FROM t LIMIT 1"), (.ansi, "SELECT a FROM t FETCH NEXT ROWS ONLY", "SELECT a FROM t LIMIT 1"),
    (.mysql, "SELECT a FROM t LIMIT 5, 10", "SELECT a FROM t LIMIT 10 OFFSET 5"), (.mysql, "SELECT a FROM t LIMIT ?, ?", "SELECT a FROM t LIMIT ? OFFSET ?"),
    (.mysql, "SELECT a FROM t LIMIT 10 OFFSET 5", "SELECT a FROM t LIMIT 10 OFFSET 5"),
    (.postgresql, "SELECT a FROM t OFFSET 5 LIMIT 10", "SELECT a FROM t LIMIT 10 OFFSET 5"), (.postgresql, "SELECT a FROM t LIMIT ALL OFFSET 3", "SELECT a FROM t OFFSET 3"),
    (.postgresql, "SELECT a FROM t OFFSET 3", "SELECT a FROM t OFFSET 3"),
  ])
  func limits(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 4.2: FETCH needs an OFFSET in SQL Server")
  func fetchWithoutOffset() {
    #expect(mistakes("SELECT a FROM t ORDER BY a FETCH NEXT 10 ROWS ONLY; SELECT 1", .sqlServer) == ["1:28 'FETCH' needs an 'OFFSET' before it"])
    #expect(mistakes("SELECT a FROM t ORDER BY a FETCH NEXT 10 ROWS ONLY; SELECT 1", .oracle) == [])
  }

  // MARK: - Set operations

  @Test("AC 2.1: parentheses in a set operation", arguments: [
    "(SELECT a) UNION (SELECT b ORDER BY c LIMIT 1) ORDER BY d LIMIT 2", "SELECT a UNION (SELECT b EXCEPT ALL SELECT c) INTERSECT SELECT d", "(SELECT a) LIMIT 1",
    "((SELECT a) UNION ALL (SELECT b)) EXCEPT (SELECT c)", "(((SELECT a)))", "WITH a AS (SELECT 1) (SELECT * FROM a) UNION SELECT 2",
    "(WITH a AS (SELECT 1) SELECT * FROM a) UNION (SELECT 2 UNION SELECT 3)",
    "SELECT ((SELECT a) UNION (SELECT b)), ((SELECT a))",
    "SELECT * FROM ((SELECT a) UNION ALL (SELECT b)) AS t", "SELECT * FROM ((SELECT a) AS t INNER JOIN u ON x)",
    "SELECT F(((SELECT a) UNION SELECT b))",
    "SELECT * FROM ((SELECT a) ORDER BY a LIMIT 1) AS t", "CREATE VIEW v AS (SELECT a) UNION (SELECT b)", "INSERT INTO t (SELECT a FROM b) UNION SELECT c", "INSERT INTO t (a, b) (SELECT c, d)",
  ])
  func parentheses(source: String) {
    #expect(read(source) == source)
  }

  @Test("AC 2.2: a query in parentheses as a part of an expression", arguments: [
    ("a IN ((SELECT 1) UNION SELECT 2)", "{a IN ((SELECT 1) UNION SELECT 2)}"), ("EXISTS ((SELECT 1) EXCEPT (SELECT 2))", "EXISTS ((SELECT 1) EXCEPT (SELECT 2))"),
    ("f((SELECT 1) UNION SELECT 2)", "F(((SELECT 1) UNION SELECT 2))"), ("((SELECT 1) + 1) * 2", "{({(SELECT 1) + 1}) * 2}"), ("((SELECT 1), 2)", "ROW((SELECT 1), 2)"),
    ("(((SELECT 1) UNION SELECT 2) INTERSECT SELECT 3)", "(((SELECT 1) UNION SELECT 2) INTERSECT SELECT 3)"), ("ARRAY(WITH b AS (SELECT 1) SELECT 2)", "ARRAY((WITH b AS (SELECT 1) SELECT 2))"),
    ("a = ANY (VALUES (1), (2))", "{a = ANY((VALUES (1), (2)))}"), ("a IN (WITH b AS (SELECT 1) SELECT * FROM b)", "{a IN (WITH b AS (SELECT 1) SELECT * FROM b)}"),
    ("(VALUES (1), (2))", "(VALUES (1), (2))"), ("((SELECT 1) LIMIT 1) + 1", "{((SELECT 1) LIMIT 1) + 1}"), ("((SELECT 1) OFFSET 1)", "((SELECT 1) OFFSET 1)"),
    ("((SELECT 1) FETCH FIRST ROW ONLY)", "((SELECT 1) LIMIT 1)"), ("EXISTS (SELECT FROM t WHERE a)", "EXISTS (SELECT  FROM t WHERE a)"),
  ])
  func inExpressions(source: String, tree: String) {
    #expect(readExpression(source, .postgresql) == tree)
  }

  @Test("AC 3.2: what belongs to the whole cannot stand before a set operation", arguments: ["ORDER BY b", "LIMIT 1", "OFFSET 1", "FETCH FIRST ROW ONLY"])
  func orderBeforeASetOperation(clause: String) {
    let source = "SELECT a \(clause) UNION SELECT c; SELECT 1"
    #expect(mistakes(source) == ["1:\(11 + clause.count) A query with 'ORDER BY' or a limit needs parentheses before 'UNION'"])
    #expect(mistakes("(SELECT a \(clause)) UNION SELECT c; SELECT 1") == [])
  }

  // MARK: - VALUES and WITH

  @Test("AC 2.1: VALUES is a query", arguments: [
    (SqlDialect.postgresql, "VALUES (1, 'a'), (2, 'b') ORDER BY 1", "VALUES (1, 'a'), (2, 'b') ORDER BY 1"),
    (.sqlite, "VALUES (1) UNION ALL SELECT 2; SELECT 3", "VALUES (1) UNION ALL SELECT 2; SELECT 3"),
    (.sqlServer, "SELECT * FROM (VALUES (1, 2), (3, 4)) AS t(a, b)", "SELECT * FROM (VALUES (1, 2), (3, 4)) AS t (a, b)"),
    (.ansi, "WITH t(a) AS (VALUES (1), (2)) SELECT a FROM t", "WITH t (a) AS (VALUES (1), (2)) SELECT a FROM t"),
    (.mysql, "VALUES ROW(1, 2), ROW(3, 4)", "VALUES (1, 2), (3, 4)"), (.mysql, "SELECT (VALUES(a) + 1), VALUES(b)", "SELECT ({VALUES(a) + 1}), VALUES(b)"),
  ])
  func values(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.1: WITH before each query", arguments: [
    ("WITH a AS (WITH b AS (SELECT 1) SELECT * FROM b) SELECT * FROM a", "WITH a AS (WITH b AS (SELECT 1) SELECT * FROM b) SELECT * FROM a"),
    ("SELECT (WITH a AS (SELECT 1) SELECT * FROM a) FROM (WITH b AS (SELECT 2) SELECT * FROM b) c",
      "SELECT (WITH a AS (SELECT 1) SELECT * FROM a) FROM (WITH b AS (SELECT 2) SELECT * FROM b) AS c"),
    ("WITH recursive AS (SELECT 1) SELECT * FROM recursive", "WITH recursive AS (SELECT 1) SELECT * FROM recursive"),
    ("WITH RECURSIVE t(a) AS (SELECT 1) SELECT 2", "WITH RECURSIVE t (a) AS (SELECT 1) SELECT 2"),
    ("INSERT INTO t WITH a AS (SELECT 1) SELECT * FROM a", "INSERT INTO t WITH a AS (SELECT 1) SELECT * FROM a"),
    ("CREATE VIEW v AS WITH a AS (SELECT 1) SELECT * FROM a", "CREATE VIEW v AS WITH a AS (SELECT 1) SELECT * FROM a"),
    ("EXPLAIN WITH a AS (SELECT 1) SELECT * FROM a", "EXPLAIN WITH a AS (SELECT 1) SELECT * FROM a"),
    ("WITH a AS MATERIALIZED (SELECT 1), b AS NOT MATERIALIZED (SELECT 2) SELECT 3", "WITH a AS (SELECT 1), b AS (SELECT 2) SELECT 3"),
    ("WITH a AS (DELETE FROM t WHERE b RETURNING *) SELECT * FROM a", "WITH a AS (DELETE FROM t WHERE b RETURNING *) SELECT * FROM a"),
    ("WITH a AS (INSERT INTO t VALUES (1) RETURNING b), c AS (UPDATE t SET b = 1 RETURNING b) SELECT 1",
      "WITH a AS (INSERT INTO t VALUES (1) RETURNING b), c AS (UPDATE t SET b = 1 RETURNING b) SELECT 1"),
  ])
  func with(source: String, tree: String) {
    #expect(read(source, .postgresql) == tree)
  }

  // MARK: - What only some dialects have

  @Test("AC 4.2: queries in PostgreSQL, MySQL and Oracle", arguments: [
    (SqlDialect.postgresql, "SELECT DISTINCT ON (a, b.c) d, e FROM t", "SELECT DISTINCT ON (a, b.c) d, e FROM t"),
    (.postgresql, "SELECT a INTO TEMP TABLE b FROM t", "SELECT a INTO b FROM t"), (.postgresql, "SELECT a INTO temp FROM t", "SELECT a INTO temp FROM t"),
    (.mysql, "SELECT a, b INTO @c, @d FROM t", "SELECT a, b INTO :c, :d FROM t"), (.mysql, "SELECT a FROM t LIMIT 1 INTO @c", "SELECT a INTO :c FROM t LIMIT 1"),
    (.mysql, "SELECT SQL_CALC_FOUND_ROWS * FROM t", "SELECT * FROM t"), (.mysql, "SELECT DISTINCT HIGH_PRIORITY SQL_NO_CACHE a FROM t", "SELECT DISTINCT a FROM t"),
    (.mysql, "SELECT DISTINCTROW a FROM t", "SELECT DISTINCT a FROM t"), (.oracle, "SELECT UNIQUE a FROM t", "SELECT DISTINCT a FROM t"),
    (.oracle, "SELECT a FROM t WHERE b START WITH c IS NULL CONNECT BY NOCYCLE PRIOR d = c AND e ORDER SIBLINGS BY f",
      "SELECT a FROM t WHERE b START WITH {c IS NULL} CONNECT BY NOCYCLE {{{PRIOR d} = c} AND e} ORDER SIBLINGS BY f"),
    (.oracle, "SELECT LEVEL FROM dual CONNECT BY LEVEL <= 10 START WITH a = 1 GROUP BY b", "SELECT LEVEL FROM dual START WITH {a = 1} CONNECT BY {LEVEL <= 10} GROUP BY b"),
    (.oracle, "SELECT a MINUS SELECT b", "SELECT a MINUS SELECT b"),
  ])
  func dialects(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 4.2: queries in SQL Server", arguments: [
    ("SELECT Total = SUM(a), [b c] = 1, 'd' = NULL, @e = f, g.h = 2 FROM t", "SELECT SUM(a) AS Total, 1 AS b c, NULL AS d, {:e = f}, {g.h = 2} FROM t"),
    ("SELECT a INTO #b FROM t", "SELECT a INTO #b FROM t"), ("SELECT a FROM t OPTION (RECOMPILE, MAXDOP 1); SELECT 1", "SELECT a FROM t; SELECT 1"),
    ("SELECT STUFF((SELECT ',' + a FROM t ORDER BY a FOR XML PATH('')), 1, 1, '')", "SELECT STUFF((SELECT {',' + a} FROM t ORDER BY a FOR XML PATH('')), 1, 1, '')"),
    ("SELECT a FROM t FOR JSON PATH, ROOT('b') OPTION (MAXDOP 1)", "SELECT a FROM t FOR JSON PATH,ROOT('b')"),
    ("SELECT a FROM t FOR XML RAW ('b'), ELEMENTS XSINIL, TYPE", "SELECT a FROM t FOR XML RAW('b'),ELEMENTS XSINIL,TYPE"),
  ])
  func sqlServer(source: String, tree: String) {
    #expect(read(source, .sqlServer) == tree)
  }

  @Test("AC 2.6: the words of these clauses are names elsewhere", arguments: ["top", "first", "next", "ties", "percent", "value", "siblings", "nocycle", "option", "materialized", "json"])
  func words(word: String) {
    #expect(read("SELECT \(word), a \(word), \(word)(b) FROM \(word) \(word) ORDER BY \(word)")
      == "SELECT \(word), a AS \(word), \(word.uppercased())(b) FROM \(word) AS \(word) ORDER BY \(word)")
  }

  // MARK: - Mistakes

  @Test("AC 3.2: one message for a mistake in a query", arguments: [
    ("SELECT a FROM t LIMIT", "SELECT a FROM t LIMIT  !! 1:22 Expected an expression"),
    ("SELECT a FROM t LIMIT 5, ; SELECT 1", "SELECT a FROM t LIMIT  OFFSET 5; SELECT 1 !! 1:26 Expected an expression before ';'"),
    ("SELECT a FROM t LIMIT 5 LIMIT 6", "SELECT a FROM t LIMIT 5; ERROR(LIMIT 6) !! 1:25 Unexpected 'LIMIT'"),
    ("SELECT a FROM t FETCH FIRST 5 ONLY", "SELECT a FROM t LIMIT 5 !! 1:31 Expected 'ROWS' before 'ONLY'"),
    ("SELECT a FROM t FETCH FIRST 5 ROWS; SELECT 1", "SELECT a FROM t LIMIT 5; SELECT 1 !! 1:35 Expected 'ONLY' before ';'"),
    ("(SELECT a; SELECT 1", "(SELECT a); SELECT 1 !! 1:10 Expected ')' before ';'"),
    ("(SELECT a b c) UNION SELECT d", "(SELECT a AS b) UNION SELECT d !! 1:13 Expected ')' before 'c'"),
    ("SELECT a UNION (SELECT b", "SELECT a UNION (SELECT b) !! 1:25 Expected ')'"), ("SELECT a UNION ORDER BY b", "SELECT a UNION SELECT  ORDER BY b !! 1:16 Expected 'SELECT' before 'ORDER'"),
    ("WITH a AS SELECT 1", "WITH a AS (SELECT 1) SELECT  !! 1:11 Expected '(' before 'SELECT'"), ("VALUES 1, 2; SELECT 1", "ERROR(VALUES 1 , 2); SELECT 1 !! 1:1 Unexpected 'VALUES'"),
    ("VALUES (1), ; SELECT 1", "VALUES (1), (); SELECT 1 !! 1:13 Expected '(' before ';'"), ("(1 + 2); SELECT 1", "ERROR(( 1 + 2 )); SELECT 1 !! 1:1 Unexpected '('"),
    ("SELECT a INTO FROM t", "SELECT a INTO  FROM t !! 1:15 Expected an expression before 'FROM'"),
    ("SELECT a FROM t START WITH b ORDER BY c", "SELECT a FROM t START WITH b CONNECT BY  ORDER BY c !! 1:30 Expected 'CONNECT' before 'ORDER'"),
    ("SELECT DISTINCT ON a b", "SELECT DISTINCT ON (a) b !! 1:20 Expected '(' before 'a'"),
  ])
  func messages(source: String, tree: String) {
    #expect(read(source) == tree)
  }
}
