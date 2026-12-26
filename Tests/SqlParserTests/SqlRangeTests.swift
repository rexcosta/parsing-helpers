import ParserCore
import ParserTestUtilities
import SqlParser
import Testing

/// Every node with a range lies inside of the node around it, and a name or a literal is the text at its range. The nodes are
/// found by reflection, so a new one needs no change here.
@Suite("SQL ranges")
struct SqlRangeTests {
  private struct Walk {
    let source: String
    var nodes = 0
    var mistakes: [String] = []

    /// - Parameter outer: The range of the node around `value`.
    mutating func visit(_ value: Any, inside outer: SourceRange, _ path: String) {
      if value is Diagnostic || value is SqlToken { return } // Neither is a part of the tree.
      let children = Array(Mirror(reflecting: value).children)
      let own = children.lazy.compactMap { $0.value as? SourceRange }.first
      if let own {
        nodes += 1
        if own.start.offset < outer.start.offset || own.end.offset > outer.end.offset || own.start.offset > own.end.offset {
          mistakes.append("\(path) at \(own.start.offset)..<\(own.end.offset) in \(outer.start.offset)..<\(outer.end.offset)")
        }
      }
      if let expression = value as? SqlExpression { check(expression) }
      for (index, child) in children.enumerated() where !(child.value is SourceRange) {
        visit(child.value, inside: own ?? outer, "\(path).\(child.label ?? "\(index)")")
      }
    }

    private mutating func check(_ expression: SqlExpression) {
      let text = expression.range.substring(from: source)
      switch expression {
      case .identifier(let name, _) where !text.contains { "\"`['".contains($0) } && text != name,
        .integerLiteral(let name, _) where text != name && !text.isEmpty, .decimalLiteral(let name, _) where text != name:
        mistakes.append("'\(name)' at '\(text)'")
      default: break
      }
    }
  }

  /// - Returns: What is wrong, or an empty list.
  private static func mistakes(_ source: String, _ dialect: SqlDialect, atLeast count: Int = 1) -> [String] {
    guard let tree = SqlParser(dialect: dialect).parse(source).ast else { return ["no tree"] }
    var walk = Walk(source: source)
    walk.visit(tree, inside: tree.range, "")
    return walk.nodes < count ? ["only \(walk.nodes) nodes"] : walk.mistakes
  }

  @Test("AC 1.2: each part of an expression lies inside of it", arguments: [
    (SqlDialect.postgresql, #"a.b::numeric(4, 2) + -c [1] [2:3] * (d).e, ("f" || 'g') COLLATE "h" AT TIME ZONE 'i' <-> ROW(1, 2.5), ARRAY[[a], []]"#),
    (.postgresql, "a IS NOT DISTINCT FROM b, c NOTNULL, d NOT IN (1, 2), e IN (SELECT 1), f NOT BETWEEN 1 AND 2, g ILIKE h ESCAPE i, DATE '1', INTERVAL '1' DAY"),
    (.ansi, "CASE a WHEN 1 THEN b ELSE c END, CAST(d AS int), EXTRACT(YEAR FROM e), TRIM(BOTH 'f' FROM g), COUNT(DISTINCT h), (SELECT i), EXISTS (SELECT j)"),
    (.ansi, "SUM(a) FILTER (WHERE b > 1) OVER (w PARTITION BY c ORDER BY d DESC NULLS LAST ROWS BETWEEN 1 PRECEDING AND CURRENT ROW EXCLUDE TIES)"),
    (.ansi, "LISTAGG(a, ',') WITHIN GROUP (ORDER BY b), LAG(c) IGNORE NULLS OVER w, NEXT VALUE FOR d.e, xmlforest(f AS g), i(h => 1)"),
    (.mysql, "GROUP_CONCAT(a ORDER BY b SEPARATOR ';'), MATCH (c) AGAINST ('d' IN BOOLEAN MODE), 'e' 'f', INTERVAL g + 1 HOUR, BINARY h, @i := j"),
    (.oracle, "PRIOR a, b.c(+), :new.d, 0xFF, X'0a', B'1', e.*, NOT f"),
  ])
  func expressions(dialect: SqlDialect, source: String) {
    #expect(Self.mistakes("SELECT \(source) FROM t WINDOW w AS (PARTITION BY a)", dialect, atLeast: 12) == [])
  }

  @Test("AC 1.2: each part of a table lies inside of it", arguments: [
    (SqlDialect.ansi, "a, b c JOIN (d e, f) ON g, (h LEFT JOIN i USING (j)) k"), (.sqlServer, "a JOIN b JOIN c ON d ON e CROSS APPLY f(g) h"),
    (.postgresql, "f(a) WITH ORDINALITY AS b(c, d), LATERAL (SELECT e) f(g), h(i) AS (j int, k text[])"), (.sqlite, "a, b NATURAL JOIN c, d"),
  ])
  func tables(dialect: SqlDialect, source: String) {
    #expect(Self.mistakes("SELECT * FROM \(source) WHERE x", dialect, atLeast: 10) == [])
  }

  @Test("AC 1.2: each part of a query lies inside of it", arguments: [
    (SqlDialect.sqlServer, "SELECT DISTINCT TOP (5) PERCENT WITH TIES a = b, c INTO #d FROM e ORDER BY f OFFSET 1 ROWS FETCH NEXT ROW ONLY OPTION (MAXDOP 1)"),
    (.postgresql, "WITH a(b) AS (VALUES (1), (2)), c AS (DELETE FROM d RETURNING *) (SELECT DISTINCT ON (e) f LIMIT 1) UNION (SELECT g) ORDER BY h"),
    (.oracle, "SELECT a FROM b START WITH c CONNECT BY NOCYCLE PRIOR d = e ORDER SIBLINGS BY f"), (.mysql, "SELECT a FROM b LIMIT 1, 2 INTO @c"),
    (.postgresql, "(SELECT a FROM b FOR UPDATE OF b, c SKIP LOCKED LIMIT 1) UNION SELECT d FOR SHARE FOR KEY SHARE NOWAIT"), (.oracle, "SELECT a FROM b, (SELECT c FOR UPDATE WAIT 5 SECONDS) FOR UPDATE OF b.a WAIT :d"),
    (.mysql, "SELECT a FROM b WHERE c LOCK IN SHARE MODE INTO @d"),
  ])
  func queries(dialect: SqlDialect, source: String) {
    #expect(Self.mistakes(source, dialect, atLeast: 8) == [])
  }

  @Test("AC 1.2: each part of a change lies inside of it", arguments: [
    (SqlDialect.postgresql, "WITH a AS (SELECT 1) INSERT INTO b AS c (d, e) VALUES (1, 2), (3, DEFAULT) ON CONFLICT (f, lower(g)) WHERE h DO UPDATE SET (i, j) = (1, 2), k = 3 WHERE l RETURNING *, m AS n"),
    (.sqlServer, "INSERT TOP (5) PERCENT INTO a (b) OUTPUT inserted.b AS c, 1 INTO d (e, f) EXEC g @h = 1, 2"),
    (.mysql, "INSERT IGNORE INTO a VALUES (1, 2) AS b (c, d) ON DUPLICATE KEY UPDATE e = b.c, f = VALUES(g)"), (.mysql, "INSERT INTO a SET b = 1, c = 2"),
    (.sqlite, "REPLACE INTO a DEFAULT VALUES ON CONFLICT DO NOTHING RETURNING b"), (.oracle, "INSERT INTO a b VALUES (1, 2, 3) RETURNING c, d INTO :e, f"),
    (.postgresql, "UPDATE a AS b SET (c, d) = (SELECT 1, 2), e[1] = 2 FROM f JOIN g ON h, i WHERE j RETURNING k"), (.sqlServer, "UPDATE TOP (3) a SET @b = c += 1 OUTPUT deleted.d FROM e f WHERE g"),
    (.mysql, "UPDATE a b JOIN c ON d SET b.e = c.f WHERE g ORDER BY h DESC LIMIT 5"), (.sqlite, "UPDATE OR IGNORE a SET b = 1 WHERE c ORDER BY d LIMIT 5 OFFSET 6"),
    (.mysql, "DELETE a, b.c FROM a JOIN b USING (d) WHERE e + 1 > 2"), (.postgresql, "DELETE FROM a AS b USING c, d WHERE e RETURNING f + 1 AS g"), (.sqlServer, "DELETE TOP (3) a OUTPUT deleted.* INTO b FROM a JOIN c ON d"),
    (.sqlServer, "WITH a AS (SELECT 1 b) MERGE TOP (1) INTO c AS d USING a e ON f WHEN MATCHED AND g THEN UPDATE SET h = 1, i = 2 WHEN NOT MATCHED THEN INSERT (j) VALUES (k) WHEN NOT MATCHED BY SOURCE THEN DELETE OUTPUT $action"),
    (.oracle, "MERGE INTO a b USING (SELECT 1 FROM c) d ON (e) WHEN MATCHED THEN UPDATE SET f = 1 WHERE g DELETE WHERE h WHEN NOT MATCHED THEN INSERT (i) VALUES (j) WHERE k"),
  ])
  func changes(dialect: SqlDialect, source: String) {
    #expect(SqlParser(dialect: dialect).parse(source).diagnostics.errors.map(\.message) == [])
    #expect(Self.mistakes(source, dialect, atLeast: 4) == [])
  }

  @Test("AC 1.2: a part of a change that is missing lies inside too", arguments: [
    "INSERT INTO  ", "INSERT INTO t (  ) VALUES  ", "INSERT INTO t (a,  )  ", "INSERT INTO t  DEFAULT  ", "INSERT INTO t VALUES (1) ON CONFLICT (  ) DO  ", "INSERT INTO t VALUES (1) ON CONFLICT DO UPDATE SET  ",
    "INSERT INTO t VALUES (1) RETURNING  ", "INSERT INTO t VALUES (1) ON  ", "INSERT INTO t EXEC  ", "INSERT INTO t SET a =  ", "UPDATE  ", "UPDATE t  ", "UPDATE t SET  ", "UPDATE t SET a  ", "UPDATE t SET a =  , (b,  ) =  WHERE  ",
    "UPDATE t SET a = 1 FROM  ", "UPDATE t JOIN  SET a = 1", "UPDATE t SET a = 1 ORDER BY  LIMIT  ", "DELETE  ", "DELETE FROM  ", "DELETE a,  FROM  ", "DELETE FROM t USING  WHERE  ", "DELETE FROM t RETURNING a,  INTO  ",
    "MERGE  ", "MERGE INTO t USING  ON  ", "MERGE INTO t USING s ON 1 WHEN  ", "MERGE INTO t USING s ON 1 WHEN MATCHED AND  THEN  ", "MERGE INTO t USING s ON 1 WHEN MATCHED THEN UPDATE SET  ",
    "MERGE INTO t USING s ON 1 WHEN NOT MATCHED THEN INSERT (  ) VALUES (  )", "WITH a AS (  ) DELETE FROM  ", "WITH a AS (SELECT 1) UPDATE  ", "WITH a AS (SELECT 1) MERGE  ",
  ])
  func missingPartsOfChanges(source: String) {
    for dialect in [SqlDialect.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle] {
      #expect(Self.mistakes(source, dialect, atLeast: 0) == [])
      #expect(Self.mistakes(source + ";\n" + source, dialect, atLeast: 0) == [])
    }
  }

  @Test("AC 1.2: each statement of a script has its own place", arguments: [
    (SqlDialect.sqlServer, "USE a\nGO\nDECLARE @a int = 1\nIF @a = 1\nBEGIN TRY\nSELECT 1\nEND TRY\nGO 5\nCREATE PROC p AS SELECT 1; SELECT 2\nGO\nBEGIN TRAN t WITH MARK 'x'\nSAVE TRAN s\nROLLBACK TRAN s\nGOTO a\na:\nCOMMIT"),
    (.oracle, "SET ECHO OFF\nPROMPT x\nBEGIN\na;\nEND;\n/\nCREATE TYPE BODY t AS a; END;\n/\nDROP PACKAGE p;\nexit"),
    (.mysql, "/*!50001 CREATE */ /*!50001 VIEW a AS SELECT 1 */;\nDELIMITER //\nCREATE PROCEDURE p() BEGIN SELECT 1; END //\nDROP EVENT e//\nDELIMITER ;\nCOMMIT AND CHAIN"),
    (.postgresql, "\\c a\nCOPY a FROM stdin;\n1\n\\.\nSELECT 1 \\g\nBEGIN READ ONLY; ALTER TABLE a OWNER TO b; ALTER SEQUENCE a RESTART; ROLLBACK TO b; RELEASE c"),
    (.ansi, "x; ; BEGIN; COMMIT; START TRANSACTION; END; ROLLBACK"),
  ])
  func scripts(dialect: SqlDialect, source: String) {
    #expect(Self.mistakes(source, dialect, atLeast: 0) == [])
    let ranges = SqlParser(dialect: dialect).parse(source).statements.map(\.range)
    #expect(ranges.count > 3 && ranges.allSatisfy { $0.start < $0.end } && zip(ranges, ranges.dropFirst()).allSatisfy { $0.end <= $1.start })
  }

  @Test("AC 1.2: each part of a setting or a call lies inside of it", arguments: [
    (SqlDialect.mysql, "SET @a = 1, SESSION b = DEFAULT, NAMES utf8 COLLATE c"), (.postgresql, "SET a TO b, 'c', d.e"), (.postgresql, "SET a TO , b"), (.sqlServer, "SET a, b ON"),
    (.sqlServer, "SET @c = CURSOR FOR SELECT a FROM b"), (.sqlServer, "EXEC @a = b @c = 1, @d OUTPUT, DEFAULT WITH RECOMPILE"),
    (.sqlServer, "EXEC ('a' + @b, 1, c) AT d"), (.oracle, "CALL a(b => 1) INTO :c"), (.oracle, "EXEC :a := b(1) + 2"), (.mysql, "EXECUTE a USING @b, @c"),
    (.postgresql, "EXPLAIN (ANALYZE, COSTS off) SELECT a, b FROM c"), (.oracle, "EXPLAIN PLAN SET STATEMENT_ID = 'a' FOR SELECT b FROM c"),
    (.sqlite, "VACUUM a INTO 'b' || c"), (.sqlite, "PRAGMA a = DELETE"), (.sqlite, "PRAGMA a.b('c')"),
  ])
  func settings(dialect: SqlDialect, source: String) {
    #expect(Self.mistakes(source, dialect, atLeast: 2) == [])
  }

  @Test("A statement goes up to the last word of it", arguments: [
    "GRANT SELECT, UPDATE (a) ON TABLE b, c TO d, 'e'@'f' WITH GRANT OPTION", "REVOKE GRANT OPTION FOR SELECT ON ALL TABLES IN SCHEMA a FROM b CASCADE",
    "DENY a ON OBJECT::b.c TO d CASCADE", "SHOW FULL COLUMNS FROM a WHERE b = 1", "SHOW CREATE TABLE a.b", "SHOW a", "DESCRIBE a.b c", "EXPLAIN a", "VACUUM (FULL, ANALYZE) a, b (c, d)", "USE a",
    "SET TRANSACTION ISOLATION LEVEL READ COMMITTED,\n  READ ONLY", "SET LINESIZE 200 PAGESIZE 100", "EXECUTE AS USER = 'a'", "EXEC a 1, 2 WITH RESULT SETS ((b int), (c int))",
    "CREATE VIEW a AS SELECT 1 WITH CHECK OPTION",
  ])
  func utilities(source: String) {
    for text in [source + " ; SELECT 1", source + " -- x\nSELECT 1"] {
      let result = SqlParser().parse(text)
      #expect(result.statements.map { String($0.range.substring(from: text)) } == [source, "SELECT 1"] && result.diagnostics.isEmpty)
    }
  }

  @Test("AC 1.2: each part of a definition lies inside of it", arguments: definitionSources)
  func definitions(dialect: SqlDialect, source: String) {
    #expect(SqlParser(dialect: dialect).parse(source).diagnostics.errors.map(\.message) == [])
    #expect(Self.mistakes(source, dialect, atLeast: 2) == [])
  }

  @Test("AC 1.2: the parts lie inside too where the rest of a definition is missing", arguments: definitionSources)
  func missingPartsOfDefinitions(dialect: SqlDialect, source: String) {
    for token in SqlParser(dialect: dialect).tokenize(source) {
      let start = String(source.prefix(token.range.start.offset))
      for dialect in [dialect, .ansi] {
        #expect(Self.mistakes(start, dialect, atLeast: 0) == [])
        #expect(Self.mistakes(start + ";\n" + source, dialect, atLeast: 0) == [])
      }
    }
  }

  @Test("AC 1.2: a part that is missing lies inside too", arguments: [
    "SELECT a +  FROM t", "SELECT  FROM t", "SELECT a,  FROM t", "SELECT a FROM  WHERE b", "SELECT f(a,  ) + 1", "SELECT (a,  ), (  )", "SELECT a::  , b[  ]",
    "SELECT a IN (1,  ) AND  ", "SELECT a BETWEEN  AND  ", "SELECT a LIKE  ESCAPE  ", "SELECT a COLLATE  ", "SELECT CASE  WHEN  THEN  ELSE  END", "SELECT CAST(  AS  )",
    "SELECT SUM(a) OVER (ORDER BY  ROWS  )", "SELECT f(a ORDER BY  )", "SELECT f(a) FILTER (WHERE  )", "SELECT f(a AS  )", "SELECT (a).  ", "SELECT INTERVAL '1' + ",
    "SELECT a FROM t JOIN  ON  ", "SELECT a FROM t,  , (  ) JOIN  ", "SELECT a FROM f(  ) b(  ), LATERAL  (  )", "SELECT a FROM (t JOIN  ) JOIN  ON  ON  ",
    "SELECT TOP 5  INTO  FROM a START WITH  CONNECT BY  ", "SELECT a FETCH FIRST  ROWS  ", "(  )", "(SELECT a) LIMIT  ,  ", "WITH a AS (  ) (  ) UNION  ", "SELECT a FROM t ORDER BY  , b LIMIT  ", "SELECT a FROM t ORDER BY  DESC, b  ", "SELECT a UNION  ", "WITH  AS (  ) SELECT  ", "UPDATE t SET a =  WHERE  ",
    "SELECT a FOR  ", "SELECT a FOR UPDATE OF  ", "SELECT a FOR UPDATE OF b,  NOWAIT", "SELECT a FOR UPDATE WAIT  ", "SELECT a FOR NO  ", "SELECT a FOR UPDATE NOWAIT SKIP  ", "(SELECT a FOR  ) FOR KEY  ",
    "SELECT a UNION ORDER BY b", "WITH a AS | (SELECT 1) SELECT 2", "WITH , b(c) AS (SELECT 1) SELECT 2", "SELECT (SELECT a UNION / b)",
    "UPDATE t SET  = 1", "UPDATE t SET a = 1, / 2", "INSERT INTO t VALUES (1,  ), (  )", "DELETE FROM t WHERE  ", "  ", "CREATE TABLE t (a INT DEFAULT  , b  )", "SELECT NEXT VALUE FOR  ", "a  ",
  ])
  func missingParts(source: String) {
    #expect(Self.mistakes(source, .postgresql, atLeast: 0) == [])
    #expect(Self.mistakes(source + ";\n" + source, .ansi, atLeast: 0) == [])
  }

  @Test("AC 1.2: each part of a statement lies inside of it", arguments: [
    ("ansi_select", SqlDialect.ansi), ("ddl_create_table", .ansi), ("error_recovery", .ansi), ("mysql_dialect", .mysql), ("oracle_dialect", .oracle),
    ("postgresql_dialect", .postgresql), ("sqlite_dialect", .sqlite), ("sqlserver_dialect", .sqlServer),
  ])
  func files(name: String, dialect: SqlDialect) throws {
    #expect(Self.mistakes(try FixtureLoader().loadFixture(name + ".sql"), dialect, atLeast: 8) == [])
  }
}

private let definitionSources: [(dialect: SqlDialect, source: String)] = [
  (.mysql, "CREATE TEMPORARY TABLE IF NOT EXISTS a (b decimal(10, 2) unsigned NOT NULL AUTO_INCREMENT COMMENT 'c', d int DEFAULT 1 + 2 REFERENCES e (f) ON DELETE SET NULL, g int AS (d * 2) STORED) ENGINE=InnoDB"),
  (.mysql, "CREATE TABLE a (b int, PRIMARY KEY (b), UNIQUE KEY c (b, d(5)), KEY ((lower(e))), CONSTRAINT f FOREIGN KEY (b) REFERENCES g (h) ON UPDATE CASCADE, CHECK (i > 1)) SELECT 1 AS b FROM j"),
  (.postgresql, "CREATE TABLE a (LIKE b INCLUDING ALL, c text[] COLLATE \"d\" DEFAULT 'e'::text, EXCLUDE USING gist (c WITH =)) INHERITS (f, g) WITH (h = 1)"),
  (.postgresql, "CREATE TEMP TABLE a ON COMMIT DROP AS (SELECT 1) UNION SELECT 2 WITH NO DATA"), (.postgresql, "CREATE TABLE a PARTITION OF b FOR VALUES IN (1)"),
  (.sqlServer, "CREATE TABLE a (b int IDENTITY(1, 1) CONSTRAINT c PRIMARY KEY CLUSTERED, d AS (b * 2) PERSISTED, INDEX e NONCLUSTERED (b DESC)) ON [f]"),
  (.mysql, "CREATE ALGORITHM = MERGE DEFINER = 'a'@'b' SQL SECURITY INVOKER VIEW c (d) AS SELECT 1 FROM e WITH CHECK OPTION"),
  (.postgresql, "CREATE MATERIALIZED VIEW IF NOT EXISTS a USING heap WITH (b = 1) AS WITH c AS (SELECT 1) SELECT 2 WITH NO DATA"),
  (.postgresql, "CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS a ON ONLY b USING btree (lower(c), d e_ops DESC NULLS LAST, (f || g)) INCLUDE (h) WITH (i = 1) WHERE j IS NOT NULL"),
  (.mysql, "CREATE FULLTEXT INDEX a ON b (c(10), d ASC) COMMENT 'e' ALGORITHM = INPLACE"), (.sqlServer, "CREATE CLUSTERED COLUMNSTORE INDEX a ON b WITH (c = d)"),
  (.postgresql, "CREATE DATABASE a WITH OWNER = b"), (.postgresql, "CREATE SCHEMA IF NOT EXISTS a AUTHORIZATION b"), (.oracle, "DROP TABLE a, b CASCADE CONSTRAINTS PURGE"),
  (.sqlServer, "DROP INDEX a ON b, c ON d WITH (ONLINE = OFF)"), (.postgresql, "DROP MATERIALIZED VIEW IF EXISTS a, b.c RESTRICT"), (.postgresql, "TRUNCATE TABLE ONLY a, b RESTART IDENTITY CASCADE"),
  (.mysql, "ALTER TABLE a ADD COLUMN b INT AFTER c, ADD INDEX d (e), CHANGE f g INT NOT NULL, DROP PRIMARY KEY, DROP FOREIGN KEY h, RENAME INDEX i TO j, ENGINE = k, RENAME TO l"),
  (.postgresql, "ALTER TABLE IF EXISTS ONLY a ALTER COLUMN b TYPE int USING b::int, ALTER c SET DEFAULT 1, ALTER d DROP NOT NULL, DROP COLUMN IF EXISTS e CASCADE, OWNER TO f"),
  (.sqlServer, "ALTER TABLE a WITH CHECK ADD CONSTRAINT b DEFAULT (1) FOR c, d int, FOREIGN KEY (d) REFERENCES e (f)"), (.sqlServer, "ALTER TABLE a DROP CONSTRAINT IF EXISTS b, c, COLUMN d, e"),
  (.oracle, "ALTER TABLE a ADD (b NUMBER(2, 0), CONSTRAINT c CHECK (b > 0)) MODIFY (d DEFAULT 1, e NOT NULL)"),
]
