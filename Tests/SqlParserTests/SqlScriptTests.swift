import ParserCore
import SqlParser
import Testing

/// Whole scripts: what stands between the statements, the bodies of programs, and the statements that have no node.
@Suite("SQL scripts")
struct SqlScriptTests {
  // MARK: - Between the statements

  @Test("AC 2.5: a separator in a line of its own ends a batch", arguments: [
    (SqlDialect.sqlServer, "SELECT 1\nGO\nSELECT 2\n go 5 -- times\nSELECT 3\nGO", "SELECT 1; SELECT 2; SELECT 3"),
    (.ansi, "USE a\r\nGO\r\nGO\r\nSELECT 1;\r\ngo;\r\nSELECT 2", "USE a; SELECT 1; EMPTY; SELECT 2"),
    (.sqlServer, "SELECT go, 1 AS go\nFROM go go WHERE go = 1", "SELECT go, 1 AS go FROM go AS go WHERE {go = 1}"), // a name
    (.mysql, "SELECT a\nGO\n", "SELECT a AS GO"),
    (.sqlServer, "SELECT a FROM (SELECT 1\nGO\nx y\nGO\nSELECT 2)", "SELECT a FROM (SELECT 1); ERROR(x y); SELECT 2; ERROR())"
      + " !! 2:1 Expected ')' before 'GO'; 3:1 Unexpected 'x'; 5:9 Unexpected ')'"), // Each batch has its own mistakes.
    (.oracle, "SELECT 1 FROM a\n/\nDROP TABLE b;\n /\t\nSELECT 4 / 2 FROM c", "SELECT 1 FROM a; DROP TABLE b; SELECT {4 / 2} FROM c"),
    (.ansi, "DROP TABLE a;\n/\nSELECT 1\n/\nSELECT 8\n/\n2\n/", "DROP TABLE a; SELECT 1; SELECT {8 / 2}"), // or a division
    (.postgresql, "SELECT 8\n/\nSELECT 2", "SELECT {8 / }; SELECT 2 !! 3:1 Expected an expression before 'SELECT'"),
    (.sqlServer, "SELECT\ngb\nFROM t", "SELECT gb FROM t"), (.oracle, "SELECT a /\n  b FROM t", "SELECT {a / b} FROM t"), (.oracle, "SELECT a\n  / b FROM t", "SELECT {a / b} FROM t"),
    (.oracle, "SELECT a\n/ -b FROM t", "SELECT {a / {- b}} FROM t"), (.oracle, "SELECT 1 FROM t\n/\na", "SELECT 1 FROM t; ERROR(a) !! 3:1 Unexpected 'a'"),
    (.oracle, "DROP TABLE a\n/ /* run */ /**/ -- it\nSELECT (2\n/ /* by */ 3) FROM t\n/ /*\n*/", "DROP TABLE a; SELECT ({2 / 3}) FROM t"),
    (.oracle, "SELECT 1 FROM t\n/ /*/ 2 */\nSELECT 3 FROM t", "SELECT 1 FROM t; SELECT 3 FROM t"), (.ansi, "SELECT 1;\n/\na", "SELECT 1; ERROR(a) !! 3:1 Unexpected 'a'"),
    (.ansi, "SELECT interval - 1\nGO\nPRINT year", "SELECT {interval - 1}; RAW(PRINT year)"),
  ])
  func separators(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.5: the statements of each batch")
  func batches() {
    let batches = SqlParser(dialect: .sqlServer).parse("USE a\nGO\nGO\nSELECT 1; SELECT 2\nGO 3\n;\nGO").batches
    #expect(batches.map { $0.statements.map(SqlText.statement) } == [["USE a"], ["SELECT 1", "SELECT 2"], ["EMPTY"]])
    #expect(batches.map { [$0.range.start.offset, $0.range.end.offset] } == [[0, 5], [12, 30], [36, 37]])
    #expect(SqlParser().parse("SELECT 1; SELECT 2").batches.map(\.statements.count) == [2])
    #expect(SqlParser().parse("-- nothing\nGO").batches.isEmpty)
  }

  @Test("AC 2.5: DELIMITER changes what ends a statement (MySQL)", arguments: [
    ("DELIMITER ;;\nCREATE TRIGGER t BEFORE INSERT ON a FOR EACH ROW BEGIN SET NEW.x = 1; SET @b = 2; END ;;\nDELIMITER ;\nSELECT 1; SELECT 2",
      "CREATE TRIGGER t RAW(BEFORE INSERT ON a FOR EACH ROW BEGIN SET NEW . x = 1 ; SET @b = 2 ; END); SELECT 1; SELECT 2"),
    ("delimiter $$\nCREATE PROCEDURE p()\nSELECT a$$\nDROP TABLE b$$\nSELECT 1; SELECT 2$$\nSELECT @c$$\nDELIMITER ;\nDROP TABLE d;",
      "CREATE PROCEDURE p RAW(( ) SELECT a); DROP TABLE b; SELECT 1; SELECT 2; SELECT :c; DROP TABLE d"),
    ("DELIMITER //\nCREATE PROCEDURE p() IF a THEN SELECT 4 / 2; END IF//\nSELECT 4 / 2//", "CREATE PROCEDURE p RAW(( ) IF a THEN SELECT 4 / 2 ; END IF); SELECT {4 / 2}"),
    // A trigger that stands before the line does not go up to the `//` behind it.
    ("CREATE TRIGGER t BEFORE INSERT ON a FOR EACH ROW SET NEW.x = 1;\nDROP TABLE b;\nDELIMITER //\nDROP TABLE c//",
      "CREATE TRIGGER t RAW(BEFORE INSERT ON a FOR EACH ROW SET NEW . x = 1); DROP TABLE b; DROP TABLE c"),
    ("SELECT delimiter FROM delimiter", "SELECT delimiter FROM delimiter"), ("source a.sql\nSELECT b FROM a.sql; SELECT 2", "SELECT b FROM a.sql; SELECT 2"),
  ])
  func delimiters(source: String, tree: String) {
    #expect(read(source, .mysql) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 2.5: a line for the program that runs the script is no statement", arguments: [
    (SqlDialect.postgresql, "\\connect shop\nSELECT 1;\n\\echo it's done; SELECT 2\n \\i a.sql\nSELECT 3", "SELECT 1; SELECT 3"),
    (.postgresql, "SELECT 1 AS a \\gset x_\nSELECT 'b'\\gexec\nSELECT 3; \\connect a; b\nSELECT 4;\\g", "SELECT 1 AS a; SELECT 'b'; SELECT 3; SELECT 4"),
    (.postgresql, "SET a TO b\n\\g\nREINDEX TABLE c", "SET a = b; RAW(REINDEX TABLE c)"),
    (.oracle, "SET DEFINE OFF\nPROMPT It's a table\nDROP TABLE a;\nREM done\nSpool off\n@@other.sql\nWHENEVER SQLERROR EXIT 1\nexit", "SET DEFINE = OFF; DROP TABLE a"),
    (.oracle, "SELECT rem,\nprompt,\nspool FROM a", "SELECT rem, prompt, spool FROM a"), // names
    (.oracle, "@a.sql\nexit;\n/ -- again\nSELECT 1", "SELECT 1"), (.ansi, "@a.sql\n@@b/C.SQL x\n@c\nSELECT 1", "ERROR(@c); SELECT 1 !! 3:1 Unexpected '@c'"),
    (.oracle, "CREATE TYPE a AS OBJECT (b INT)\n/\nPROMPT it's\nCREATE TYPE c AS TABLE OF a;\nPROMPT it's", "RAW(CREATE TYPE a AS OBJECT ( b INT )); RAW(CREATE TYPE c AS TABLE OF a)"),
    (.ansi, "CREATE TYPE a AS OBJECT (b INT)\n/\nPROMPT it's\nCREATE TYPE c AS ENUM ('d');\nPROMPT it's", "RAW(CREATE TYPE a AS OBJECT ( b INT )); RAW(CREATE TYPE c AS ENUM ( 'd' ))"),
    (.oracle, "CREATE TYPE BODY a AS\nexit;\nEND;\n/\nexit;", "RAW(CREATE TYPE BODY a AS exit ; END ;)"),
    (.oracle, "BEGIN\nexit;\nEND;\n/\nexit;", "RAW(BEGIN exit ; END ;)"), (.ansi, "SET a = 1\nprompt b", "SET a = 1; ERROR(prompt b) !! 2:1 Unexpected 'prompt'"),
    (.mysql, "source a.sql\nSELECT 1\\G\nSELECT source FROM a \\g -- b\nSOURCE", "SELECT 1; SELECT source FROM a; ERROR(SOURCE) !! 4:1 Unexpected 'SOURCE'"),
    (.sqlite, ".mode csv\n.import 'a b.csv' a\nSELECT 1;\n.quit", "SELECT 1"), (.sqlite, "SELECT a\n.b FROM c;\n.5", "SELECT a.b FROM c; ERROR(.5) !! 3:1 Unexpected '.5'"),
    (.sqlServer, ":setvar name \"x\"\n:On Error exit\nSELECT 1", "SELECT 1"), (.sqlServer, ":r\n:setvars a", "ERROR(:r :setvars a) !! 1:1 Unexpected ':r'"),
    (.ansi, "\\connect a\n.mode csv\n:setvar b c\nprompt d\nSELECT 1", "SELECT 1"),
    (.mysql, "PROMPT a; SELECT 1", "ERROR(PROMPT a); SELECT 1 !! 1:1 Unexpected 'PROMPT'"),
    (.oracle, "CREATE PROCEDURE p AS BEGIN\na;\nexit;\nEND;\n/\nexit;", "CREATE PROCEDURE p RAW(AS BEGIN a ; exit ; END ;)"),
    (.oracle, "CREATE OR REPLACE PROCEDURE p AS BEGIN\na;\nexit;\nEND;\n/\nexit;", "CREATE PROCEDURE p RAW(AS BEGIN a ; exit ; END ;)"),
    (.oracle, "BEGIN\na;\nexit;\nEND;\n/\nexit;", "RAW(BEGIN a ; exit ; END ;)"),
    (.oracle, "DECLARE\na INT;\nprompt INT;\nBEGIN\nb;\nEND;\n/\nexit;", "RAW(DECLARE a INT ; prompt INT ; BEGIN b ; END ;)"),
    (.oracle, "CREATE TABLE body (a INT);\nexit;", "CREATE TABLE body (a INT)"), (.oracle, "CREATE TYPE BODY a AS\nb;\nexit;\nEND;\n/\nexit;", "RAW(CREATE TYPE BODY a AS b ; exit ; END ;)"),
    (.oracle, "CREATE TYPE a AS OBJECT (body INT);\nexit;", "RAW(CREATE TYPE a AS OBJECT ( body INT ))"),
    (.sqlite, "SELECT 1; .tables", "SELECT 1; ERROR(. tables) !! 1:11 Unexpected '.'"),
    (.ansi, "@a b.sql", "ERROR(@a b . sql) !! 1:1 Unexpected '@a'"),
  ])
  func commands(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.5: the rows behind COPY are no statements (PostgreSQL)", arguments: [
    ("COPY public.a (b, c) FROM stdin;\n1\tO'Brien;\n2\t\\N\n\\.\n\nSELECT 1;", "RAW(COPY public . a ( b , c ) FROM stdin); SELECT 1"),
    ("copy a from STDIN WITH (FORMAT csv);\r\n1,\"2\r\n\\.\r\nCOPY b FROM 'x.csv';\r\nSELECT 1", "RAW(copy a from STDIN WITH ( FORMAT csv )); RAW(COPY b FROM 'x.csv'); SELECT 1"),
    ("COPY a FROM stdin;\n\\.\nCOPY b FROM stdin;\nx\n\\.\n", "RAW(COPY a FROM stdin); RAW(COPY b FROM stdin)"),
    ("COPY a FROM stdin;\nSELECT 1;\nCOPY a FROM stdin; SELECT 2;\n", "RAW(COPY a FROM stdin); SELECT 1; RAW(COPY a FROM stdin); SELECT 2"), // There are none.
    ("COPY a FROM stdin WHERE b = 1;\n1\n\\.\nSELECT 1", "RAW(COPY a FROM stdin WHERE b = 1); SELECT 1"), ("SELECT a FROM stdin;\nSELECT 2;\n\\.", "SELECT a FROM stdin; SELECT 2"),
    ("COPY a FROM stdin; SELECT 1,\n2;\n\\.", "RAW(COPY a FROM stdin); SELECT 1, 2"),
  ])
  func rows(source: String, tree: String) {
    #expect(read(source, .postgresql) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 1.1: MySQL runs what stands in /*! … */", arguments: [
    ("/*!40101 SET @a = 1 */;\nSELECT 1", "SET @a = 1; SELECT 1"),
    ("/*!50001 CREATE ALGORITHM=UNDEFINED */\n/*!50013 DEFINER=`root`@`localhost` SQL SECURITY DEFINER */\n/*!50001 VIEW `a` AS SELECT 1 AS `b`*/;", "CREATE VIEW a AS SELECT 1 AS b"),
    ("CREATE DATABASE /*!32312 IF NOT EXISTS*/ a /*!40100 DEFAULT CHARACTER SET utf8mb4 */;", "CREATE SCHEMA IF NOT EXISTS a"),
    ("SELECT /*! STRAIGHT_JOIN */ 1 /* + 2 *//*M!100100 + 3 */", "SELECT 1"),
    ("DELIMITER ;;\n/*!50003 CREATE*/ /*!50017 DEFINER=`a`@`b`*/ /*!50003 TRIGGER `t` BEFORE INSERT ON `c` FOR EACH ROW BEGIN SET NEW.d = 1; END */;;\nDELIMITER ;",
      "CREATE TRIGGER t RAW(BEFORE INSERT ON `c` FOR EACH ROW BEGIN SET NEW . d = 1 ; END)"),
    ("/*!999999\\- enable the sandbox mode */\nSELECT 1", "SELECT 1"), // MariaDB begins its dumps with this.
    ("SELECT 1 /*!90100 + 2 */ /*!090100 + 3 */ /*!99999 + 4 */ /*!999999 + 5 */", "SELECT {{1 + 2} + 3}"), // Two are for a version that will never be.
    ("SELECT 1 /*!50000 + 1", "SELECT {1 + 1} !! 1:10 Unterminated block comment"),
    ("SELECT 2 */ 1", "SELECT {{2 * } / 1} !! 1:11 Expected an expression before '/'"),
    ("SELECT 1/ !a", "SELECT {1 / {! a}}"),
  ])
  func versionedCode(source: String, tree: String) {
    #expect(read(source, .mysql) == tree)
  }

  @Test("AC 1.1: in other databases, /*! … */ is a comment")
  func versionedCodeElsewhere() {
    #expect(read("SELECT 1 /*!50003 + 1 */") == "SELECT {1 + 1}") // A script for MySQL has the version.
    #expect(read("SELECT 1 /*! + 1 */") == "SELECT 1")
    #expect(read("SELECT 1 /*!50003 + 1 */", .postgresql) == "SELECT 1")
  }

  @Test("AC 2.5: an expression alone is no script", arguments: [
    ("a\n/\nb", "{a / b}"), (":r + 1", "{:r + 1}"), ("@a.sql", "{:a . sql}"), ("prompt", "prompt"), ("a\n+\ngo", "{a + go}"), ("rem - 1", "{rem - 1}"),
    ("print 'x'", "print !! 1:7 Unexpected ''x''"), ("open", "open"), ("open + close", "{open + close}"), ("end", "end"),
  ])
  func expressions(source: String, tree: String) {
    #expect(readExpression(source) == tree)
  }

  @Test("AC 2.5: a '/' in a line of its own divides in an expression (Oracle)")
  func divisions() {
    #expect(readExpression("a\n/\nb", .oracle) == "{a / b}")
  }

  @Test("AC 1.1: a text in $a$ … $a$ is one in standard SQL too, if it has an end")
  func dollarTexts() {
    #expect(read("CREATE FUNCTION f() AS $a_1$ BEGIN; END $a_1$; SELECT 1") == "CREATE FUNCTION f RAW(( ) AS $a_1$ BEGIN; END $a_1$); SELECT 1")
    #expect(read("SELECT $$a") == "SELECT 'a' !! 1:8 Unterminated dollar-quoted string")
    #expect(mistakes("SELECT $$a$$", .mysql).isEmpty == false && mistakes("SELECT $$a$$", .sqlite).isEmpty == false)
    #expect(SqlParser().tokenize("$a$ b $$c$$ $1").map(\.kind) == [.namedParam("a$"), .identifier("b"), .stringLiteral("c"), .numberedParam("$1"), .eof])
  }

  @Test("AC 1.2: such lines are trivia, so the text can be made from the tokens")
  func trivia() {
    let source = "DELIMITER //\nSELECT 1//\ndelimiter ;\n-- a\n\\c b\nCOPY a FROM stdin;\n1\n\\.\n  .mode c\nSELECT /*!50000 2 */ -- d\nGO 5\n"
    let tokens = SqlParser().tokenize(source)
    #expect(tokens.map(\.fullText).joined() == source)
    #expect(tokens.map(\.text) == ["SELECT", "1", "//", "COPY", "a", "FROM", "stdin", ";", "SELECT", "2", "GO 5", ""])
    #expect(tokens[0].leadingTrivia.pieces == [.command("DELIMITER //"), .newline("\n")])
    #expect(tokens[3].leadingTrivia.pieces == [.command("delimiter ;"), .newline("\n"), .singleLineComment("-- a"), .newline("\n"), .command("\\c b"), .newline("\n")])
    #expect(tokens[8].leadingTrivia.pieces == [.data("1\n\\."), .newline("\n"), .whitespace("  "), .command(".mode c"), .newline("\n")])
    #expect(tokens[8].trailingTrivia.pieces == [.whitespace(" "), .blockComment("/*!50000"), .whitespace(" ")])
    #expect(tokens[9].trailingTrivia.pieces == [.whitespace(" "), .blockComment("*/"), .whitespace(" "), .singleLineComment("-- d"), .newline("\n")])
    #expect(tokens[2].kind == .semicolon && tokens[10].kind == .batchSeparator)
    #expect(Array(SqlLexer(source)) == Array(tokens.dropLast()))
  }

  @Test("AC 1.2: a delimiter and a separator are tokens of their own")
  func delimiterTokens() {
    for dialect in [SqlDialect.ansi, .mysql] {
      let tokens = SqlParser(dialect: dialect).tokenize("DELIMITER $$\nSELECT 2$$")
      #expect(tokens.map(\.kind) == [.keyword("SELECT"), .integerLiteral("2"), .semicolon, .eof])
    }
    #expect(SqlParser().tokenize("GO  \nGO 5 ;").map(\.text) == ["GO", "GO 5", ";", ""])
  }

  @Test("AC 1.2: the end of rows and of dollar quotes is looked for once if there is none", .timeLimit(.minutes(1)))
  func longTexts() {
    let count = 20_000
    #expect(SqlParser().tokenize(String(repeating: "COPY a FROM stdin;\n", count: count)).count == 5 * count + 1)
    #expect(SqlParser().tokenize((1...count).map { "$a\($0)$ " }.joined()).count > count)
  }

  @Test("AC 3.2: a comment without an end gives one message, however often one asks for the next token")
  func openCode() {
    var lexer = SqlLexer("/*!50000 1", dialect: .mysql)
    while lexer.scanNextToken() != nil {}
    #expect(lexer.scanNextToken() == nil)
    #expect(lexer.diagnostics.all.map(\.message) == ["Unterminated block comment"])
  }

  // MARK: - Programs

  @Test("AC 2.1: the body of a program ends with its batch, or with a semicolon that is not between BEGIN and END", arguments: [
    (SqlDialect.sqlServer, "CREATE PROC [dbo].[p] @a int = 1 AS\nBEGIN\nSET NOCOUNT ON;\nSELECT 1;\nEND\nGO\nSELECT 2",
      "CREATE PROCEDURE dbo.p RAW(@a int = 1 AS BEGIN SET NOCOUNT ON ; SELECT 1 ; END); SELECT 2"),
    (.sqlServer, "CREATE OR ALTER PROCEDURE p AS SELECT 1; SELECT 2", "CREATE PROCEDURE p RAW(AS SELECT 1 ; SELECT 2)"), // the whole batch
    (.ansi, "CREATE PROCEDURE p AS SELECT 1; SELECT 2;\nGO\nSELECT 3", "CREATE PROCEDURE p RAW(AS SELECT 1 ; SELECT 2 ;); SELECT 3"),
    (.ansi, "CREATE PROCEDURE p AS SELECT 1; SELECT 2", "CREATE PROCEDURE p RAW(AS SELECT 1); SELECT 2"),
    (.oracle, "CREATE OR REPLACE EDITIONABLE TRIGGER t BEFORE INSERT ON a FOR EACH ROW\nbegin\n:new.b := 1;\nend;\n/\nSELECT 1",
      "CREATE TRIGGER t RAW(BEFORE INSERT ON a FOR EACH ROW begin :new . b := 1 ; end ;); SELECT 1"),
    (.oracle, "CREATE PROCEDURE p IS b NUMBER; PRAGMA c; PROCEDURE q IS BEGIN NULL; END; BEGIN q; END p; SELECT 1", // There is no `/`.
      "CREATE PROCEDURE p RAW(IS b NUMBER ; PRAGMA c ; PROCEDURE q IS BEGIN NULL ; END ; BEGIN q ; END p); SELECT 1"),
    (.mysql, "CREATE DEFINER=`a`@`b` PROCEDURE p(IN a INT) BEGIN DECLARE b INT; WHILE a DO SET b = CASE a WHEN 1 THEN 2 END; END WHILE;"
      + " CASE b WHEN 1 THEN SELECT 1; END CASE; IF a THEN SELECT 1; END IF; END; SELECT 2",
      "CREATE PROCEDURE p RAW(( IN a INT ) BEGIN DECLARE b INT ; WHILE a DO SET b = CASE a WHEN 1 THEN 2 END ; END WHILE ;"
      + " CASE b WHEN 1 THEN SELECT 1 ; END CASE ; IF a THEN SELECT 1 ; END IF ; END); SELECT 2"),
    (.mysql, "CREATE PROCEDURE p() BEGIN SELECT start, end, a.end, begin FROM a WHERE end > 1 ORDER BY end; END; SELECT 2", // names
      "CREATE PROCEDURE p RAW(( ) BEGIN SELECT start , end , a . end , begin FROM a WHERE end > 1 ORDER BY end ; END); SELECT 2"),
    (.mysql, "CREATE PROCEDURE p() BEGIN CASE a WHEN 1 THEN SELECT 1; END CASE; DELETE FROM b; END; SELECT 2",
      "CREATE PROCEDURE p RAW(( ) BEGIN CASE a WHEN 1 THEN SELECT 1 ; END CASE ; DELETE FROM b ; END); SELECT 2"),
    (.mysql, "CREATE PROCEDURE p() BEGIN SELECT a.case FROM a; DELETE FROM b; END; SELECT 2",
      "CREATE PROCEDURE p RAW(( ) BEGIN SELECT a . case FROM a ; DELETE FROM b ; END); SELECT 2"),
    (.mysql, "CREATE PROCEDURE p() BEGIN VALUES ROW(1); DELETE FROM b; END; SELECT 2", "CREATE PROCEDURE p RAW(( ) BEGIN VALUES ROW ( 1 ) ; DELETE FROM b ; END); SELECT 2"),
    (.ansi, "CREATE PROCEDURE p AS BEGIN NULL; DELETE FROM b; END; SELECT 2", "CREATE PROCEDURE p RAW(AS BEGIN NULL ; DELETE FROM b ; END); SELECT 2"),
    (.oracle, "CREATE PROCEDURE p AS BEGIN FOR r IN (SELECT 1 FROM a) LOOP b; END LOOP; DELETE FROM c; END; DROP TABLE d",
      "CREATE PROCEDURE p RAW(AS BEGIN FOR r IN ( SELECT 1 FROM a ) LOOP b ; END LOOP ; DELETE FROM c ; END); DROP TABLE d"),
    (.mysql, "CREATE TRIGGER t BEFORE INSERT ON a FOR EACH ROW SET NEW.x = 1; SELECT 1", "CREATE TRIGGER t RAW(BEFORE INSERT ON a FOR EACH ROW SET NEW . x = 1); SELECT 1"),
    (.sqlite, "CREATE TRIGGER t INSERT ON a BEGIN SELECT 2; SELECT 1 AS begin; END; SELECT 1", "CREATE TRIGGER t RAW(INSERT ON a BEGIN SELECT 2 ; SELECT 1 AS begin ; END); SELECT 1"),
    (.sqlServer, "CREATE PROCEDURE p AS BEGIN\n;WITH a AS (SELECT 1) SELECT 2; END\nGO\nSELECT 1", "CREATE PROCEDURE p RAW(AS BEGIN ; WITH a AS ( SELECT 1 ) SELECT 2 ; END); SELECT 1"),
    (.ansi, "CREATE PROCEDURE p AS BEGIN\n;WITH a AS (SELECT 1) SELECT 2; END;\nSELECT 1", "CREATE PROCEDURE p RAW(AS BEGIN ; WITH a AS ( SELECT 1 ) SELECT 2 ; END); SELECT 1"),
    (.sqlite, "CREATE TEMP TRIGGER IF NOT EXISTS t AFTER INSERT ON a WHEN NEW.b BEGIN UPDATE c SET d = 1; DELETE FROM e; END; SELECT 1",
      "CREATE TRIGGER t RAW(AFTER INSERT ON a WHEN NEW . b BEGIN UPDATE c SET d = 1 ; DELETE FROM e ; END); SELECT 1"),
    (.postgresql, "CREATE FUNCTION f(a int) RETURNS int LANGUAGE sql BEGIN ATOMIC SELECT 1; SELECT 2; END; SELECT 1",
      "CREATE FUNCTION f RAW(( a int ) RETURNS int LANGUAGE sql BEGIN ATOMIC SELECT 1 ; SELECT 2 ; END); SELECT 1"),
    (.postgresql, "CREATE FUNCTION f() RETURNS trigger AS $$ BEGIN RETURN NEW; END; $$ LANGUAGE plpgsql; SELECT 1",
      "CREATE FUNCTION f RAW(( ) RETURNS trigger AS $$ BEGIN RETURN NEW; END; $$ LANGUAGE plpgsql); SELECT 1"),
    (.mysql, "CREATE PROCEDURE p() BEGIN SELECT 1,\nend FROM a; SELECT 2; END; SELECT 3", "CREATE PROCEDURE p RAW(( ) BEGIN SELECT 1 , end FROM a ; SELECT 2 ; END); SELECT 3"),
    (.mysql, "CREATE PROCEDURE p() BEGIN SELECT * FROM a AS end JOIN b ON end.c = b.c; SELECT 1; END; SELECT 2", "CREATE PROCEDURE p RAW(( ) BEGIN SELECT * FROM a AS end JOIN b ON end . c = b . c ; SELECT 1 ; END); SELECT 2"),
    (.ansi, #"CREATE PROCEDURE p AS BEGIN "a"; END; SELECT 1"#, #"CREATE PROCEDURE p RAW(AS BEGIN "a" ; END); SELECT 1"#),
    (.ansi, "CREATE PROCEDURE p AS BEGIN :a := 1; END; SELECT 1", "CREATE PROCEDURE p RAW(AS BEGIN :a := 1 ; END); SELECT 1"),
    (.ansi, "CREATE PROCEDURE p AS BEGIN <<a>> b; END; SELECT 1", "CREATE PROCEDURE p RAW(AS BEGIN << a >> b ; END); SELECT 1"),
    (.ansi, "CREATE PROCEDURE p AS BEGIN LOOP a; END LOOP b; DELETE FROM c; END; SELECT 1", "CREATE PROCEDURE p RAW(AS BEGIN LOOP a ; END LOOP b ; DELETE FROM c ; END); SELECT 1"),
    (.oracle, "ALTER PROCEDURE a COMPILE;\nDROP TABLE b;\nSELECT 1 FROM c\n/", "RAW(ALTER PROCEDURE a COMPILE); DROP TABLE b; SELECT 1 FROM c"),
  ])
  func bodies(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.1: a block of PL/SQL is one statement (Oracle)", arguments: [
    ("DECLARE a NUMBER; BEGIN a := 1; IF a = 1 THEN NULL; END IF; END;\n/\nSELECT 1", "RAW(DECLARE a NUMBER ; BEGIN a := 1 ; IF a = 1 THEN NULL ; END IF ; END ;); SELECT 1"),
    ("BEGIN\np('A');\nEND;\n/\nSELECT 1", "RAW(BEGIN p ( 'A' ) ; END ;); SELECT 1"),
  ])
  func blocks(source: String, tree: String) {
    #expect(read(source, .oracle) == tree)
    #expect(read(source, .ansi) == tree)
    #expect(read(source.replacing("\n/", with: ""), .oracle) == tree.replacing("END ;)", with: "END)"))
  }

  @Test("AC 2.1: the statements in IF, WHILE and BEGIN … END are read (SQL Server)", arguments: [
    ("IF NOT EXISTS (SELECT 1 FROM a) DROP TABLE a", "RAW(IF NOT EXISTS ( SELECT 1 FROM a )); DROP TABLE a"),
    ("IF @a = 1\nBEGIN\nSELECT 1\nSELECT b FROM c\nEND\nELSE IF @a > 2 SET @b = 3\nELSE\nBEGIN\nSELECT 3\nEND;\nSELECT 4",
      "RAW(IF @a = 1); RAW(BEGIN); SELECT 1; SELECT b FROM c; RAW(END); RAW(ELSE); RAW(IF @a > 2); SET @b = 3; RAW(ELSE); RAW(BEGIN); SELECT 3; RAW(END); SELECT 4"),
    ("BEGIN TRY\nSELECT 1\nEND TRY\nBEGIN CATCH\nTHROW\nEND CATCH\nSELECT 2", "RAW(BEGIN TRY); SELECT 1; RAW(END TRY); RAW(BEGIN CATCH); RAW(THROW); RAW(END CATCH); SELECT 2"),
    ("WHILE @a < 5 BEGIN SET @a = @a + 1 IF @a = 3 BREAK ELSE CONTINUE END RETURN",
      "RAW(WHILE @a < 5); RAW(BEGIN); SET @a = {:a + 1}; RAW(IF @a = 3); RAW(BREAK); RAW(ELSE); RAW(CONTINUE); RAW(END); RAW(RETURN)"),
    ("IF OBJECT_ID('a') IS NULL BEGIN CREATE TABLE a (b INT); INSERT INTO a VALUES (1) END", // as EF Core writes it
      "RAW(IF OBJECT_ID ( 'a' ) IS NULL); RAW(BEGIN); CREATE TABLE a (b INT); INSERT INTO a VALUES (1); RAW(END)"),
    ("IF @a = 1 BEGIN TRAN\nIF @a = 1 EXEC p\nIF @@TRANCOUNT > 0 COMMIT", "RAW(IF @a = 1); BEGIN; RAW(IF @a = 1); CALL p(); RAW(IF @@TRANCOUNT > 0); COMMIT"),
    ("IF 1 = 1 (SELECT 1) ELSE (SELECT 2)\nBEGIN\n(SELECT 3)\n(SELECT 4)\nEND", "RAW(IF 1 = 1); (SELECT 1); RAW(ELSE); (SELECT 2); RAW(BEGIN); (SELECT 3); (SELECT 4); RAW(END)"),
    ("IF SELECT 1", "ERROR(IF); SELECT 1 !! 1:4 Expected an expression before 'SELECT'"),
  ])
  func controlFlow(source: String, tree: String) {
    #expect(read(source, .sqlServer) == tree)
    #expect(read(source, .ansi) == tree)
  }

  // MARK: - Statements without a node

  @Test("AC 2.1: a statement that has no node is there as its tokens", arguments: [
    (SqlDialect.mysql, "LOCK TABLES a WRITE, b READ; UNLOCK TABLES; START SLAVE; FLUSH PRIVILEGES; RENAME TABLE a TO b; OPTIMIZE TABLE a; ANALYZE TABLE a UPDATE HISTOGRAM ON b; CHECK TABLE a"),
    (.mysql, "LOAD DATA LOCAL INFILE 'x' INTO TABLE a FIELDS TERMINATED BY ',' (b, @c) SET d = 1; PREPARE s FROM 'SELECT 1'; DEALLOCATE PREPARE s; KILL 5; DO SLEEP(1); HANDLER a OPEN"),
    (.mysql, "CREATE USER 'a'@'b' IDENTIFIED BY 'c'; DROP USER 'a'@'b'; DROP PROCEDURE IF EXISTS p; ALTER DATABASE a CHARACTER SET utf8mb4; ALTER VIEW a AS SELECT 1 UNION SELECT 2"),
    (.mysql, "CREATE EVENT e ON SCHEDULE EVERY 1 DAY DO INSERT INTO a SELECT 1; ALTER EVENT e DISABLE; DROP EVENT e"),
    (.postgresql, "LOCK TABLE a IN SHARE UPDATE EXCLUSIVE MODE; ANALYZE; COMMENT ON COLUMN a.b IS 'c'; COPY (SELECT 1) TO 'x'; DO $$ BEGIN END $$; REFRESH MATERIALIZED VIEW a; REINDEX TABLE a; ALTER MATERIALIZED VIEW a RENAME TO b"),
    (.postgresql, "DECLARE c CURSOR FOR SELECT 1; FETCH 10 FROM c; MOVE c; CLOSE c; PREPARE p (int) AS SELECT $1; PREPARE p AS WITH a AS (SELECT 1)\nSELECT 2; LISTEN a; NOTIFY a, 'b'; UNLISTEN a; RESET ALL; DISCARD ALL; CHECKPOINT; CLUSTER a USING b"),
    (.postgresql, "CREATE TYPE a AS ENUM ('b'); CREATE DOMAIN a AS text CHECK (VALUE ~ 'b'); CREATE EXTENSION IF NOT EXISTS a WITH SCHEMA b; CREATE ROLE a LOGIN PASSWORD 'b'; CREATE AGGREGATE a (int) (SFUNC = b)"),
    (.postgresql, "CREATE SEQUENCE a START WITH 1 NO MINVALUE CACHE 1; ALTER SEQUENCE a OWNED BY b.c; DROP SEQUENCE a; CREATE POLICY p ON a FOR UPDATE USING ((b = 1)); CREATE FOREIGN DATA WRAPPER a"),
    (.postgresql, "ALTER DEFAULT PRIVILEGES IN SCHEMA a\nGRANT SELECT ON TABLES TO b; ALTER FUNCTION f(int) OWNER TO a; ALTER VIEW a OWNER TO b; ALTER ROLE a\nSET b FROM CURRENT; CREATE RULE r AS ON INSERT TO a DO INSTEAD INSERT INTO b SELECT 1"),
    (.postgresql, "DROP FUNCTION f(int, text); DROP TRIGGER t ON a; DROP TYPE a CASCADE; DROP OWNED BY a; REASSIGN OWNED BY a TO b; SECURITY LABEL ON TABLE a IS 'b'; IMPORT FOREIGN SCHEMA a FROM SERVER b INTO c"),
    (.sqlite, "ATTACH DATABASE 'x' AS y; DETACH y; REINDEX a; ANALYZE main.a; DROP TRIGGER IF EXISTS t"),
    (.oracle, "COMMENT ON TABLE a IS 'b'; CREATE SEQUENCE s START WITH 1 NOCACHE; CREATE PUBLIC SYNONYM a FOR b.c; ALTER SESSION SET a = 'b'; DROP PACKAGE p; ALTER TRIGGER t ENABLE; PURGE RECYCLEBIN; AUDIT SELECT ON a"),
    (.oracle, "CREATE DATABASE LINK a CONNECT TO b IDENTIFIED BY c USING 'd'; DROP DATABASE LINK a; ALTER PROCEDURE p COMPILE; LOCK TABLE a IN SHARE MODE; RENAME a TO b; FLASHBACK TABLE a TO BEFORE DROP"),
    (.sqlServer, "DECLARE @a int = 1, @t TABLE (x int); PRINT 'x' + @a; RAISERROR('x', 16, 1); WAITFOR DELAY '00:00:01'; UPDATE STATISTICS a; DBCC CHECKDB; THROW 50000, 'x', 1; RETURN; CHECKPOINT; GOTO b"),
    (.sqlServer, "CREATE USER [x] FOR LOGIN [y]; CREATE TYPE a AS TABLE (b int); CREATE LOGIN a WITH PASSWORD = 'b'; DROP PROC p; ALTER DATABASE [a] SET READ_ONLY; BACKUP DATABASE a TO DISK = 'b'; DISABLE TRIGGER t ON a"),
    (.sqlServer, "CREATE COLUMN MASTER KEY a WITH (b = 'c'); DROP COLUMN ENCRYPTION KEY a; CREATE PARTITION FUNCTION a (int) AS RANGE LEFT FOR VALUES (1, 2); DROP PARTITION SCHEME a"),
    (.sqlServer, "BULK INSERT a FROM 'b' WITH (FIRSTROW = 2); KILL 53; RESTORE DATABASE a FROM DISK = 'b'; CREATE FULLTEXT CATALOG a; CREATE PRIMARY XML INDEX a ON b (c); CREATE STATISTICS a ON b (c); OPEN SYMMETRIC KEY a DECRYPTION BY PASSWORD = 'b'"),
  ])
  func otherStatements(dialect: SqlDialect, source: String) {
    let parts = source.split(separator: "; ").map { "RAW(\(SqlParser(dialect: dialect).tokenize(String($0)).dropLast().map(\.text).joined(separator: " ")))" }
    #expect(read(source, dialect) == parts.joined(separator: "; "))
    #expect(read(source, .ansi).contains("ERROR(") == false || dialect != .sqlServer)
  }

  @Test("AC 2.1: PACKAGE and TYPE BODY end as programs do (Oracle)")
  func packages() {
    let source = "CREATE OR REPLACE PACKAGE p AS PROCEDURE a; FUNCTION b RETURN NUMBER; END p;\n/\nCREATE TYPE BODY t AS MEMBER FUNCTION f RETURN NUMBER IS BEGIN RETURN 1; END; END;\n/\n"
      + "CREATE TYPE t AS OBJECT (a NUMBER);\n/\nALTER PACKAGE p COMPILE;\nSELECT 1\n/"
    let tree = "RAW(CREATE OR REPLACE PACKAGE p AS PROCEDURE a ; FUNCTION b RETURN NUMBER ; END p ;); "
      + "RAW(CREATE TYPE BODY t AS MEMBER FUNCTION f RETURN NUMBER IS BEGIN RETURN 1 ; END ; END ;); RAW(CREATE TYPE t AS OBJECT ( a NUMBER )); RAW(ALTER PACKAGE p COMPILE); SELECT 1"
    #expect(read(source, .oracle) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 3.1: T-SQL needs no semicolon", arguments: [
    ("DECLARE @a int = 1,\n  @b int\nSET @a += 1\nPRINT 'x'\nSELECT @a\nRETURN\nSELECT 2", "RAW(DECLARE @a int = 1 , @b int); SET @a += 1; RAW(PRINT 'x'); SELECT :a; RAW(RETURN); SELECT 2"),
    ("DECLARE c CURSOR FOR\nSELECT a FROM b\nOPEN c\nFETCH NEXT FROM c INTO @a\nWHILE @@FETCH_STATUS = 0\nBEGIN\nFETCH NEXT FROM c INTO @a\nEND\nCLOSE c\nDEALLOCATE c",
      "RAW(DECLARE c CURSOR FOR SELECT a FROM b); RAW(OPEN c); RAW(FETCH NEXT FROM c INTO @a); RAW(WHILE @@FETCH_STATUS = 0); RAW(BEGIN); RAW(FETCH NEXT FROM c INTO @a); RAW(END); RAW(CLOSE c); RAW(DEALLOCATE c)"),
    ("SELECT * FROM a\nIF 1 = 1 PRINT 'x'\nALTER PROCEDURE p AS SELECT 1; SELECT 2;\nGO\nSELECT 3", "SELECT * FROM a; RAW(IF 1 = 1); RAW(PRINT 'x'); RAW(ALTER PROCEDURE p AS SELECT 1 ; SELECT 2 ;); SELECT 3"),
    ("ALTER DATABASE a\nSET b OFF\nSET NOCOUNT ON\nUPDATE STATISTICS c\nSET ANSI_NULLS ON\nUPDATE STATISTICS d\nSET @e = 1\nUPDATE statistics f\nSET f.g = 1",
      "RAW(ALTER DATABASE a SET b OFF); SET NOCOUNT = ON; RAW(UPDATE STATISTICS c); SET ANSI_NULLS = ON; RAW(UPDATE STATISTICS d); SET @e = 1; UPDATE statistics AS f SET f.g = 1"),
    ("ALTER DATABASE a SET b ON\nCREATE USER c\nDROP LOGIN d\nUPDATE STATISTICS e\nUPDATE statistics SET f = 1", "RAW(ALTER DATABASE a SET b ON); RAW(CREATE USER c); RAW(DROP LOGIN d); RAW(UPDATE STATISTICS e); UPDATE statistics SET f = 1"),
    ("SELECT 1\nFETCH c INTO @a", "SELECT 1; RAW(FETCH c INTO @a)"), ("SELECT a fetch, b FROM c", "SELECT a; ERROR(fetch , b FROM c) !! 1:10 Unexpected 'fetch'"),
    ("SELECT a fetch b, c FROM d", "SELECT a; ERROR(fetch b , c FROM d) !! 1:10 Unexpected 'fetch'"),
    ("WHILE @@FETCH_STATUS = 0\nBEGIN\n  UPDATE a SET b = 1 WHERE c = @d\n  FETCH NEXT FROM e INTO @d\nEND",
      "RAW(WHILE @@FETCH_STATUS = 0); RAW(BEGIN); UPDATE a SET b = 1 WHERE {c = :d}; RAW(FETCH NEXT FROM e INTO @d); RAW(END)"),
    ("UPDATE a SET b = 1\nIF @@ERROR <> 0 GOTO failed\nCOMMIT\nRETURN\nfailed:\nROLLBACK\nRETURN -1",
      "UPDATE a SET b = 1; RAW(IF @@ERROR <> 0); RAW(GOTO failed); COMMIT; RAW(RETURN); RAW(failed :); ROLLBACK; RAW(RETURN - 1)"),
    ("SELECT a FROM b ORDER BY a OFFSET 1 ROWS\nFETCH NEXT 5 ROWS ONLY\nFETCH NEXT FROM c INTO @a", "SELECT a FROM b ORDER BY a LIMIT 5 OFFSET 1; RAW(FETCH NEXT FROM c INTO @a)"),
    ("UPDATE a SET b = (SELECT 1)\nFETCH FIRST FROM c", "UPDATE a SET b = (SELECT 1); RAW(FETCH FIRST FROM c)"),
    ("SELECT (SELECT a ORDER BY a OFFSET 1 ROWS FETCH NEXT ROW) FROM b", "SELECT (SELECT a ORDER BY a LIMIT 1 OFFSET 1) FROM b !! 1:57 Expected 'ONLY' before ')'"),
    ("DECLARE c CURSOR FOR\nWITH a AS (SELECT 1)\nSELECT * FROM a\nOPEN c", "RAW(DECLARE c CURSOR FOR WITH a AS ( SELECT 1 ) SELECT * FROM a); RAW(OPEN c)"),
    ("DECLARE c CURSOR FOR WITH a AS (SELECT 1); OPEN c", "RAW(DECLARE c CURSOR FOR WITH a AS ( SELECT 1 )); RAW(OPEN c)"),
    ("PRINT 'a' SELECT 2", "RAW(PRINT 'a'); SELECT 2"),
    ("DECLARE @a INT SET @a = 1 EXEC p @a PRINT 'x' EXECUTE q OPEN c USE b", "RAW(DECLARE @a INT); SET @a = 1; CALL p(:a); RAW(PRINT 'x'); CALL q(); RAW(OPEN c); USE b"),
    ("DECLARE c CURSOR FOR SELECT a FROM b FOR UPDATE SET @a = 1", "RAW(DECLARE c CURSOR FOR SELECT a FROM b FOR UPDATE); SET @a = 1"),
    ("DECLARE c CURSOR FOR SELECT a FROM b FOR NO KEY UPDATE SET @a = 1", "RAW(DECLARE c CURSOR FOR SELECT a FROM b FOR NO KEY UPDATE); SET @a = 1"),
    ("DECLARE c CURSOR FOR SELECT a FROM b FOR NO KEY\nDELETE FROM b", "RAW(DECLARE c CURSOR FOR SELECT a FROM b FOR NO KEY); DELETE FROM b"),
    ("SELECT a FROM b FOR UPDATE\nUPDATE b SET a = 1\nSELECT a FROM b FOR SHARE OF b\nFETCH NEXT FROM c", "SELECT a FROM b FOR UPDATE; UPDATE b SET a = 1; SELECT a FROM b FOR SHARE OF b; RAW(FETCH NEXT FROM c)"),
    ("ALTER INDEX ALL ON a DISABLE\nSET IDENTITY_INSERT a ON\nALTER ROLE b ADD MEMBER c\nSET NOCOUNT OFF\nALTER DATABASE a SET b ON\nSET NOCOUNT ON",
      "RAW(ALTER INDEX ALL ON a DISABLE); SET IDENTITY_INSERT = a ON; RAW(ALTER ROLE b ADD MEMBER c); SET NOCOUNT = OFF; RAW(ALTER DATABASE a SET b ON); SET NOCOUNT = ON"),
  ])
  func withoutSemicolons(source: String, tree: String) {
    #expect(read(source, .sqlServer) == tree)
    #expect(read(source, .ansi) == tree)
  }

  @Test("AC 3.1: a long first word is not read again for each word behind it", .timeLimit(.minutes(1)))
  func longFirstWord() {
    let result = SqlParser(dialect: .ansi).parse(String(repeating: "a", count: 1_000_000) + String(repeating: " EXEC", count: 100_000))
    #expect(result.statements.count == 1)
  }

  @Test("AC 3.1: a SET that belongs to the statement before it (SQL Server)", arguments: [
    "ALTER DATABASE a\nSET ANSI_NULLS ON", "ALTER DATABASE CURRENT SET b OFF", "ALTER DATABASE SCOPED CONFIGURATION\nSET MAXDOP = 4",
    "ALTER DATABASE SCOPED CONFIGURATION FOR SECONDARY SET MAXDOP = PRIMARY", "ALTER SERVER CONFIGURATION\nSET PROCESS AFFINITY CPU = 0", "ALTER INDEX a ON b.c\nSET (d = ON)",
    "ALTER AVAILABILITY GROUP a SET (b = c)", "ALTER FULLTEXT INDEX ON a.b\nSET CHANGE_TRACKING OFF", "ALTER FULLTEXT INDEX ON a SET STOPLIST = SYSTEM",
    "ALTER FULLTEXT INDEX ON a SET SEARCH PROPERTY LIST = b", "ALTER EXTERNAL DATA SOURCE a\nSET LOCATION = 'b'",
    "CREATE BROKER PRIORITY a FOR CONVERSATION SET (b = 5)", "ALTER BROKER PRIORITY a FOR CONVERSATION\nSET (b = 5)",
  ])
  func innerSettings(statement: String) {
    let tree = "RAW(\(SqlParser(dialect: .sqlServer).tokenize(statement).dropLast().map(\.text).joined(separator: " ")))"
    for space in [" ", "\n"] { #expect(read("\(statement)\(space)SET NOCOUNT ON\(space)SET @a = 1", .sqlServer) == "\(tree); SET NOCOUNT = ON; SET @a = 1") }
  }

  @Test("AC 3.1: a block needs no semicolon before it", arguments: [
    "SELECT 1", "SELECT * FROM a", "SELECT a AS b", "SELECT a b", "SELECT * FROM a FOR XML PATH('')", "SELECT * FROM a FOR JSON AUTO", "SELECT a FROM b OPTION (RECOMPILE)",
    "SELECT a FROM b ORDER BY c DESC", "SELECT a FROM b ORDER BY c OFFSET 1 ROWS", "INSERT INTO a DEFAULT VALUES", "INSERT INTO a VALUES (1)", "INSERT INTO a EXEC b 1", "UPDATE a SET b = 1",
    "UPDATE a SET b = NULL WHERE c = @d", "DELETE FROM a", "DELETE FROM a WHERE b IS NULL", "CREATE TABLE a (b INT)", "CREATE TABLE a (b INT) ON [c]", "CREATE INDEX a ON b (c)",
    "CREATE INDEX a ON b (c) WITH (d = ON)", "ALTER TABLE a ADD b INT", "ALTER TABLE a ADD CONSTRAINT b CHECK (c > 1)", "ALTER TABLE a DROP COLUMN b", "DROP TABLE a", "DROP INDEX a ON b",
    "TRUNCATE TABLE a", "TRUNCATE TABLE a WITH (PARTITIONS (1))", "EXEC a", "EXEC a 1, @b = 2", "SET a ON", "SET @a = 1", "USE a", "COMMIT", "COMMIT TRAN a", "PRINT 'a'", "DECLARE @a int",
    "OPEN a", "UPDATE STATISTICS a", "GRANT SELECT ON a TO b", "IF 1 = 1", "IF -1 = @a", "WHILE @a < 5", "ELSE", "THROW", "RETURN", "RETURN -1", "GOTO a", "a:", "SAVE TRAN a", "ALTER DATABASE a SET b ON",
    "ALTER TABLE a NOCHECK CONSTRAINT ALL", "ENABLE TRIGGER ALL ON a", "ALTER ROLE a ADD MEMBER b", "DECLARE a CURSOR FOR SELECT 1 UNION ALL SELECT 2 FOR UPDATE",
    "DECLARE a CURSOR FOR SELECT b FROM c FOR UPDATE OF b", "DECLARE a CURSOR FOR SELECT b FROM c FOR NO KEY UPDATE", "SELECT a FROM b FOR UPDATE", "SELECT a FROM b FOR NO KEY UPDATE NOWAIT",
    "SELECT a FROM b FOR UPDATE OF c, d.e", "SELECT a FROM b FOR SHARE SKIP LOCKED FOR UPDATE WAIT 5", "SELECT a FROM b LOCK IN SHARE MODE",
  ])
  func blocksBehind(statement: String) {
    let block = "BEGIN\nSELECT 1\nEND", tree = "RAW(BEGIN); SELECT 1; RAW(END)"
    for dialect in [SqlDialect.sqlServer, .ansi] {
      let source = dialect == .ansi ? statement.replacing("[c]", with: "c") : statement, first = read(source, dialect)
      #expect(read("\(source)\n\(block)\n\(source)\n\(block)", dialect) == "\(first); \(tree); \(first); \(tree)")
      #expect(read("COMMIT\n\(source)\nb:", dialect) == "COMMIT; \(first); RAW(b :)")
      #expect(read("\(source) \(block) \(source)\n\(block)", dialect) == "\(first); \(tree); \(first); \(tree)")
      for next in ["PRINT 'x'", "SELECT 2", "UPDATE b SET c = 2", "SET @b = 2", "RETURN", "FETCH NEXT FROM b INTO @c", "FETCH RELATIVE -2 FROM b", "CLOSE b", "b:"] {
        #expect(read("\(source)\n\(next)", dialect) == "\(first); \(read(next, dialect))")
      }
      for next in ["SET @b = 2", "SET NOCOUNT ON", "SET b, c OFF", "SET IDENTITY_INSERT b.c ON", "SET TRANSACTION ISOLATION LEVEL SNAPSHOT", "EXEC b 2", "USE b"] {
        if dialect == .sqlServer { #expect(read("\(source) \(next)", dialect) == "\(first); \(read(next, dialect))") }
        #expect(read("\(source)\n\(next)", dialect) == "\(first); \(read(next, dialect))")
      }
      if !statement.hasPrefix("SELECT 1") { #expect(read("\(source)\nWITH a AS (SELECT 1) SELECT 2", dialect) == "\(first); WITH a AS (SELECT 1) SELECT 2") }
    }
  }

  @Test("AC 2.6: open, close, print and others are names too", arguments: [
    "SELECT open, close FROM prices", "SELECT\n  open,\n  close\nFROM prices\nORDER BY\n  open DESC,\n  close DESC", "SELECT\n  open o,\n  close c\nFROM prices",
    "CREATE TABLE prices (\n  open INT,\n  close INT,\n  comment TEXT\n)", "UPDATE prices SET\n  open = 1,\n  print = 2\nWHERE\n  open > 3 AND\n  close IS NULL",
    "SELECT a\nFROM b\nOFFSET 1 ROWS\nFETCH FIRST 5 ROWS ONLY", "SELECT a\nFROM b\nOFFSET 1 ROWS\nFETCH NEXT 5 ROWS ONLY", "SELECT max(a)\n  open\nFROM b", "SELECT\n  if(a, 1, 2) b FROM c", "INSERT INTO prices (\n  open)\nVALUES (1)",
    "SELECT CASE WHEN a THEN b\nELSE c\nEND FROM d", "SELECT open\n  , close\n  - open FROM prices", "DELETE FROM lock WHERE lock = 1", "SELECT a FROM comment\nWHERE comment = 'b'",
    "SELECT a\n  continue, b FROM t",
  ])
  func names(source: String) {
    for dialect in [SqlDialect.sqlServer, .ansi] {
      #expect(mistakes(source, dialect) == [])
      #expect(SqlParser(dialect: dialect).parse(source).statements.count == 1)
    }
  }

  @Test("AC 3.1: a script with mistakes", arguments: [
    (SqlDialect.ansi, "COMMENT; LOCK; SELECT 1", "ERROR(COMMENT); ERROR(LOCK); SELECT 1 !! 1:1 Unexpected 'COMMENT'; 1:10 Unexpected 'LOCK'"),
    (.sqlServer, "SELECT 1\nEND\nSELECT 2", "SELECT 1; ERROR(END); SELECT 2 !! 2:1 Unexpected 'END'"),
    (.mysql, "IF a = 1 SELECT 1", "ERROR(IF a = 1); SELECT 1 !! 1:1 Unexpected 'IF'"),
    (.sqlServer, "SELECT a,\nPRINT 'x'", "SELECT a, PRINT AS x"),
    (.postgresql, "ALTER TABLE a OWNER TO b\nSET (c = 5); SELECT 1", "ALTER TABLE a OWNER TO b; ERROR(SET ( c = 5 )); SELECT 1 !! 2:5 Expected a name before '('"),
    (.postgresql, "CREATE INDEX a ON b (c)\nSET (d = 1); SELECT 1", "CREATE INDEX a ON b (c); ERROR(SET ( d = 1 )); SELECT 1 !! 2:5 Expected a name before '('"),
    (.postgresql, "SELECT a FROM b FETCH NEXT FROM c", "SELECT a FROM b LIMIT ; ERROR(FROM c) !! 1:28 Expected an expression before 'FROM'"),
    (.ansi, "x BEGIN SELECT 1; END; SELECT 2", "ERROR(x); RAW(BEGIN); SELECT 1; RAW(END); SELECT 2 !! 1:1 Unexpected 'x'"),
    (.ansi, "MERGE INTO a USING b ON c WHEN MATCHED THEN UPDATE\nSET d = 1 x\nWHEN NOT MATCHED BY SOURCE THEN UPDATE\nSET e = 2\nSET f = 3",
      "MERGE INTO a USING b ON c WHEN MATCHED THEN UPDATE SET d = 1; ERROR(x WHEN NOT MATCHED BY SOURCE THEN UPDATE SET e = 2); SET f = 3 !! 2:11 Unexpected 'x'"),
    (.ansi, "SELECT 1; DROP", "SELECT 1; ERROR(DROP) !! 1:15 Unexpected end of the text"), (.sqlServer, "CREATE\nGO\nSELECT 1", "ERROR(CREATE); SELECT 1 !! 2:1 Unexpected 'GO'"),
    (.ansi, "CREATE SCHEMA a\nGO\nb", "CREATE SCHEMA a; ERROR(b) !! 3:1 Unexpected 'b'"),
    (.mysql, "x BEGIN SELECT 1; END; SELECT 2", "ERROR(x BEGIN SELECT 1 ; END); SELECT 2 !! 1:1 Unexpected 'x'"),
    (.mysql, "SELECT 1; END", "SELECT 1; ERROR(END) !! 1:11 Unexpected 'END'"), (.mysql, "START", "ERROR(START) !! 1:1 Unexpected 'START'"),
    (.postgresql, "SAVE TRAN a", "ERROR(SAVE TRAN a) !! 1:1 Unexpected 'SAVE'"), (.sqlServer, "COMMIT TRAN 'a'", "COMMIT; ERROR('a') !! 1:13 Unexpected ''a''"),
    (.sqlServer, "COMMIT TRAN (a)", "COMMIT; ERROR(( a )) !! 1:13 Unexpected '('"), (.postgresql, "COMMIT TRANSACTION a", "COMMIT; ERROR(a) !! 1:20 Unexpected 'a'"),
    (.sqlServer, "COMMIT WORK a", "COMMIT; ERROR(a) !! 1:13 Unexpected 'a'"), (.mysql, ". IF a", "ERROR(. IF a) !! 1:1 Unexpected '.'"),
    (.sqlServer, "+ close", "ERROR(+ close) !! 1:1 Unexpected '+'"), (.sqlServer, "= select.a", "ERROR(= select . a) !! 1:1 Unexpected '='"),
    (.sqlServer, "BEGIN 1 END", "RAW(BEGIN); ERROR(1 END) !! 1:7 Unexpected '1'"),
    (.ansi, "INSERT INTO\nDROP TABLE t", "ERROR(INSERT INTO); DROP TABLE t !! 2:1 Expected a table name before 'DROP'"),
    (.ansi, "SELECT a FROM t\nWITH b AS SELECT 1", "SELECT a FROM t; ERROR(WITH b AS SELECT 1) !! 2:1 Unexpected 'WITH'"),
    (.ansi, "x {a: 1,\nb: 2}", "ERROR(x { a : 1 , b : 2 }) !! 1:1 Unexpected 'x'"),
    (.sqlServer, "UPDATE a b c\nSET @d = 1\nSELECT 2", "ERROR(UPDATE a b c SET @d = 1); SELECT 2 !! 1:12 Expected 'SET' before 'c'"),
    (.ansi, "SELECT 1; ALTER 5", "SELECT 1; ERROR(ALTER 5) !! 1:17 Unexpected '5'"),
    (.sqlServer, "ALTER TABLE a ADD b INT 5 REFERENCES c ON DELETE SET NULL ON UPDATE SET DEFAULT; SELECT 1",
      "ALTER TABLE a ADD COLUMN b INT; ERROR(5 REFERENCES c ON DELETE SET NULL ON UPDATE SET DEFAULT); SELECT 1 !! 1:25 Unexpected '5'"),
    (.postgresql, "ALTER TABLE a ADD b int 5 REFERENCES c ON DELETE\nSET NULL, ALTER d\nSET NOT NULL, ALTER e\nSET DEFAULT 1; SELECT 1",
      "ALTER TABLE a ADD COLUMN b INT; ERROR(5 REFERENCES c ON DELETE SET NULL , ALTER d SET NOT NULL , ALTER e SET DEFAULT 1); SELECT 1 !! 1:25 Unexpected '5'"),
    (.sqlServer, "UPDAT a SET b = 1 WHERE c = 2", "ERROR(UPDAT a SET b = 1 WHERE c = 2) !! 1:1 Unexpected 'UPDAT'"),
    (.sqlServer, "UPDAT a SET a.b = 1 WHERE c = 2", "ERROR(UPDAT a SET a . b = 1 WHERE c = 2) !! 1:1 Unexpected 'UPDAT'"),
    (.sqlServer, "UPDAT a SET b += 1 WHERE c = 2", "ERROR(UPDAT a SET b += 1 WHERE c = 2) !! 1:1 Unexpected 'UPDAT'"),
    (.sqlServer, "SELEC 1 SET @a = 2 SET NOCOUNT ON", "ERROR(SELEC 1); SET @a = 2; SET NOCOUNT = ON !! 1:1 Unexpected 'SELEC'"),
    (.sqlServer, "GRNT EXECUTE ON a TO b", "ERROR(GRNT EXECUTE ON a TO b) !! 1:1 Unexpected 'GRNT'"), (.sqlServer, "GRNT EXEC TO a", "ERROR(GRNT EXEC TO a) !! 1:1 Unexpected 'GRNT'"),
    (.sqlServer, "CREATE QUEUE a WITH ACTIVATION (EXECUTE AS SELF; SELECT 1",
      "RAW(CREATE QUEUE a WITH ACTIVATION ( EXECUTE AS SELF); SELECT 1 !! 1:48 Expected ')' before ';'"),
    (.mysql, "SELECT 1 a b\nSET DEFAULT ROLE c TO d", "SELECT 1 AS a; ERROR(b); SET DEFAULT ROLE = c TO d !! 1:12 Unexpected 'b'"),
    (.sqlServer, "UPDATE\nSET a = 1", "ERROR(UPDATE SET a = 1) !! 2:1 Expected a table name before 'SET'"), (.ansi, "UPDATE BEGIN END", "ERROR(UPDATE BEGIN END) !! 1:14 Expected 'SET' before 'END'"),
    (.sqlServer, "ALTER\nSET NOCOUNT ON", "ERROR(ALTER); SET NOCOUNT = ON !! 2:1 Unexpected 'SET'"), (.ansi, "ALTER SET a ON", "ERROR(ALTER SET a ON) !! 1:7 Unexpected 'SET'"),
    (.postgresql, "DELIMITER //\nSELECT 1;\nSELECT 2", "ERROR(DELIMITER //); SELECT 1; SELECT 2 !! 1:1 Unexpected 'DELIMITER'"),
    (.postgresql, "SELECT a b CASE c; SELECT 1; END; BEGIN", "SELECT a AS b; ERROR(CASE c); SELECT 1; COMMIT; BEGIN !! 1:12 Unexpected 'CASE'"),
    (.postgresql, "x; CREATE TYPE a AS (b int)\nSELECT 1", "ERROR(x); RAW(CREATE TYPE a AS ( b int )); SELECT 1 !! 1:1 Unexpected 'x'"),
    (.postgresql, "ALTER TABLE a ADD b int DROP COLUMN c; SELECT 1", "ALTER TABLE a ADD COLUMN b INT; ERROR(DROP COLUMN c); SELECT 1 !! 1:30 Unexpected 'COLUMN'"),
    (.mysql, "ALTER TABLE a ADD b int DROP PRIMARY KEY; SELECT 1", "ALTER TABLE a ADD COLUMN b INT; ERROR(DROP PRIMARY KEY); SELECT 1 !! 1:30 Unexpected 'PRIMARY'"),
    (.postgresql, "CREATE TYPE a AS ENUM ('b'; SELECT 1", "RAW(CREATE TYPE a AS ENUM ( 'b'); SELECT 1 !! 1:27 Expected ')' before ';'"),
    (.postgresql, "CREATE TYPE a AS ENUM 'b'); SELECT 1", "RAW(CREATE TYPE a AS ENUM 'b' )); SELECT 1 !! 1:26 Unexpected ')'"),
    (.mysql, "ALTER TABLE a ADD b int DROP PARTITION c", "ALTER TABLE a ADD COLUMN b INT; ERROR(DROP PARTITION c) !! 1:30 Unexpected 'PARTITION'"),
  ])
  func mistakesInScripts(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  // MARK: - Transactions

  @Test("AC 2.1: transactions", arguments: [
    (SqlDialect.sqlServer, "BEGIN TRANSACTION t1 WITH MARK 'x'; SAVE TRAN s; ROLLBACK TRANSACTION s; COMMIT TRAN t1", "BEGIN; SAVEPOINT s; ROLLBACK TO s; COMMIT"),
    (.sqlServer, "BEGIN TRAN\nDROP TABLE a\nIF @@ERROR <> 0 ROLLBACK\nCOMMIT TRANSACTION\nSELECT 1", "BEGIN; DROP TABLE a; RAW(IF @@ERROR <> 0); ROLLBACK; COMMIT; SELECT 1"),
    (.sqlServer, "BEGIN; SELECT a FROM b END; SELECT 2", "RAW(BEGIN); SELECT a FROM b; RAW(END); SELECT 2"), // a block, in spite of the `;`
    (.postgresql, "BEGIN ISOLATION LEVEL SERIALIZABLE, READ ONLY; SELECT 1; END", "BEGIN; SELECT 1; COMMIT"),
    (.postgresql, "START TRANSACTION READ WRITE, NOT DEFERRABLE; COMMIT AND NO CHAIN; BEGIN\nDROP TABLE a;\nROLLBACK WORK TO SAVEPOINT b; ABORT TRANSACTION", "BEGIN; COMMIT; BEGIN; DROP TABLE a; ROLLBACK TO b; ROLLBACK"),
    (.mysql, "START TRANSACTION WITH CONSISTENT SNAPSHOT, READ ONLY; COMMIT AND CHAIN NO RELEASE; START TRANSACTION; ROLLBACK RELEASE", "BEGIN; COMMIT; BEGIN; ROLLBACK"),
    (.sqlite, "BEGIN IMMEDIATE TRANSACTION; END TRANSACTION; BEGIN EXCLUSIVE\nSELECT 1; COMMIT TRANSACTION", "BEGIN; COMMIT; BEGIN; SELECT 1; COMMIT"),
    (.ansi, "BEGIN\nINSERT INTO a VALUES (1);\nCOMMIT; BEGIN; UPDATE a SET b = 1; END;", "BEGIN; INSERT INTO a VALUES (1); COMMIT; BEGIN; UPDATE a SET b = 1; COMMIT"),
    (.ansi, "COMMIT WITH a AS (SELECT 1) SELECT 2", "COMMIT; WITH a AS (SELECT 1) SELECT 2"),
    (.ansi, "COMMIT a b", "COMMIT; ERROR(a b) !! 1:8 Unexpected 'a'"),
    (.sqlServer, "SELECT 1\nSAVE TRANSACTION a", "SELECT 1; SAVEPOINT a"),
    (.postgresql, "SAVEPOINT a; RELEASE SAVEPOINT a; RELEASE b", "SAVEPOINT a; RELEASE SAVEPOINT a; RELEASE SAVEPOINT b"),
    (.postgresql, "COMMIT PREPARED 'a'; ROLLBACK PREPARED 'b'", "COMMIT; ROLLBACK"), (.sqlServer, "COMMIT TRAN a WITH (DELAYED_DURABILITY = ON)", "COMMIT"),
    (.ansi, "ROLLBACK TRANSACTION TO a", "ROLLBACK TO a"), (.sqlServer, "ROLLBACK TRANSACTION @a", "ROLLBACK TO @a"),
  ])
  func transactions(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("Each statement has a range")
  func ranges() {
    let source = "SELECT 1; ; x; COMMIT; CREATE TYPE a ; BEGIN"
    let statements = SqlParser().parse(source).statements
    #expect(statements.map { $0.range.substring(from: source) } == ["SELECT 1", ";", "x", "COMMIT", "CREATE TYPE a", "BEGIN"])
  }
}
