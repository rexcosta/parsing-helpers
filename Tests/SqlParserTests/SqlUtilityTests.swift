import ParserCore
import SqlParser
import Testing

/// Rights, settings, calls, and the statements that ask the database about itself.
@Suite("SQL utility statements")
struct SqlUtilityTests {
  @Test("AC 2.1: GRANT, REVOKE and DENY", arguments: [
    (SqlDialect.mysql, "GRANT ALL PRIVILEGES ON *.* TO 'root'@'localhost' WITH GRANT OPTION", "GRANT ALL PRIVILEGES ON *.* TO root@localhost WITH GRANT OPTION"),
    (.mysql, "GRANT SELECT (a, b), INSERT ON shop.* TO 'x'@'%', y@localhost, 'z'", "GRANT SELECT (a, b), INSERT ON shop.* TO x@%, y@localhost, z"),
    (.mysql, "GRANT USAGE ON shop.users TO 'a'@'10.0.0.1' IDENTIFIED BY PASSWORD '*A' REQUIRE SSL WITH GRANT OPTION MAX_QUERIES_PER_HOUR 5",
      "GRANT USAGE ON shop.users TO a@10.0.0.1 WITH GRANT OPTION"),
    (.mysql, "GRANT EXECUTE ON PROCEDURE shop.p TO a; GRANT 'reader'@'%', writer TO 'x'@'%'; GRANT PROXY ON ''@'' TO 'root'@'localhost'",
      "GRANT EXECUTE ON PROCEDURE shop.p TO a; GRANT reader@%, WRITER TO x@%; GRANT PROXY ON @ TO root@localhost"),
    (.mysql, "REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'x'@'%', y; GRANT ALL ON * TO CURRENT_USER(), 'a.b'@c", "REVOKE ALL PRIVILEGES, GRANT OPTION FROM x@%, y; GRANT ALL ON * TO CURRENT_USER, a.b@c"),
    (.postgresql, "GRANT USAGE ON SCHEMA public, other TO app, \"My User\"", "GRANT USAGE ON SCHEMA public, other TO app, My User"),
    (.postgresql, "grant all on all tables in schema public to public", "GRANT ALL ON ALL TABLES IN SCHEMA public TO public"),
    (.postgresql, "GRANT EXECUTE ON FUNCTION public.f(a integer, text), g() TO GROUP app WITH GRANT OPTION GRANTED BY b",
      "GRANT EXECUTE ON FUNCTION public.f(a integer, text), g() TO app WITH GRANT OPTION"),
    (.postgresql, "GRANT SELECT ON TABLE a.b TO c; GRANT SELECT ON a, b TO c; GRANT ALL ON LARGE OBJECT 5, 6 TO c", "GRANT SELECT ON TABLE a.b TO c; GRANT SELECT ON a, b TO c; GRANT ALL ON LARGE OBJECT 5, 6 TO c"),
    (.postgresql, "REVOKE GRANT OPTION FOR SELECT, UPDATE (a) ON t FROM b, c CASCADE", "REVOKE GRANT OPTION FOR SELECT, UPDATE (a) ON t FROM b, c CASCADE"),
    (.postgresql, "GRANT a TO :b, \"c.d\" WITH ADMIN OPTION; REVOKE ADMIN OPTION FOR a FROM b RESTRICT", "GRANT A TO :b, c.d WITH GRANT OPTION; REVOKE GRANT OPTION FOR A FROM b"),
    (.sqlServer, "GRANT SELECT ON OBJECT::dbo.t TO \"x y\"; REVOKE ALTER ON SCHEMA::dbo TO x", "GRANT SELECT ON OBJECT dbo.t TO x y; REVOKE ALTER ON SCHEMA dbo FROM x"),
    (.sqlServer, "GRANT CREATE TABLE, VIEW ANY DATABASE TO x AS dbo\nDENY SELECT ON dbo.t (a, b) TO x, y CASCADE\nSELECT 1",
      "GRANT CREATE TABLE, VIEW ANY DATABASE TO x; DENY SELECT ON dbo.t(a, b) TO x, y CASCADE; SELECT 1"),
    (.oracle, "GRANT CREATE SESSION,\n  CREATE ANY TABLE,\n  ALTER SESSION TO hr IDENTIFIED BY x", "GRANT CREATE SESSION, CREATE ANY TABLE, ALTER SESSION TO hr"),
    (.oracle, "GRANT READ, WRITE ON DIRECTORY d TO hr WITH HIERARCHY OPTION; REVOKE ALL ON a FROM b CASCADE CONSTRAINTS",
      "GRANT READ, WRITE ON DIRECTORY d TO hr; REVOKE ALL ON a FROM b CASCADE"),
    (.mysql, "GRANT SELECT ON a, *.* TO b", "GRANT SELECT ON a, *.* TO b"),
    (.mysql, "REVOKE GRANT OPTION ON *.* FROM a", "REVOKE GRANT OPTION ON *.* FROM a"), (.postgresql, #"GRANT SELECT ON TABLE "a" TO b"#, "GRANT SELECT ON TABLE a TO b"),
    (.postgresql, "GRANT ADMIN OPTION FOR a TO b", "GRANT ADMIN OPTION FOR A TO b"), (.postgresql, "REVOKE GRANT OPTIN FOR a FROM b", "REVOKE GRANT OPTIN FOR A FROM b"),
  ])
  func rights(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 2.1: SET", arguments: [
    (SqlDialect.mysql, "SET @a = 1, @b := 2, SESSION c = 3, @@GLOBAL.x = ON, GLOBAL y = DEFAULT, PERSIST z = 'a'",
      "SET @a = 1, @b := 2, SESSION c = 3, @@GLOBAL.x = ON, GLOBAL y = DEFAULT, PERSIST z = 'a'"),
    (.mysql, "SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_AUTO_VALUE_ON_ZERO'", "SET @OLD_SQL_MODE = :@SQL_MODE, SQL_MODE = 'NO_AUTO_VALUE_ON_ZERO'"),
    (.mysql, "SET NAMES utf8mb4, time_zone = '+00:00'; SET CHARACTER SET utf8", "SET NAMES = utf8mb4, time_zone = '+00:00'; SET CHARACTER SET = utf8"),
    (.mysql, "SET @a = 1, NAMES utf8mb4, b = 2", "SET @a = 1, NAMES = utf8mb4, b = 2"), (.postgresql, "SET search_path TO a, names; SET a = 1, -2", "SET search_path = ROW(a, names); SET a = ROW(1, {- 2})"),
    (.mysql, "SET GLOBAL TRANSACTION ISOLATION LEVEL SERIALIZABLE; SET PASSWORD FOR 'a'@'b' = 'c'", "SET GLOBAL TRANSACTION = ISOLATION LEVEL SERIALIZABLE; SET PASSWORD = FOR 'a'@'b' = 'c'"),
    (.postgresql, "SET search_path TO a, \"B c\", public; SET DateStyle = ISO, MDY", "SET search_path = ROW(a, B c, public); SET DateStyle = ROW(ISO, MDY)"),
    (.postgresql, "SET LOCAL lock_timeout = '5s'; SET session = 1; SET LOCAL ROLE a; SET ROLE ALL; SET a TO DEFAULT", "SET LOCAL lock_timeout = '5s'; SET session = 1; SET LOCAL ROLE = a; SET ROLE = ALL; SET a = DEFAULT"),
    (.postgresql, "SET TIME ZONE 'UTC'; SET TIME ZONE LOCAL; SET SESSION AUTHORIZATION DEFAULT", "SET TIME ZONE = 'UTC'; SET TIME ZONE = LOCAL; SET SESSION AUTHORIZATION = DEFAULT"),
    (.postgresql, "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ,\n  READ ONLY; SET CONSTRAINTS ALL DEFERRED; SET SESSION CHARACTERISTICS AS TRANSACTION READ ONLY",
      "SET TRANSACTION = ISOLATION LEVEL REPEATABLE READ, READ ONLY; SET CONSTRAINTS = ALL DEFERRED; SET SESSION CHARACTERISTICS = AS TRANSACTION READ ONLY"),
    (.sqlServer, "SET IDENTITY_INSERT dbo.Users ON\nSET NOCOUNT ON SELECT 1", "SET IDENTITY_INSERT = dbo.Users ON; SET NOCOUNT = ON; SELECT 1"),
    (.sqlServer, "SET ANSI_NULLS, QUOTED_IDENTIFIER ON\nSET STATISTICS IO, TIME ON\nSET DATEFORMAT ymd SET LOCK_TIMEOUT -1",
      "SET ANSI_NULLS = ON, QUOTED_IDENTIFIER = ON; SET STATISTICS = IO, TIME ON; SET DATEFORMAT = ymd; SET LOCK_TIMEOUT = {- 1}"),
    (.sqlServer, "SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED\nBEGIN TRAN", "SET TRANSACTION = ISOLATION LEVEL READ UNCOMMITTED; BEGIN"),
    (.sqlServer, "SET @c = CURSOR FAST_FORWARD FOR\nSELECT a\nFROM b\nOPEN @c", "SET @c = CURSOR FAST_FORWARD FOR SELECT a FROM b; RAW(OPEN @c)"),
    (.oracle, "SET LINESIZE 200 PAGESIZE 100\nSET SERVEROUTPUT ON SIZE UNLIMITED\nDECLARE\na NUMBER;\nBEGIN\nNULL;\nEND;\n/",
      "SET LINESIZE = 200 PAGESIZE 100; SET SERVEROUTPUT = ON SIZE UNLIMITED; RAW(DECLARE a NUMBER ; BEGIN NULL ; END ;)"),
    (.oracle, "SET TRANSACTION READ ONLY NAME 'x'; SET ROLE a", "SET TRANSACTION = READ ONLY NAME 'x'; SET ROLE = a"),
    (.oracle, "SET DEFINE OFF\nCOMMENT ON TABLE a IS 'b'", "SET DEFINE = OFF; RAW(COMMENT ON TABLE a IS 'b')"),
    (.oracle, "SET DEFINE OFF\nfoo bar\nSELECT 1", "SET DEFINE = OFF; ERROR(foo bar); SELECT 1 !! 2:1 Unexpected 'foo'"),
    (.mysql, "SET a = 1 b; SET c = 1,; SET d 5 +", "SET a = 1; ERROR(b); SET c = ROW(1, ); SET d = 5 + !! 1:11 Unexpected 'b'; 1:24 Expected an expression before ';'"),
    (.mysql, "SET @a 1; SELECT 2", "SET @a = 1; SELECT 2 !! 1:8 Expected '=' before '1'"), (.sqlServer, "SET @a.modify('b')", "SET @a.modify = ('b')"),
    (.mysql, "SET time = 1; SET a = on b", "SET time = 1; SET a = on; ERROR(b) !! 1:26 Unexpected 'b'"), (.postgresql, "SET session TO 1; SET a = false", "SET session = 1; SET a = FALSE"),
    (.ansi, "SET a = cursor + 1", "SET a = {cursor + 1}"), (.ansi, "SET a\nSELECT 1", "SET a = ; SELECT 1 !! 2:1 Expected an expression before 'SELECT'"),
  ])
  func settings(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 3.1: only SQL Server has several settings with one value", arguments: [SqlDialect.mysql, .postgresql, .sqlite, .oracle])
  func missingValues(dialect: SqlDialect) {
    #expect(read("SET a, b = 1", dialect) == "SET a = , b = 1 !! 1:6 Expected an expression before ','")
    #expect(read("SET a = cursor b", dialect) == "SET a = cursor; ERROR(b) !! 1:16 Unexpected 'b'")
    #expect(read("SET a, b", dialect) == "SET a = ; ERROR(, b) !! 1:6 Expected an expression before ','")
  }

  @Test("AC 2.1: a line of SQL*Plus ends at the end of the line (Oracle)")
  func plusLines() {
    #expect(read("SET AUTOTRACE ON EXPLAIN\nSHOW ERRORS\nDESC a.b\nEXEC p\nEXEC a.b(c => 1);\nEXEC :x := 5\nCOMMENT ON TABLE a IS 'b'", .oracle)
      == "SET AUTOTRACE = ON EXPLAIN; SHOW ERRORS; DESCRIBE a.b; CALL p(); CALL a.b({c => 1}); SET :x := 5; RAW(COMMENT ON TABLE a IS 'b')")
    #expect(read("EXEC p\nLOCK TABLE a IN SHARE MODE", .oracle) == "CALL p(); RAW(LOCK TABLE a IN SHARE MODE)")
    #expect(read("SELECT a\nLOCK TABLE b", .oracle) == "SELECT a AS LOCK; ERROR(TABLE b) !! 2:6 Unexpected 'TABLE'") // A `;` is missing.
  }

  @Test("AC 2.1: SHOW", arguments: [
    (SqlDialect.mysql, "SHOW TABLES LIKE 'a%'; show full columns from a where Field = 'x'", "SHOW TABLES [LIKE 'a%']; SHOW FULL COLUMNS [from a where Field = 'x']"),
    (.mysql, "SHOW CREATE TABLE a.b; SHOW CREATE VIEW c", "SHOW CREATE TABLE [a.b]; SHOW CREATE VIEW [c]"),
    (.mysql, "SHOW OPEN TABLES IN a; SHOW GRANTS FOR 'a'@'b'; SHOW ENGINE INNODB STATUS; SHOW WARNINGS LIMIT 5, 10", "SHOW OPEN TABLES [IN a]; SHOW GRANTS [FOR 'a'@'b']; SHOW ENGINE INNODB STATUS; SHOW WARNINGS [LIMIT 5, 10]"),
    (.mysql, "SHOW GLOBAL VARIABLES\nWHERE Variable_name IN ('a', 'b')\nSHOW TABLES", "SHOW GLOBAL VARIABLES [WHERE Variable_name IN ('a', 'b')]; SHOW TABLES"),
    (.postgresql, "SHOW search_path; SHOW app.user_id; SHOW ALL; SHOW TRANSACTION ISOLATION LEVEL", "SHOW SEARCH_PATH; SHOW APP.USER_ID; SHOW ALL; SHOW TRANSACTION ISOLATION LEVEL"),
    (.oracle, "SHOW ERRORS\nSELECT * FROM a;\nSHOW ERRORS PROCEDURE a.b\nCOMMENT ON TABLE a IS 'b'", "SHOW ERRORS; SELECT * FROM a; SHOW ERRORS PROCEDURE A.B; RAW(COMMENT ON TABLE a IS 'b')"),
    (.mysql, "SHOW; SHOW 5", "ERROR(SHOW); ERROR(SHOW 5) !! 1:5 Expected a name before ';'; 1:12 Expected a name before '5'"),
    (.mysql, "SHOW CREATE; SELECT 1", "SHOW CREATE; SELECT 1"),
  ])
  func shows(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 2.1: EXPLAIN and DESCRIBE", arguments: [
    (SqlDialect.mysql, "EXPLAIN FORMAT=JSON SELECT 1; EXPLAIN ANALYZE FORMAT=TREE SELECT 1; EXPLAIN EXTENDED SELECT 1", "EXPLAIN [FORMAT=JSON] SELECT 1; EXPLAIN ANALYZE [FORMAT=TREE] SELECT 1; EXPLAIN [EXTENDED] SELECT 1"),
    (.mysql, "DESCRIBE SELECT 1; DESC FORMAT=JSON DELETE FROM a; EXPLAIN t; EXPLAIN a.t b; DESC t a; DESC t 'a%'", "EXPLAIN SELECT 1; EXPLAIN [FORMAT=JSON] DELETE FROM a; DESCRIBE t; DESCRIBE a.t b; DESCRIBE t a; DESCRIBE t a%"),
    (.postgresql, "EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT 1; EXPLAIN (ANALYZE off, COSTS false) DELETE FROM a", "EXPLAIN ANALYZE [BUFFERS, FORMAT JSON] SELECT 1; EXPLAIN [COSTS FALSE] DELETE FROM a"),
    (.postgresql, "EXPLAIN ANALYZE VERBOSE SELECT 1; EXPLAIN (SELECT 1); EXPLAIN (VERBOSE) (SELECT 1) UNION SELECT 2", "EXPLAIN ANALYZE [VERBOSE] SELECT 1; EXPLAIN (SELECT 1); EXPLAIN [VERBOSE] (SELECT 1) UNION SELECT 2"),
    (.postgresql, "EXPLAIN EXECUTE p(1); EXPLAIN CREATE TABLE a AS SELECT 1; EXPLAIN VALUES (1)", "EXPLAIN CALL p(1); EXPLAIN CREATE TABLE a AS SELECT 1; EXPLAIN VALUES (1)"),
    (.sqlite, "EXPLAIN QUERY PLAN SELECT 1; EXPLAIN SELECT 1", "EXPLAIN [QUERY PLAN] SELECT 1; EXPLAIN SELECT 1"),
    (.oracle, "EXPLAIN PLAN FOR SELECT 1 FROM dual; EXPLAIN PLAN SET STATEMENT_ID = 'a b' INTO c FOR SELECT 1 FROM dual",
      "EXPLAIN [PLAN] SELECT 1 FROM dual; EXPLAIN [PLAN SET STATEMENT_ID = 'a b' INTO C] SELECT 1 FROM dual"),
    (.sqlite, "EXPLAIN; EXPLAIN (VERBOSE); EXPLAIN SELEC 1", "ERROR(EXPLAIN); ERROR(EXPLAIN ( VERBOSE )); ERROR(EXPLAIN SELEC 1)"
      + " !! 1:8 Expected a statement before ';'; 1:27 Expected a statement before ';'; 1:37 Expected a statement before 'SELEC'"),
    (.oracle, "EXPLAIN PLAN SET STATEMENT_ID = 'a'", "ERROR(EXPLAIN PLAN SET STATEMENT_ID = 'a') !! 1:36 Expected 'FOR'"), (.mysql, "EXPLAIN COMMIT", "EXPLAIN COMMIT"),
  ])
  func explanations(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 2.1: only MySQL has EXPLAIN for a table")
  func explainTable() {
    #expect(read("EXPLAIN t", .postgresql) == "ERROR(EXPLAIN t) !! 1:9 Expected a statement before 't'")
    #expect(read("EXPLAIN QUERY PLAN", .sqlite) == "ERROR(EXPLAIN QUERY PLAN) !! 1:19 Expected a statement")
    #expect(read("EXPLAIN 5", .mysql) == "ERROR(EXPLAIN 5) !! 1:9 Expected a statement before '5'")
    #expect(read("DESCRIBE a b", .oracle) == "DESCRIBE a; ERROR(b) !! 1:12 Unexpected 'b'")
    #expect(read("DESC SELECT 1", .oracle) == "ERROR(DESC); SELECT 1 !! 1:6 Expected a table name before 'SELECT'")
  }

  @Test("AC 2.1: VACUUM and PRAGMA", arguments: [
    (SqlDialect.postgresql, "VACUUM; VACUUM FULL ANALYZE a; VACUUM (VERBOSE, ANALYZE) a, b.c (d, e); VACUUM FREEZE VERBOSE", "VACUUM; VACUUM [FULL, ANALYZE] a; VACUUM [VERBOSE, ANALYZE] a, b.c; VACUUM [FREEZE, VERBOSE]"),
    (.sqlite, "VACUUM main; VACUUM INTO 'x'; VACUUM main INTO 'a' || b", "VACUUM main; VACUUM INTO 'x'; VACUUM main INTO {'a' || b}"),
    (.sqlite, "PRAGMA journal_mode = DELETE; PRAGMA journal_mode(delete); PRAGMA a = -5", "PRAGMA journal_mode = DELETE; PRAGMA journal_mode = delete; PRAGMA a = {- 5}"),
    (.sqlite, "PRAGMA journal_mode =\n  DELETE; SELECT 1", "PRAGMA journal_mode = DELETE; SELECT 1"),
    (.sqlite, "PRAGMA a = DELETE FROM b", "PRAGMA a = ; DELETE FROM b !! 1:12 Expected an expression before 'DELETE'"),
    (.postgresql, "VACUUM () a; VACUUM (FULL", "VACUUM a; VACUUM [FULL] !! 1:26 Expected ')'"),
  ])
  func upkeep(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 2.1: CALL, EXEC and EXECUTE", arguments: [
    (SqlDialect.sqlServer, "EXEC @rc = dbo.p @a, @b = 2, @c OUTPUT, @d = @e OUT\nSELECT 1", "CALL dbo.p(:a, {:b = 2}, {OUTPUT :c}, {OUTPUT {:d = :e}}) INTO :rc; SELECT 1"),
    (.sqlServer, "EXEC p\n  @a = 1,\n  @b = DEFAULT\nEXEC @q 1", "CALL p({:a = 1}, {:b = DEFAULT}); CALL @q(1)"),
    (.sqlServer, "EXEC ('SELECT ' + @a)\nEXEC(N'x') AT srv\nINSERT INTO a EXEC ('y')", "EXECUTE IMMEDIATE {'SELECT ' + :a}; EXECUTE IMMEDIATE 'x'; INSERT INTO a EXECUTE IMMEDIATE 'y'"),
    (.sqlServer, "EXEC p WITH RECOMPILE\nEXEC p 1 WITH RESULT SETS ((a int NOT NULL))\nEXEC p\nWITH a AS (SELECT 1) SELECT 2", "CALL p(); CALL p(1); CALL p(); WITH a AS (SELECT 1) SELECT 2"),
    (.sqlServer, "EXEC p 1 WITH RECOMPILE, RESULT SETS NONE\nEXEC p WITH RESULT SETS UNDEFINED", "CALL p(1); CALL p()"),
    (.sqlServer, "EXECUTE AS USER = 'a'\nREVERT\nEXEC AS CALLER; SELECT 1", "RAW(EXECUTE AS USER = 'a'); RAW(REVERT); RAW(EXEC AS CALLER); SELECT 1"),
    (.mysql, "EXECUTE s USING @a, @b; EXECUTE s; CALL p(@a, 1); CALL q", "CALL s(:a, :b); CALL s(); CALL p(:a, 1); CALL q()"),
    (.mysql, "EXECUTE IMMEDIATE 'x' USING 1", "EXECUTE IMMEDIATE 'x' USING 1"),
    (.postgresql, "EXECUTE p (1, 'a'); EXECUTE p", "CALL p(1, 'a'); CALL p()"),
    (.oracle, "CALL f(1) INTO :x; EXEC :rc := a.f(2)", "CALL f(1) INTO :x; SET :rc := A.F(2)"),
    (.oracle, "EXECUTE IMMEDIATE 'x' || a INTO b, c USING d, 2; EXECUTE IMMEDIATE a INTO b; EXECUTE IMMEDIATE a",
      "EXECUTE IMMEDIATE {'x' || a} INTO b, c USING d, 2; EXECUTE IMMEDIATE a INTO b; EXECUTE IMMEDIATE a"),
    (.sqlServer, "EXEC ('a ?', 1) AT b", "EXECUTE IMMEDIATE 'a ?' USING 1"),
    (.sqlServer, "sp_rename 'a.b', 'c'\nGO\nsys.sp_addrolemember @rolename = N'a', @membername = b\nSELECT 1\nGO\nmaster..XP_MSVER\nGO 2\nsp_who2",
      "CALL sp_rename('a.b', 'c'); CALL sys.sp_addrolemember({:rolename = 'a'}, {:membername = b}); SELECT 1; CALL master..XP_MSVER(); CALL sp_who2()"),
  ])
  func calls(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 3.1: calls with mistakes", arguments: [
    (SqlDialect.sqlServer, "EXEC p WITH", "CALL p() !! 1:12 Expected an option"), (.ansi, "EXEC p WITH; SELECT 1", "CALL p(); SELECT 1 !! 1:12 Expected an option before ';'"),
    (.mysql, "EXECUTE ('a')", "ERROR(EXECUTE ( 'a' )) !! 1:9 Expected a name before '('"), (.postgresql, "EXECUTE AS a", "ERROR(EXECUTE AS a) !! 1:9 Expected a name before 'AS'"),
    (.postgresql, "EXEC :a := 1", "CALL :a(); ERROR(:= 1) !! 1:9 Unexpected ':='"), (.mysql, "EXECUTE @a = p", "CALL @a(); ERROR(= p) !! 1:12 Unexpected '='"),
    (.postgresql, "EXECUTE a USING b", "CALL a(); ERROR(USING b) !! 1:11 Unexpected 'USING'"), (.postgresql, "EXECUTE a 2", "CALL a(); ERROR(2) !! 1:11 Unexpected '2'"),
    (.ansi, "EXEC p\nLOCK TABLE t IN EXCLUSIVE MODE", "CALL p(); RAW(LOCK TABLE t IN EXCLUSIVE MODE)"),
    (.sqlServer, "SELECT 1;\nsp_help", "SELECT 1; ERROR(sp_help) !! 2:1 Unexpected 'sp_help'"), (.mysql, "sp_help", "ERROR(sp_help) !! 1:1 Unexpected 'sp_help'"),
    (.sqlServer, "dbo.p 1", "ERROR(dbo . p 1) !! 1:1 Unexpected 'dbo'"),
    (.sqlServer, "a.\nGO\n.sp_help", "ERROR(a .); ERROR(. sp_help) !! 1:1 Unexpected 'a'; 3:1 Expected a name before '.'"),
  ])
  func mistakesInCalls(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 3.1: rights with mistakes", arguments: [
    ("GRANT ON a TO b", "1:7 Expected a privilege before 'ON'"), ("GRANT SELECT, ON a TO b", "1:15 Expected a privilege before 'ON'"),
    ("GRANT SELECT ON TO b", "1:17 Expected a name before 'TO'"), ("GRANT SELECT ON a", "1:18 Expected 'TO'"), ("GRANT SELECT ON a TO", "1:21 Expected a name"),
    ("GRANT SELECT ON a TO b c", "1:24 Unexpected 'c'"), ("GRANT SELECT ON a FROM b", "1:19 Expected 'TO' before 'FROM'"), ("REVOKE SELECT ON a b", "1:21 Expected 'FROM'"),
    ("GRANT SELECT ON a TO b,", "1:24 Expected a name"), ("GRANT SELECT\nSELECT 1", "2:1 Expected 'TO' before 'SELECT'"), ("GRANT SELECT ON SCHEMA::", "1:25 Expected a name"),
    ("GRANT TRIGGER UPDATE ON a TO b", "1:15 Expected ',' before 'UPDATE'"), ("GRANT SELECT a TO b", "1:14 Expected 'ON' before 'a'"),
    ("REVOKE UPDATE (a) TABLE b FROM c", "1:19 Expected 'ON' before 'TABLE'"), ("GRANT CREATE\nSELECT 1", "2:1 Expected 'TO' before 'SELECT'"),
    ("GRANT a TO b WITH (c; SELECT 1", "1:21 Expected ')' before ';'"), ("GRANT a TO b :c", "1:14 Unexpected ':c'"), (#"GRANT SELECT ON "a" b TO c"#, "1:21 Expected 'TO' before 'b'"),
  ])
  func mistakesInRights(source: String, mistake: String) {
    #expect(mistakes(source) == [mistake])
  }

  @Test("AC 3.1: a missing word or comma in the rights to a table")
  func missingWordsInRights() {
    #expect(read("GRANT SELECT INSERT ON a TO b") == "GRANT SELECT, INSERT ON a TO b !! 1:14 Expected ',' before 'INSERT'")
    #expect(read("GRANT SELECT TABLE a, b TO c") == "GRANT SELECT ON TABLE a, b TO c !! 1:14 Expected 'ON' before 'TABLE'")
    #expect(read("GRANT SELECT ANY TABLE, DELETE HISTORY, CREATE VIEW TO b") == "GRANT SELECT ANY TABLE, DELETE HISTORY, CREATE VIEW TO b")
  }
}
