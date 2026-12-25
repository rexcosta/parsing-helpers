import ParserCore
import SqlParser
import Testing

/// INSERT, UPDATE, DELETE and MERGE. In the trees, `ON DUPLICATE KEY UPDATE` is `ON CONFLICT DO UPDATE SET`, `OUTPUT` is `RETURNING`,
/// `TOP` is `LIMIT`, and the tables that a DELETE reads are behind `USING`.
@Suite("SQL changes")
struct SqlChangeTests {

  // MARK: - INSERT

  @Test("AC 2.1: where INSERT has its rows from", arguments: [
    (SqlDialect.postgresql, "INSERT INTO t DEFAULT VALUES", "INSERT INTO t DEFAULT VALUES"),
    (.postgresql, "INSERT INTO t (a, b) VALUES (DEFAULT, 2), (3, DEFAULT)", "INSERT INTO t (a, b) VALUES (DEFAULT, 2), (3, DEFAULT)"),
    (.postgresql, "INSERT INTO t (a) OVERRIDING SYSTEM VALUE VALUES (1)", "INSERT INTO t (a) VALUES (1)"),
    (.postgresql, "INSERT INTO t AS x (a) SELECT x FROM u", "INSERT INTO t AS x (a) SELECT x FROM u"),
    (.postgresql, "INSERT INTO t WITH a AS (SELECT 1) SELECT * FROM a", "INSERT INTO t WITH a AS (SELECT 1) SELECT * FROM a"),
    (.oracle, "INSERT INTO t x (x.a) VALUES (1)", "INSERT INTO t AS x (x.a) VALUES (1)"),
    (.mysql, "INSERT INTO t SET a = 1, t.b = DEFAULT", "INSERT INTO t (a, t.b) VALUES (1, DEFAULT)"),
    (.mysql, "INSERT INTO t () VALUES ()", "INSERT INTO t () VALUES ()"), (.mysql, "INSERT t VALUE (1), ()", "INSERT INTO t VALUES (1), ()"),
    (.mysql, "INSERT INTO t VALUES ROW(1, 2), ROW(3, 4)", "INSERT INTO t VALUES (1, 2), (3, 4)"),
    (.sqlServer, "INSERT t (a) VALUES (1)", "INSERT INTO t (a) VALUES (1)"), (.sqlServer, "INSERT INTO @t EXEC sp_who", "INSERT INTO @t CALL sp_who()"),
    (.sqlServer, "INSERT INTO #t (a) EXECUTE dbo.p @x = 1, 2", "INSERT INTO #t (a) CALL dbo.p({:x = 1}, 2)"),
    (.sqlServer, "INSERT INTO t OUTPUT inserted.a EXEC p", "INSERT INTO t CALL p() RETURNING inserted.a"),
    (.sqlServer, "INSERT TOP (5) PERCENT INTO t WITH (TABLOCK) (a) SELECT b FROM u", "INSERT INTO t (a) SELECT b FROM u LIMIT (5) PERCENT"),
  ])
  func rows(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 4.2: what to do with a row that is there already", arguments: [
    (SqlDialect.postgresql, "INSERT INTO t (a) VALUES (1) ON CONFLICT DO NOTHING", "INSERT INTO t (a) VALUES (1) ON CONFLICT DO NOTHING"),
    (.postgresql, "INSERT INTO t VALUES (1) ON CONFLICT (a, LOWER(b) DESC) WHERE c > 0 DO UPDATE SET a = EXCLUDED.a, (b, c) = (1, DEFAULT) WHERE t.d IS NULL RETURNING *",
     "INSERT INTO t VALUES (1) ON CONFLICT (a, LOWER(b) DESC) WHERE {c > 0} DO UPDATE SET a = EXCLUDED.a, (b, c) = ROW(1, DEFAULT) WHERE {t.d IS NULL} RETURNING *"),
    (.postgresql, "INSERT INTO t VALUES (1) ON CONFLICT ON CONSTRAINT t_pkey DO NOTHING", "INSERT INTO t VALUES (1) ON CONFLICT ON CONSTRAINT t_pkey DO NOTHING"),
    (.postgresql, #"INSERT INTO t VALUES (1) ON CONFLICT (a COLLATE "C") DO NOTHING"#, "INSERT INTO t VALUES (1) ON CONFLICT ({a COLLATE C}) DO NOTHING"),
    (.sqlite, "INSERT INTO t SELECT * FROM u WHERE TRUE ON CONFLICT (a) DO UPDATE SET b = excluded.b", "INSERT INTO t SELECT * FROM u WHERE TRUE ON CONFLICT (a) DO UPDATE SET b = excluded.b"),
    (.sqlite, "INSERT INTO t DEFAULT VALUES ON CONFLICT (a) DO NOTHING ON CONFLICT DO UPDATE SET b = 1",
     "INSERT INTO t DEFAULT VALUES ON CONFLICT (a) DO NOTHING ON CONFLICT DO UPDATE SET b = 1"),
    (.postgresql, "INSERT INTO t SELECT * FROM u JOIN v ON CONFLICT DO NOTHING", "INSERT INTO t SELECT * FROM u INNER JOIN v ON CONFLICT DO NOTHING"),
    (.mysql, "INSERT INTO t (a) VALUES (1) ON DUPLICATE KEY UPDATE a = VALUES(a), b = b + 1", "INSERT INTO t (a) VALUES (1) ON CONFLICT DO UPDATE SET a = VALUES(a), b = {b + 1}"),
    (.mysql, "INSERT INTO t VALUES (1, 2) AS new ON DUPLICATE KEY UPDATE a = new.b", "INSERT INTO t VALUES (1, 2) AS new ON CONFLICT DO UPDATE SET a = new.b"),
    (.mysql, "INSERT INTO t SET a = 1 AS new(b) ON DUPLICATE KEY UPDATE a = b", "INSERT INTO t (a) VALUES (1) AS new (b) ON CONFLICT DO UPDATE SET a = b"),
    (.mysql, "INSERT INTO t SELECT a FROM u JOIN v ON DUPLICATE KEY UPDATE a = 1", "INSERT INTO t SELECT a FROM u INNER JOIN v ON CONFLICT DO UPDATE SET a = 1"),
  ])
  func conflicts(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 4.2: what to do with a row that cannot be written", arguments: [
    (SqlDialect.sqlite, "INSERT OR REPLACE INTO t VALUES (1)", "INSERT OR REPLACE INTO t VALUES (1)"), (.sqlite, "insert or abort into t values (1)", "INSERT OR ABORT INTO t VALUES (1)"),
    (.sqlite, "INSERT OR IGNORE INTO t SELECT 1", "INSERT OR IGNORE INTO t SELECT 1"), (.sqlite, "INSERT OR FAIL INTO t VALUES (1)", "INSERT OR FAIL INTO t VALUES (1)"),
    (.sqlite, "REPLACE INTO t (a) VALUES (1)", "INSERT OR REPLACE INTO t (a) VALUES (1)"), (.sqlite, "UPDATE OR ROLLBACK t SET a = 1", "UPDATE OR ROLLBACK t SET a = 1"),
    (.mysql, "REPLACE t SET a = 1", "INSERT OR REPLACE INTO t (a) VALUES (1)"), (.mysql, "REPLACE DELAYED INTO t VALUES (1)", "INSERT OR REPLACE INTO t VALUES (1)"),
    (.postgresql, "INSERT INTO t (nowait) VALUES (1)", "INSERT INTO t (nowait) VALUES (1)"),
    (.mysql, "INSERT IGNORE INTO t VALUES (1)", "INSERT IGNORE INTO t VALUES (1)"), (.mysql, "INSERT HIGH_PRIORITY IGNORE t VALUES (1)", "INSERT IGNORE INTO t VALUES (1)"),
    (.mysql, "UPDATE LOW_PRIORITY IGNORE t SET a = 1", "UPDATE IGNORE t SET a = 1"), (.mysql, "DELETE LOW_PRIORITY QUICK IGNORE FROM t", "DELETE IGNORE FROM t"),
    (.ansi, "INSERT DELAYED IGNORE INTO t VALUES (1)", "INSERT IGNORE INTO t VALUES (1)"),
  ])
  func orActions(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  // MARK: - UPDATE and DELETE

  @Test("AC 2.1: the new values of an UPDATE", arguments: [
    (SqlDialect.postgresql, "UPDATE t SET (a, b) = (SELECT 1, 2), c = DEFAULT", "UPDATE t SET (a, b) = (SELECT 1, 2), c = DEFAULT"),
    (.oracle, "UPDATE t x SET (x.a, x.b) = (1, 2)", "UPDATE t AS x SET (x.a, x.b) = ROW(1, 2)"),
    (.postgresql, "UPDATE t SET a[1] = 5, b.c[i + 1][2:3] = 'x'", "UPDATE t SET a[1] = 5, b.c[i+1][2:3] = 'x'"),
    (.sqlServer, "UPDATE t SET a += 1, b -= 2, c *= 3, d /= 4, e %= 5, f &= 6, g |= 7, h ^= 8", "UPDATE t SET a += 1, b -= 2, c *= 3, d /= 4, e %= 5, f &= 6, g |= 7, h ^= 8"),
    (.sqlServer, "UPDATE t SET @v = a = b + 1", "UPDATE t SET @v = {a = {b + 1}}"), (.mysql, "UPDATE t SET a := 1", "UPDATE t SET a := 1"),
  ])
  func newValues(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.1: a change that reads other tables", arguments: [
    (SqlDialect.postgresql, "UPDATE t SET a = u.a FROM u JOIN v ON u.b = v.b WHERE t.c = u.c", "UPDATE t SET a = u.a FROM u INNER JOIN v ON {u.b = v.b} WHERE {t.c = u.c}"),
    (.postgresql, "UPDATE ONLY t AS x SET a = 1", "UPDATE t AS x SET a = 1"), (.ansi, "UPDATE ONLY t SET a = 1", "UPDATE t SET a = 1"), (.ansi, "UPDATE only SET a = 1", "UPDATE only SET a = 1"),
    (.ansi, "UPDATE statistics AS x SET a = 1", "UPDATE statistics AS x SET a = 1"), (.ansi, "UPDATE statistics\nSET a += 1, b = 2", "UPDATE statistics SET a += 1, b = 2"),
    (.ansi, "UPDATE statistics x\nSET (a, b) = (1, 2)", "UPDATE statistics AS x SET (a, b) = ROW(1, 2)"),
    (.sqlServer, "UPDATE x SET x.a = u.a FROM t AS x, u WHERE x.b = u.b", "UPDATE x SET x.a = u.a FROM t AS x CROSS JOIN u WHERE {x.b = u.b}"),
    (.mysql, "UPDATE t AS x LEFT JOIN u ON x.a = u.a SET x.b = 1, u.b = 2 WHERE u.c", "UPDATE t AS x LEFT JOIN u ON {x.a = u.a} SET x.b = 1, u.b = 2 WHERE u.c"),
    (.mysql, "UPDATE t, u SET t.a = u.a", "UPDATE t CROSS JOIN u SET t.a = u.a"),
    (.postgresql, "DELETE FROM ONLY t AS x USING u, v WHERE x.a = u.a", "DELETE FROM t AS x USING u CROSS JOIN v WHERE {x.a = u.a}"),
    (.mysql, "DELETE t, s.u FROM t JOIN s.u USING (a) WHERE b", "DELETE FROM t, s.u USING t INNER JOIN s.u USING (a) WHERE b"),
    (.mysql, "DELETE FROM t, u USING t JOIN u", "DELETE FROM t, u USING t INNER JOIN u"), (.mysql, "DELETE QUICK t FROM t, u", "DELETE FROM t USING t CROSS JOIN u"),
    (.sqlServer, "DELETE x FROM t AS x JOIN u ON x.a = u.a", "DELETE FROM x USING t AS x INNER JOIN u ON {x.a = u.a}"),
    (.sqlServer, "DELETE FROM t FROM t JOIN u ON a", "DELETE FROM t USING t INNER JOIN u ON a"),
    (.sqlServer, "DELETE t WHERE a = 1", "DELETE FROM t WHERE {a = 1}"), (.oracle, "DELETE t x WHERE x.a = 1", "DELETE FROM t AS x WHERE {x.a = 1}"),
    (.sqlServer, "UPDATE t WITH (ROWLOCK, UPDLOCK) SET a = 1 OPTION (MAXDOP 1)", "UPDATE t SET a = 1"), (.sqlServer, "DELETE FROM t WITH (TABLOCK) WHERE a", "DELETE FROM t WHERE a"),
    (.sqlite, "UPDATE t INDEXED BY i SET a = 1", "UPDATE t SET a = 1"), (.sqlite, "DELETE FROM t AS x NOT INDEXED WHERE a", "DELETE FROM t AS x WHERE a"),
    (.oracle, "DELETE FROM only t", "DELETE FROM only AS t"), (.mysql, "UPDATE statistics, u SET a = 1", "UPDATE statistics CROSS JOIN u SET a = 1"),
    (.postgresql, "UPDATE ignore t SET a = 1", "UPDATE ignore AS t SET a = 1"),
  ])
  func otherTables(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.1: a change of only some rows", arguments: [
    (SqlDialect.mysql, "UPDATE t SET a = 1 ORDER BY b DESC LIMIT 5", "UPDATE t SET a = 1 ORDER BY b DESC LIMIT 5"),
    (.sqlite, "UPDATE t SET a = 1 WHERE b ORDER BY c LIMIT 5 OFFSET 2", "UPDATE t SET a = 1 WHERE b ORDER BY c LIMIT 5 OFFSET 2"),
    (.sqlite, "DELETE FROM t WHERE a RETURNING b ORDER BY c LIMIT 2, 5", "DELETE FROM t WHERE a ORDER BY c LIMIT 5 OFFSET 2 RETURNING b"),
    (.mysql, "DELETE FROM t ORDER BY b LIMIT 5", "DELETE FROM t ORDER BY b LIMIT 5"), (.sqlServer, "UPDATE TOP (10) PERCENT t SET a = 1", "UPDATE t SET a = 1 LIMIT (10) PERCENT"),
    (.sqlServer, "DELETE TOP (10) FROM t WHERE a", "DELETE FROM t WHERE a LIMIT (10)"), (.sqlServer, "DELETE TOP (@n) t", "DELETE FROM t LIMIT (:n)"),
  ])
  func limits(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  // MARK: - What a change gives back

  @Test("AC 2.1: RETURNING and OUTPUT", arguments: [
    (SqlDialect.postgresql, "INSERT INTO t VALUES (1) RETURNING a AS b, c d, t.*", "INSERT INTO t VALUES (1) RETURNING a AS b, c AS d, t.*"),
    (.postgresql, "UPDATE t SET a = 1 FROM u WHERE b RETURNING u.*, a + 1", "UPDATE t SET a = 1 FROM u WHERE b RETURNING u.*, {a + 1}"),
    (.oracle, "INSERT INTO t VALUES (1) RETURNING a, b INTO :c, d", "INSERT INTO t VALUES (1) RETURNING a, b INTO :c, d"),
    (.sqlServer, "INSERT INTO t (a) OUTPUT inserted.id AS x, 1 y INTO @ids (id, n) VALUES (1)", "INSERT INTO t (a) VALUES (1) RETURNING inserted.id AS x, 1 AS y INTO @ids (id, n)"),
    (.sqlServer, "INSERT t OUTPUT inserted.* SELECT 1", "INSERT INTO t SELECT 1 RETURNING inserted.*"),
    (.sqlServer, "INSERT t OUTPUT inserted.a INTO b (SELECT 1)", "INSERT INTO t (SELECT 1) RETURNING inserted.a INTO b"),
    (.sqlServer, "UPDATE t SET a = 1 OUTPUT deleted.a, inserted.a FROM u WHERE b", "UPDATE t SET a = 1 FROM u WHERE b RETURNING deleted.a, inserted.a"),
    (.sqlServer, "DELETE FROM t OUTPUT deleted.* INTO dbo.log WHERE a", "DELETE FROM t WHERE a RETURNING deleted.* INTO dbo.log"),
    (.sqlServer, "DELETE t OUTPUT deleted.a FROM t JOIN u ON b", "DELETE FROM t USING t INNER JOIN u ON b RETURNING deleted.a"),
  ])
  func returning(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  // MARK: - WITH

  @Test("AC 2.1: WITH before a change", arguments: [
    "WITH a AS (SELECT 1) INSERT INTO t SELECT * FROM a", "WITH a AS (SELECT 1) UPDATE t SET b = 1 FROM a", "WITH RECURSIVE a (b) AS (SELECT 1), c AS (SELECT 2) DELETE FROM t USING a",
    "WITH a AS (DELETE FROM t RETURNING *) INSERT INTO u SELECT * FROM a", "WITH a AS (WITH b AS (SELECT 1) DELETE FROM t USING b RETURNING *) SELECT * FROM a",
    "WITH a AS (SELECT 1) MERGE INTO t USING a ON b WHEN MATCHED THEN DELETE", "EXPLAIN WITH a AS (SELECT 1) DELETE FROM t",
    "CREATE TABLE t (a INT); WITH a AS (SELECT 1) INSERT OR REPLACE INTO t DEFAULT VALUES",
  ])
  func withBeforeAChange(source: String) {
    #expect(read(source) == source)
  }

  @Test("AC 2.1: a table of WITH can have the name of a change, and what is left out does not hide the change")
  func namesInWith() {
    #expect(read("WITH merge AS (SELECT 1), replace AS (SELECT 2) SELECT * FROM merge") == "WITH merge AS (SELECT 1), replace AS (SELECT 2) SELECT * FROM merge")
    #expect(read("WITH a AS NOT MATERIALIZED (SELECT 1), b AS MATERIALIZED (SELECT 2) DELETE FROM t", .postgresql) == "WITH a AS (SELECT 1), b AS (SELECT 2) DELETE FROM t")
    #expect(read("WITH a AS (SELECT 1) SELECT (2) DELETE FROM t", .sqlServer) == "WITH a AS (SELECT 1) SELECT (2); DELETE FROM t")
  }

  // MARK: - MERGE

  @Test("AC 2.1: MERGE", arguments: [
    (SqlDialect.sqlServer, """
     MERGE INTO dbo.t WITH (HOLDLOCK) AS a USING (SELECT 1, 2) AS b (id, x) ON a.id = b.id
     WHEN MATCHED AND a.x <> b.x THEN UPDATE SET a.x = b.x, y += 1
     WHEN NOT MATCHED BY TARGET THEN INSERT (id, x) VALUES (b.id, b.x)
     WHEN NOT MATCHED BY SOURCE AND a.y > 1 THEN DELETE
     OUTPUT $action, inserted.id INTO @log OPTION (RECOMPILE)
     """, "MERGE INTO dbo.t AS a USING (SELECT 1, 2) AS b (id, x) ON {a.id = b.id} WHEN MATCHED AND {a.x != b.x} THEN UPDATE SET a.x = b.x, y += 1 "
       + "WHEN NOT MATCHED THEN INSERT (id, x) VALUES (b.id, b.x) WHEN NOT MATCHED BY SOURCE AND {a.y > 1} THEN DELETE RETURNING :action, inserted.id INTO @log"),
    (.sqlServer, "MERGE TOP (5) t USING u ON a WHEN MATCHED THEN DELETE", "MERGE INTO t USING u ON a WHEN MATCHED THEN DELETE LIMIT (5)"),
    (.oracle, """
     MERGE INTO t a USING u b ON (a.id = b.id) WHEN MATCHED THEN UPDATE SET a.x = b.x WHERE b.y = 1 DELETE WHERE a.z = 2
     WHEN NOT MATCHED THEN INSERT (id) VALUES (b.id) WHERE b.w = 3
     """, "MERGE INTO t AS a USING u AS b ON ({a.id = b.id}) WHEN MATCHED AND {b.y = 1} THEN UPDATE SET a.x = b.x DELETE WHERE {a.z = 2} "
       + "WHEN NOT MATCHED AND {b.w = 3} THEN INSERT (id) VALUES (b.id)"),
    (.postgresql, "MERGE INTO ONLY t USING (VALUES (1)) AS s (id) ON t.id = s.id WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT DEFAULT VALUES RETURNING merge_action(), t.*",
     "MERGE INTO t USING (VALUES (1)) AS s (id) ON {t.id = s.id} WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT DEFAULT VALUES RETURNING MERGE_ACTION(), t.*"),
    (.postgresql, "MERGE INTO t USING u ON a WHEN NOT MATCHED THEN INSERT (a) OVERRIDING USER VALUE VALUES (1)", "MERGE INTO t USING u ON a WHEN NOT MATCHED THEN INSERT (a) VALUES (1)"),
    (.ansi, "MERGE INTO t USING u ON a WHEN NOT MATCHED THEN INSERT VALUES (1, DEFAULT)", "MERGE INTO t USING u ON a WHEN NOT MATCHED THEN INSERT VALUES (1, DEFAULT)"),
  ])
  func merge(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  // MARK: - Names and mistakes

  @Test("AC 2.6: the words of these clauses are names elsewhere", arguments: [
    "conflict", "nothing", "duplicate", "ignore", "replace", "output", "matched", "source", "target", "quick", "delayed", "action", "overriding", "do", "value",
  ], [SqlDialect.ansi, .sqlite, .sqlServer])
  func namesElsewhere(word: String, dialect: SqlDialect) {
    let query = "SELECT \(word), \(word).a AS \(word) FROM \(word) INNER JOIN t AS \(word) ON \(word) WHERE {\(word) = 1}"
    #expect(read(query.replacing("{", with: "").replacing("}", with: ""), dialect) == query)
    #expect(read("SELECT a \(word) FROM t \(word)", dialect) == "SELECT a AS \(word) FROM t AS \(word)")
    for change in ["INSERT INTO \(word) (\(word)) VALUES (\(word))", "UPDATE \(word) SET \(word) = \(word)", "DELETE FROM \(word) WHERE \(word)"] {
      #expect(read(change, dialect) == change)
    }
    #expect(readExpression("REPLACE(\(word), 'a', 'b')", dialect) == "REPLACE(\(word), 'a', 'b')")
  }

  @Test("AC 3.1: REPLACE begins a statement only before INTO")
  func replaceAtTheBeginningOfALine() {
    #expect(read("SELECT a\nREPLACE INTO t VALUES (1)", .mysql) == "SELECT a; INSERT OR REPLACE INTO t VALUES (1)")
    #expect(read("SELECT\n  REPLACE(a, 'b', 'c')\nFROM t", .mysql) == "SELECT REPLACE(a, 'b', 'c') FROM t")
    #expect(read("SELECT a\n  replace\nFROM t", .mysql) == "SELECT a AS replace FROM t")
  }

  @Test("AC 3.2: one message for a mistake in a change", arguments: [
    (SqlDialect.mysql, "DELETE FROM t, u WHERE a", "DELETE FROM t, u WHERE a !! 1:18 Expected 'USING' before 'WHERE'"),
    (.ansi, "INSERT t VALUES (1)", "INSERT INTO t VALUES (1) !! 1:8 Expected 'INTO' before 't'"),
    (.ansi, "INSERT INTO t () VALUES (1)", "INSERT INTO t () VALUES (1) !! 1:16 Expected a column name before ')'"),
    (.ansi, "INSERT INTO t a VALUES (1)", "ERROR(INSERT INTO t a VALUES ( 1 )) !! 1:15 Expected 'VALUES' or 'SELECT' before 'a'"),
    (.postgresql, "INSERT INTO t OVERRIDING VALUES (1)", "INSERT INTO t VALUES (1) !! 1:26 Expected 'VALUE' before 'VALUES'"),
    (.ansi, "INSERT INTO t DEFAULT (1)", "ERROR(INSERT INTO t DEFAULT ( 1 )) !! 1:15 Expected 'VALUES' or 'SELECT' before 'DEFAULT'"),
    (.sqlite, "INSERT OR DELETE INTO t VALUES (1)", "ERROR(INSERT OR DELETE INTO t VALUES ( 1 )) !! 1:11 Expected 'REPLACE' or 'IGNORE' before 'DELETE'"),
    (.ansi, "INSERT INTO t VALUES (1) ON CONFLICT", "INSERT INTO t VALUES (1) ON CONFLICT DO NOTHING !! 1:37 Expected 'DO'"),
    (.ansi, "INSERT INTO t VALUES (1) ON CONFLICT DO; SELECT 1", "INSERT INTO t VALUES (1) ON CONFLICT DO NOTHING; SELECT 1 !! 1:40 Expected 'NOTHING' or 'UPDATE' before ';'"),
    (.ansi, "INSERT INTO t VALUES (1) ON CONFLICT (a) DO UPDATE b = 1", "INSERT INTO t VALUES (1) ON CONFLICT (a) DO UPDATE SET b = 1 !! 1:52 Expected 'SET' before 'b'"),
    (.mysql, "INSERT INTO t VALUES (1) ON DUPLICATE KEY a = 1", "INSERT INTO t VALUES (1) ON CONFLICT DO UPDATE SET a = 1 !! 1:43 Expected 'UPDATE' before 'a'"),
    (.ansi, "UPDATE t SET a 1, b = 2", "UPDATE t SET a = 1, b = 2 !! 1:16 Expected '=' before '1'"), (.postgresql, "UPDATE t SET a += 1", "UPDATE t SET a = {+= 1} !! 1:16 Expected '=' before '+='"),
    (.ansi, "UPDATE t SET (a, ) = (1, 2)", "UPDATE t SET a = ROW(1, 2) !! 1:18 Expected a column name before ')'"),
    (.ansi, "UPDATE t SET WHERE a", "UPDATE t SET  =  WHERE a !! 1:14 Expected a column name before 'WHERE'"),
    (.ansi, "UPDATE SET a = 1", "ERROR(UPDATE SET a = 1) !! 1:8 Expected a table name before 'SET'"), (.postgresql, "UPDATE set SET a = 1", "UPDATE set SET a = 1"),
    (.mysql, "INSERT INTO VALUES (1)", "ERROR(INSERT INTO VALUES ( 1 )) !! 1:13 Expected a table name before 'VALUES'"),
    (.postgresql, "INSERT INTO values (values) VALUES (1)", "INSERT INTO values (values) VALUES (1)"),
    (.ansi, "INSERT INTO t (from, u.to, 1) VALUES (1)", "INSERT INTO t (from, u.to) VALUES (1) !! 1:28 Expected a column name before '1'"),
    (.ansi, "DELETE t WHERE a", "DELETE FROM t WHERE a !! 1:8 Expected 'FROM' before 't'"), (.mysql, "DELETE t, u WHERE a", "DELETE FROM t, u WHERE a !! 1:8 Expected 'FROM' before 't'"),
    (.ansi, "DELETE FROM t USING", "DELETE FROM t USING  !! 1:20 Expected a table name"), (.ansi, "UPDATE t SET a = 1 LIMIT", "UPDATE t SET a = 1 LIMIT  !! 1:25 Expected an expression"),
    (.oracle, "DELETE FROM t RETURNING a INTO", "DELETE FROM t RETURNING a INTO  !! 1:31 Expected an expression"),
    (.sqlServer, "DELETE FROM t OUTPUT deleted.a INTO (b)", "DELETE FROM t RETURNING deleted.a INTO  (b) !! 1:37 Expected a table name before '('"),
    (.ansi, "MERGE INTO t USING u", "MERGE INTO t USING u ON  !! 1:21 Expected 'ON'"), (.ansi, "MERGE INTO t USING u ON a", "MERGE INTO t USING u ON a !! 1:26 Expected 'WHEN'"),
    (.ansi, "MERGE INTO t USING u ON a WHEN x THEN DELETE", "MERGE INTO t USING u ON a WHEN MATCHED THEN DO NOTHING; ERROR(x THEN DELETE) !! 1:32 Expected 'MATCHED' before 'x'"),
    (.ansi, "MERGE INTO t USING u ON a WHEN MATCHED DELETE", "MERGE INTO t USING u ON a WHEN MATCHED THEN DELETE !! 1:40 Expected 'THEN' before 'DELETE'"),
    (.ansi, "MERGE INTO t USING u ON a WHEN MATCHED THEN; SELECT 1", "MERGE INTO t USING u ON a WHEN MATCHED THEN DO NOTHING; SELECT 1 !! 1:44 Expected 'UPDATE', 'INSERT' or 'DELETE' before ';'"),
    (.ansi, "MERGE INTO t USING u ON a WHEN MATCHED THEN DO", "MERGE INTO t USING u ON a WHEN MATCHED THEN DO NOTHING !! 1:47 Expected 'NOTHING'"),
    (.ansi, "MERGE INTO t USING u ON a WHEN NOT MATCHED THEN INSERT (a) SELECT 1",
     "MERGE INTO t USING u ON a WHEN NOT MATCHED THEN INSERT (a) DEFAULT VALUES; SELECT 1 !! 1:60 Expected 'VALUES' before 'SELECT'"),
    (.ansi, "WITH a AS (SELECT 1) UPDATE", "ERROR(WITH a AS ( SELECT 1 ) UPDATE) !! 1:28 Expected a table name"),
    (.mysql, "INSERT INTO t a) VALUES (1)", "ERROR(INSERT INTO t a ) VALUES ( 1 )) !! 1:15 Expected 'VALUES' or 'SELECT' before 'a'"),
    (.mysql, "INSERT INTO t (a) SET b = 1", "ERROR(INSERT INTO t ( a ) SET b = 1) !! 1:19 Expected 'VALUES' or 'SELECT' before 'SET'"),
    (.postgresql, "INSERT INTO t OVERRIDING SYSTEM VALUES (1)", "INSERT INTO t VALUES (1) !! 1:33 Expected 'VALUE' before 'VALUES'"),
    (.ansi, "INSERT INTO t (a(1)) VALUES (1)", "INSERT INTO t (a) VALUES (1) !! 1:17 Expected ')' before '('"),
    (.sqlite, "INSERT IGNORE INTO t VALUES (1)", "ERROR(INSERT IGNORE INTO t VALUES ( 1 )) !! 1:8 Expected 'INTO' before 'IGNORE'"),
    (.postgresql, "INSERT INTO t VALUES (1) OR CONFLICT DO NOTHING", "INSERT INTO t VALUES (1); ERROR(OR CONFLICT DO NOTHING) !! 1:26 Unexpected 'OR'"),
    (.postgresql, "INSERT INTO t VALUES (1) ON CONSTRAINT a DO NOTHING", "INSERT INTO t VALUES (1); ERROR(ON CONSTRAINT a DO NOTHING) !! 1:26 Unexpected 'ON'"),
    (.mysql, "UPDATE t SET a += 1", "UPDATE t SET a = {{+ } = 1} !! 1:16 Expected '=' before '+'"),
    (.ansi, "UPDATE t SET a b = 1", "UPDATE t SET a = {b = 1} !! 1:16 Expected '=' before 'b'"),
    (.postgresql, "UPDATE t SET a[1 = 5", "UPDATE t SET a = ARRAY[{1 = 5}] !! 1:15 Expected '=' before '['; 1:21 Expected ']'"),
    (.postgresql, "DELETE ignore t", "DELETE FROM ignore AS t !! 1:8 Expected 'FROM' before 'ignore'"),
    (.oracle, "DELETE FROM t RETURNING a INTO :b (c)", "DELETE FROM t RETURNING a INTO :b; ERROR(( c )) !! 1:35 Unexpected '('"),
    (.sqlServer, "MERGE INTO t USING u ON a WHEN MATCHED BY SOURCE THEN DELETE", "MERGE INTO t USING u ON a WHEN MATCHED THEN DO NOTHING; ERROR(BY SOURCE THEN DELETE) !! 1:40 Expected 'THEN' before 'BY'"),
    (.oracle, "MERGE INTO t USING u ON (a) WHEN MATCHED THEN UPDATE SET b = 1 c WHERE d", "MERGE INTO t USING u ON (a) WHEN MATCHED THEN UPDATE SET b = 1; ERROR(c WHERE d) !! 1:64 Unexpected 'c'"),
    (.sqlServer, "MERGE INTO t USING u ON a WHEN MATCHED THEN UPDATE SET b = 1\nDELETE t", "MERGE INTO t USING u ON a WHEN MATCHED THEN UPDATE SET b = 1; DELETE FROM t"),
    (.ansi, "MERGE INTO t USING u ON a WHEN MATCHED THEN a NOTHING", "MERGE INTO t USING u ON a WHEN MATCHED THEN DO NOTHING; ERROR(a NOTHING) !! 1:45 Expected 'UPDATE', 'INSERT' or 'DELETE' before 'a'"),
  ])
  func oneMessage(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 5.1: `column` is the first of the columns")
  func setClause() {
    let range = SourceRange.empty, value = SqlExpression.nullLiteral(range)
    #expect(SetClause(column: "a", value: value, range: range) == SetClause(columns: ["a"], op: "=", value: value, range: range))
    #expect(SetClause(columns: ["a", "b"], value: value, range: range).column == "a")
  }
}
