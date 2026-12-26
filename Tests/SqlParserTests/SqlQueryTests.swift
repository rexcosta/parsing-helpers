import ParserCore
import SqlParser
import Testing

/// Queries as a whole: limits, locks, set operations, `VALUES` and `WITH`. In the trees, each limit is `LIMIT … OFFSET …`, and the
/// locks stand behind it.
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
    (.ansi, "SELECT a FROM t ORDER BY a FETCH FIRST ROW ONLY", "SELECT a FROM t ORDER BY a LIMIT 1"), (.ansi, "SELECT a FROM t FETCH NEXT ROWS ONLY", "SELECT a FROM t LIMIT 1"),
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

  // MARK: - Locks

  @Test("AC 2.7: locks, in every dialect", arguments: [
    "SELECT a FROM t FOR UPDATE", "SELECT a FROM t FOR NO KEY UPDATE", "SELECT a FROM t FOR SHARE", "SELECT a FROM t FOR KEY SHARE", "SELECT a FOR UPDATE",
    "SELECT a FROM t FOR UPDATE NOWAIT", "SELECT a FROM t FOR SHARE SKIP LOCKED", "SELECT a FROM t FOR UPDATE WAIT 5", "SELECT a FROM t FOR UPDATE WAIT 5 MILLISECONDS",
    "SELECT a FROM t FOR UPDATE WAIT :b", "SELECT a FROM t FOR UPDATE WAIT FOREVER", "SELECT a FROM t FOR UPDATE OF t", "SELECT a FROM t FOR UPDATE OF a, t.b, s.t.c, x y NOWAIT",
    "SELECT * FROM t AS a CROSS JOIN u AS b FOR NO KEY UPDATE OF a, b SKIP LOCKED FOR KEY SHARE OF b NOWAIT FOR SHARE FOR UPDATE",
    "SELECT a FROM t WHERE b GROUP BY c HAVING d ORDER BY e DESC NULLS LAST LIMIT 1 OFFSET 2 FOR UPDATE OF t SKIP LOCKED", "SELECT a FROM t FOR UPDATE OF t FOR XML AUTO",
  ])
  func locks(source: String) {
    for dialect in [SqlDialect.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle] {
      let quoted = source.replacing("x y", with: dialect == .mysql ? "`x y`" : #""x y""#)
      #expect(read(quoted, dialect) == source)
      #expect(read(quoted.replacing("FOR", with: "\nfor").lowercased() + ";", dialect).uppercased() == source.uppercased())
    }
  }

  @Test("AC 2.7: where a lock can stand", arguments: [
    (SqlDialect.mysql, "SELECT a FROM t LOCK IN SHARE MODE", "SELECT a FROM t FOR SHARE"), (.mysql, "SELECT a FROM t b\nlock in share mode;", "SELECT a FROM t AS b FOR SHARE"),
    (.mysql, "SELECT a FROM (t) LOCK IN SHARE MODE", "SELECT a FROM t FOR SHARE"), (.mysql, "SELECT a FROM t WHERE b = lock LOCK IN SHARE MODE NOWAIT", "SELECT a FROM t WHERE {b = lock} FOR SHARE NOWAIT"),
    (.mysql, "SELECT a LOCK IN SHARE MODE", "SELECT a FOR SHARE"), (.mysql, "SELECT a FROM t LIMIT 5, 1 LOCK IN SHARE MODE FOR UPDATE", "SELECT a FROM t LIMIT 1 OFFSET 5 FOR SHARE FOR UPDATE"),
    (.mysql, "SELECT a FROM t INTO @b FOR UPDATE", "SELECT a INTO :b FROM t FOR UPDATE"), (.mysql, "SELECT a FROM t FOR UPDATE SKIP LOCKED INTO @b", "SELECT a INTO :b FROM t FOR UPDATE SKIP LOCKED"),
    (.postgresql, "SELECT a FROM t ORDER BY b FOR UPDATE SKIP LOCKED LIMIT 1", "SELECT a FROM t ORDER BY b LIMIT 1 FOR UPDATE SKIP LOCKED"),
    (.postgresql, "SELECT a FROM t FOR UPDATE FOR SHARE OF u OFFSET 5 LIMIT 1", "SELECT a FROM t LIMIT 1 OFFSET 5 FOR UPDATE FOR SHARE OF u"),
    (.postgresql, "SELECT a FROM t LIMIT 1 FOR UPDATE OF t OFFSET 5 FOR SHARE", "SELECT a FROM t LIMIT 1 OFFSET 5 FOR UPDATE OF t FOR SHARE"),
    (.oracle, "SELECT a FROM t FETCH FIRST ROW ONLY FOR UPDATE OF t.a WAIT 5 SECONDS\n/\nSELECT b", "SELECT a FROM t LIMIT 1 FOR UPDATE OF t.a WAIT 5 SECONDS; SELECT b"),
    (.sqlServer, "SELECT a FROM t FOR UPDATE OF a OPTION (MAXDOP 1)", "SELECT a FROM t FOR UPDATE OF a"),
  ])
  func placesOfLocks(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source) == tree)
  }

  @Test("AC 2.7: a lock in a query that is a part of something", arguments: [
    "SELECT * FROM (SELECT a FROM t FOR UPDATE) AS u", "SELECT (SELECT a FROM t FOR SHARE), {b IN (SELECT c FROM t LIMIT 1 FOR UPDATE)}, EXISTS (SELECT d FROM t FOR KEY SHARE)",
    "WITH a AS (SELECT b FROM t LIMIT 1 FOR UPDATE SKIP LOCKED) UPDATE u SET c = 1 WHERE {d IN (SELECT b FROM a)} RETURNING c", "WITH a AS (SELECT 1) SELECT b FROM a FOR UPDATE",
    "SELECT a FROM t UNION ALL SELECT b FROM u FOR UPDATE", "(SELECT a FROM t FOR UPDATE) UNION (SELECT b FROM u FOR SHARE) LIMIT 1 FOR UPDATE", "(SELECT a FROM t) FOR UPDATE",
    "((SELECT a FROM t FOR UPDATE) FOR SHARE)", "SELECT ((SELECT a FROM t) FOR UPDATE)", "SELECT {a = ANY(((SELECT b) FOR UPDATE))}", "SELECT * FROM ((SELECT a FROM t) FOR NO KEY UPDATE) AS u",
    "INSERT INTO t SELECT a FROM b FOR UPDATE", "INSERT INTO t (a) (SELECT b FROM c) FOR SHARE RETURNING a", "INSERT INTO t SELECT a FROM b FOR UPDATE NOWAIT ON CONFLICT DO NOTHING",
    "CREATE TABLE t AS SELECT a FROM b FOR UPDATE", "CREATE VIEW v AS SELECT a FROM b FOR UPDATE OF b", "EXPLAIN SELECT a FROM t FOR UPDATE", "VALUES (1) FOR UPDATE",
    "MERGE INTO t USING (SELECT a FROM b FOR UPDATE) AS c ON d WHEN MATCHED THEN DELETE", "DELETE FROM t WHERE {a = (SELECT b FROM u FOR UPDATE)}",
  ])
  func nestedLocks(source: String) {
    #expect(read(source.filter { !"{}".contains($0) }) == source)
    #expect(read(source.filter { !"{}".contains($0) }, .postgresql) == source)
  }

  @Test("AC 2.7: a lock, and what else MySQL can have behind the query")
  func locksInMySQL() {
    #expect(read("INSERT INTO t SELECT a FROM b LOCK IN SHARE MODE ON DUPLICATE KEY UPDATE c = 1", .mysql) == read("INSERT INTO t SELECT a FROM b FOR SHARE ON DUPLICATE KEY UPDATE c = 1", .mysql))
    #expect(read("INSERT INTO t SELECT a FROM b FOR SHARE ON DUPLICATE KEY UPDATE c = 1", .mysql).contains("FROM b FOR SHARE ON CONFLICT DO UPDATE SET c = 1"))
    #expect(read("CREATE TABLE t SELECT a FROM b FOR UPDATE", .mysql) == "CREATE TABLE t AS SELECT a FROM b FOR UPDATE")
  }

  @Test("AC 2.7: what a lock has, and its range")
  func partsOfLocks() {
    let source = "SELECT a FROM t FOR UPDATE OF t, u . b WAIT 5 seconds /* c */ LOCK IN SHARE MODE LIMIT 1"
    guard case .select(let node)? = SqlParser().parse(source).statements.first, let locks = node.locks, locks.count == 2 else { Issue.record("no locks"); return }
    #expect(locks.map(\.strength) == [.update, .share] && locks.map(\.names) == [["t", "u.b"], []] && locks[1].wait == nil)
    #expect(locks.map { String($0.range.substring(from: source)) } == ["FOR UPDATE OF t, u . b WAIT 5 seconds", "LOCK IN SHARE MODE"])
    guard case .wait(.integerLiteral("5", let range), unit: "SECONDS")? = locks[0].wait else { Issue.record("no time"); return }
    #expect(range.substring(from: source) == "5" && node.range.substring(from: source) == source)
  }

  @Test("AC 2.7: what has a FOR but locks nothing", arguments: [
    (SqlDialect.sqlServer, "SELECT a FROM share FOR XML PATH('')", "SELECT a FROM share FOR XML PATH('')"), (.sqlServer, "SELECT a FROM t FOR JSON AUTO", "SELECT a FROM t FOR JSON AUTO"),
    (.postgresql, "SELECT SUBSTRING((SELECT a) FOR share), SUBSTRING((SELECT a) FOR key), SUBSTRING(a FROM no FOR update(b))",
      "SELECT SUBSTRING((SELECT a), {FOR share}), SUBSTRING((SELECT a), {FOR key}), SUBSTRING(a, {FROM no}, {FOR UPDATE(b)})"),
    (.postgresql, "CREATE POLICY a ON b FOR UPDATE USING (c)", "RAW(CREATE POLICY a ON b FOR UPDATE USING ( c ))"),
    (.mysql, "INSERT INTO t SELECT a FROM b ON DUPLICATE KEY UPDATE c = 1", "INSERT INTO t SELECT a FROM b ON CONFLICT DO UPDATE SET c = 1"),
    (.sqlServer, "CREATE TRIGGER a ON b FOR UPDATE AS SELECT 1", "CREATE TRIGGER a RAW(ON b FOR UPDATE AS SELECT 1)"),
    (.sqlite, "SELECT lock IN share mode, SUM(a) OVER lock IN (1) FROM t WINDOW lock AS ()", "SELECT {lock IN share} AS mode, {SUM(a) OVER (lock) IN (1)} FROM t WINDOW lock AS ()"),
  ])
  func noLocks(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.7: the words of a lock are names elsewhere", arguments: ["share", "lock", "nowait", "skip", "locked", "wait", "of", "key", "no", "mode"])
  func wordsOfLocks(word: String) {
    let query = "SELECT \(word), a \(word), \(word)(b) FROM \(word) \(word) ORDER BY \(word)"
    let tree = "SELECT \(word), a AS \(word), \(word.uppercased())(b) FROM \(word) AS \(word) ORDER BY \(word)"
    for dialect in [SqlDialect.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle] {
      #expect(read(query, dialect) == tree)
      #expect(read("\(query) FOR SHARE", dialect) == "\(tree) FOR SHARE")
      if dialect != .oracle || word != "nowait" { #expect(read("\(query) FOR UPDATE OF a, \(word) NOWAIT", dialect) == "\(tree) FOR UPDATE OF a, \(word) NOWAIT") }
    }
    #expect(read("SELECT a FROM \(word) FOR UPDATE", .mysql) == "SELECT a FROM \(word) FOR UPDATE")
    #expect(read("SELECT a FROM t \(word) LOCK IN SHARE MODE", .mysql) == "SELECT a FROM t AS \(word) FOR SHARE")
  }

  @Test("AC 2.7: FOR is a name where one has to stand")
  func forAsAName() {
    #expect(read("SELECT for, for share, a AS for FROM for share, t AS for WHERE for = 1 ORDER BY for FOR SHARE OF for")
      == "SELECT for, for AS share, a AS for FROM for AS share CROSS JOIN t AS for WHERE {for = 1} ORDER BY for FOR SHARE OF for")
  }

  // MARK: - Set operations

  @Test("AC 2.1: parentheses in a set operation", arguments: [
    "(SELECT a) UNION (SELECT b ORDER BY c LIMIT 1) ORDER BY d LIMIT 2", "SELECT a UNION (SELECT b EXCEPT ALL SELECT c) INTERSECT SELECT d", "(SELECT a) LIMIT 1",
    "((SELECT a) UNION ALL (SELECT b)) EXCEPT (SELECT c)", "(((SELECT a)))", "WITH a AS (SELECT 1) (SELECT * FROM a) UNION SELECT 2",
    "(WITH a AS (SELECT 1) SELECT * FROM a) UNION (SELECT 2 UNION SELECT 3)",
    "SELECT ((SELECT a) UNION (SELECT b)), ((SELECT a))",
    "SELECT * FROM ((SELECT a) UNION ALL (SELECT b)) AS t", "SELECT * FROM ((SELECT a) AS t INNER JOIN u ON x)",
    "SELECT F(((SELECT a) UNION SELECT b))",
    "SELECT a UNION ALL SELECT b", "SELECT * FROM ((SELECT a) ORDER BY a LIMIT 1) AS t", "CREATE VIEW v AS (SELECT a) UNION (SELECT b)", "INSERT INTO t (SELECT a FROM b) UNION SELECT c", "INSERT INTO t (a, b) (SELECT c, d)",
  ])
  func parentheses(source: String) {
    #expect(read(source) == source)
    #expect(read("SELECT a UNION DISTINCT SELECT b") == "SELECT a UNION SELECT b")
  }

  @Test("AC 2.2: a query in parentheses as a part of an expression", arguments: [
    ("a IN ((SELECT 1) UNION SELECT 2)", "{a IN ((SELECT 1) UNION SELECT 2)}"), ("EXISTS ((SELECT 1) EXCEPT (SELECT 2))", "EXISTS ((SELECT 1) EXCEPT (SELECT 2))"),
    ("f((SELECT 1) UNION SELECT 2)", "F(((SELECT 1) UNION SELECT 2))"), ("((SELECT 1) + 1) * 2", "{({(SELECT 1) + 1}) * 2}"), ("((SELECT 1), 2)", "ROW((SELECT 1), 2)"),
    ("(((SELECT 1) UNION SELECT 2) INTERSECT SELECT 3)", "(((SELECT 1) UNION SELECT 2) INTERSECT SELECT 3)"), ("ARRAY(WITH b AS (SELECT 1) SELECT 2)", "ARRAY((WITH b AS (SELECT 1) SELECT 2))"),
    ("a = ANY (VALUES (1), (2))", "{a = ANY((VALUES (1), (2)))}"), ("a IN (WITH b AS (SELECT 1) SELECT * FROM b)", "{a IN (WITH b AS (SELECT 1) SELECT * FROM b)}"),
    ("(VALUES (1), (2))", "(VALUES (1), (2))"), ("((SELECT 1) LIMIT 1) + 1", "{((SELECT 1) LIMIT 1) + 1}"), ("((SELECT 1) OFFSET 1)", "((SELECT 1) OFFSET 1)"),
    ("ARRAY_AGG((SELECT a) ORDER BY b)", "ARRAY_AGG((SELECT a) ORDER BY b)"), ("ARRAY((SELECT a) ORDER BY b)", "ARRAY(((SELECT a) ORDER BY b))"),
    ("a = ANY ((SELECT 1) ORDER BY 1)", "{a = ANY(((SELECT 1) ORDER BY 1))}"),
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

  @Test("AC 2.7: a lock cannot stand before a set operation", arguments: ["FOR UPDATE", "FOR SHARE OF b NOWAIT", "LOCK IN SHARE MODE", "ORDER BY b FOR UPDATE", "FOR UPDATE LIMIT 1"])
  func lockBeforeASetOperation(clause: String) {
    #expect(mistakes("SELECT a \(clause) UNION SELECT c; SELECT 1") == ["1:\(11 + clause.count) A query with a lock needs parentheses before 'UNION'"])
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
    (#"WITH "a.b" AS (SELECT 1) SELECT * FROM "a.b""#, #"WITH "a.b" AS (SELECT 1) SELECT * FROM "a.b""#),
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
    (.mysql, "SELECT SQL_CALC_FOUND_ROWS DISTINCT a FROM t", "SELECT DISTINCT a FROM t"), (.mysql, "SELECT HIGH_PRIORITY ALL a", "SELECT a"),
    (.mysql, "SELECT SQL_CALC_FOUND_ROWS * FROM t", "SELECT * FROM t"), (.mysql, "SELECT DISTINCT HIGH_PRIORITY SQL_NO_CACHE a FROM t", "SELECT DISTINCT a FROM t"),
    (.mysql, "SELECT HIGH_PRIORITY STRAIGHT_JOIN a FROM t", "SELECT a FROM t"),
    (.mysql, "SELECT straight_join, sql_cache FROM t", "SELECT straight_join, sql_cache FROM t"), (.mysql, "SELECT a = 1 FROM t", "SELECT {a = 1} FROM t"),
    (.mysql, "SELECT DISTINCTROW a FROM t", "SELECT DISTINCT a FROM t"), (.oracle, "SELECT UNIQUE a FROM t", "SELECT DISTINCT a FROM t"),
    (.oracle, "SELECT a FROM t WHERE b START WITH c IS NULL CONNECT BY NOCYCLE PRIOR d = c AND e ORDER SIBLINGS BY f",
      "SELECT a FROM t WHERE b START WITH {c IS NULL} CONNECT BY NOCYCLE {{{PRIOR d} = c} AND e} ORDER SIBLINGS BY f"),
    (.oracle, "SELECT LEVEL FROM dual CONNECT BY LEVEL <= 10 START WITH a = 1 GROUP BY b", "SELECT LEVEL FROM dual START WITH {a = 1} CONNECT BY {LEVEL <= 10} GROUP BY b"),
    (.oracle, "SELECT a MINUS SELECT b", "SELECT a MINUS SELECT b"), (.oracle, "SELECT a FROM t CONNECT BY PRIOR a = b\nSTART TRANSACTION", "SELECT a FROM t CONNECT BY {{PRIOR a} = b}; BEGIN"),
    (.mysql, "SELECT a FROM t\nUSE xml", "SELECT a FROM t; USE xml"),
    (.postgresql, "SELECT high_priority + b, sql_cache * 2 FROM t (nolock)", "SELECT {high_priority + b}, {sql_cache * 2} FROM T(nolock)"),
    (.mysql, "SELECT prior REGEXP 'b' FROM t", "SELECT {prior REGEXP 'b'} FROM t"),
    (.sqlServer, "SELECT a FROM t GROUP BY SUM(a) OVER (ORDER BY binary ROWS 1 PRECEDING)", "SELECT a FROM t GROUP BY SUM(a) OVER (ORDER BY binary ROWS 1 PRECEDING)"),
  ])
  func dialects(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 4.2: queries in SQL Server", arguments: [
    ("SELECT Total = SUM(a), [b c] = 1, 'd' = NULL, @e = f, g.h = 2 FROM t", "SELECT SUM(a) AS Total, 1 AS b c, NULL AS d, {:e = f}, {g.h = 2} FROM t"),
    ("SELECT a INTO #b FROM t", "SELECT a INTO #b FROM t"), ("SELECT next a FOR XML AUTO", "SELECT next AS a FOR XML AUTO"), ("SELECT a FROM t OPTION (RECOMPILE, MAXDOP 1); SELECT 1", "SELECT a FROM t; SELECT 1"),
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
    ("WITH AS (SELECT 1) SELECT 2", "WITH  AS (SELECT 1) SELECT 2 !! 1:6 Expected a name before 'AS'"),
    ("WITH a AS (DROP TABLE b) SELECT 1", "WITH a AS (SELECT ) SELECT 1 !! 1:12 Expected 'SELECT' before 'DROP'"),
    ("SELECT 1 UNION ALL DISTINCT SELECT 2", "SELECT 1 UNION ALL SELECT DISTINCT ; SELECT 2 !! 1:20 Expected 'SELECT' before 'DISTINCT'"),
    ("SELECT a INTO b FROM t INTO c", "SELECT a INTO b FROM t; ERROR(INTO c) !! 1:24 Unexpected 'INTO'"),
    ("UPDATE t SET a = 1 FOR UPDATE", "UPDATE t SET a = 1; ERROR(FOR UPDATE) !! 1:20 Unexpected 'FOR'"),
    ("UPDATE t SET a = 1 INTO b FOR UPDATE", "UPDATE t SET a = 1; ERROR(FOR UPDATE) !! 1:27 Unexpected 'FOR'"),
    ("SELECT a FROM t FETCH FIRST 5 ROWS WITH b", "SELECT a FROM t LIMIT 5 WITH TIES; ERROR(b) !! 1:41 Expected 'TIES' before 'b'"),
  ])
  func messages(source: String, tree: String) {
    #expect(read(source) == tree)
  }

  @Test("AC 2.7: one message for a mistake in a lock", arguments: [
    ("SELECT a FROM t FOR", "SELECT a FROM t !! 1:20 Expected 'UPDATE' or 'SHARE'"), ("SELECT a FROM t FOR; SELECT 1", "SELECT a FROM t; SELECT 1 !! 1:20 Expected 'UPDATE' or 'SHARE' before ';'"),
    ("SELECT * FROM (SELECT a FOR) t", "SELECT * FROM (SELECT a) AS t !! 1:28 Expected 'UPDATE' or 'SHARE' before ')'"), ("SELECT a FROM t FOR b", "SELECT a FROM t; ERROR(FOR b) !! 1:17 Unexpected 'FOR'"),
    ("SELECT a FOR NO", "SELECT a FOR NO KEY UPDATE !! 1:16 Expected 'KEY'"), ("SELECT a FOR NO UPDATE; SELECT 1", "SELECT a FOR NO KEY UPDATE; SELECT 1 !! 1:17 Expected 'KEY' before 'UPDATE'"),
    ("SELECT a FOR KEY UPDATE; SELECT 1", "SELECT a FOR NO KEY UPDATE; SELECT 1 !! 1:14 Expected 'NO' before 'KEY'"), ("SELECT a FOR KEY; SELECT 1", "SELECT a FOR KEY SHARE; SELECT 1 !! 1:17 Expected 'SHARE' before ';'"),
    ("SELECT a FOR UPDATE OF", "SELECT a FOR UPDATE !! 1:23 Expected a table name"), ("SELECT a FOR UPDATE OF; SELECT 1", "SELECT a FOR UPDATE; SELECT 1 !! 1:23 Expected a table name before ';'"),
    ("SELECT a FOR UPDATE OF SKIP LOCKED", "SELECT a FOR UPDATE SKIP LOCKED !! 1:24 Expected a table name before 'SKIP'"),
    ("SELECT a FOR UPDATE OF b, WAIT 5 LIMIT 1", "SELECT a LIMIT 1 FOR UPDATE OF b WAIT 5 !! 1:27 Expected a table name before 'WAIT'"),
    ("SELECT a FOR UPDATE OF FOR SHARE", "SELECT a FOR UPDATE FOR SHARE !! 1:24 Expected a table name before 'FOR'"),
    ("SELECT a FOR UPDATE OF\nSELECT 1", "SELECT a FOR UPDATE; SELECT 1 !! 2:1 Expected a table name before 'SELECT'"), ("SELECT a FOR UPDATE OF b c", "SELECT a FOR UPDATE OF b; ERROR(c) !! 1:26 Unexpected 'c'"),
    ("SELECT a FOR UPDATE NOWAIT SKIP LOCKED; SELECT 1", "SELECT a FOR UPDATE NOWAIT; SELECT 1 !! 1:28 A lock has only one of 'NOWAIT', 'WAIT' and 'SKIP LOCKED'"),
    ("SELECT a FOR UPDATE WAIT 5 NOWAIT FOR SHARE", "SELECT a FOR UPDATE WAIT 5 FOR SHARE !! 1:28 A lock has only one of 'NOWAIT', 'WAIT' and 'SKIP LOCKED'"),
    ("SELECT a FOR UPDATE SKIP; SELECT 1", "SELECT a FOR UPDATE SKIP LOCKED; SELECT 1 !! 1:25 Expected 'LOCKED' before ';'"), ("SELECT a FOR UPDATE WAIT", "SELECT a FOR UPDATE WAIT  !! 1:25 Expected an expression"),
    ("SELECT a FOR UPDATE NOWAIT OF b", "SELECT a FOR UPDATE NOWAIT; ERROR(OF b) !! 1:28 Unexpected 'OF'"), ("SELECT a FOR UPDATE ORDER BY b", "SELECT a FOR UPDATE; ERROR(ORDER BY b) !! 1:21 Unexpected 'ORDER'"),
    ("SELECT a FROM t LOCK IN SHARE", "SELECT a FROM t AS LOCK; ERROR(IN SHARE) !! 1:22 Unexpected 'IN'"),
    ("SELECT a FROM t LOCK ON SHARE MODE", "SELECT a FROM t AS LOCK; ERROR(ON SHARE MODE) !! 1:22 Unexpected 'ON'"),
    ("SELECT a FROM t LOCK IN EXCLUSIVE MODE", "SELECT a FROM t AS LOCK; ERROR(IN EXCLUSIVE MODE) !! 1:22 Unexpected 'IN'"),
    ("SELECT a LOCK IN SHARE MODE OF b", "SELECT a FOR SHARE; ERROR(OF b) !! 1:29 Unexpected 'OF'"), ("SELECT ((a) FOR UPDATE)", "SELECT ((a)) !! 1:13 Expected ')' before 'FOR'"),
  ])
  func messagesInLocks(source: String, tree: String) {
    #expect(read(source) == tree)
  }

  @Test("AC 2.7: the messages for a lock say what the dialect knows")
  func messagesInLocksOfDialects() {
    #expect(mistakes("SELECT a FOR", .sqlServer) == ["1:13 Expected 'XML' or 'JSON'"])
    #expect(mistakes("SELECT a FOR", .oracle) == ["1:13 Expected 'UPDATE'"])
    for dialect in [SqlDialect.oracle, .sqlServer] { #expect(mistakes("SELECT a FOR UPDATE OF", dialect) == ["1:23 Expected a column name"]) }
    #expect(mistakes("SELECT a FOR UPDATE OF NOWAIT", .oracle) == ["1:24 Expected a column name before 'NOWAIT'"]) // Only Oracle reserves the word.
    #expect(read("SELECT a FROM nowait FOR UPDATE OF nowait", .postgresql) == "SELECT a FROM nowait FOR UPDATE OF nowait")
  }
}
