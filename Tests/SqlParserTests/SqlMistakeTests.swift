import ParserCore
import SqlParser
import Testing

/// Texts that are no SQL, or not complete.
@Suite("SQL mistakes")
struct SqlMistakeTests {
  // MARK: - Where the next statement begins

  @Test("AC 3.1: what cannot be read is one error, up to the next statement", arguments: [
    ("SELEC 1; SELECT 2", "ERROR(SELEC 1); SELECT 2", "1:1 Unexpected 'SELEC'"),
    ("SELEC 1 SELECT 2", "ERROR(SELEC 1); SELECT 2", "1:1 Unexpected 'SELEC'"),
    ("DROP SEQUENCE a\nDROP TABLE b", "ERROR(DROP SEQUENCE a); DROP TABLE b", "1:6 Unexpected 'SEQUENCE'"),
    ("CREATE ROLE a; SELECT 1", "ERROR(CREATE ROLE a); SELECT 1", "1:8 Unexpected 'ROLE'"),
    ("ALTER VIEW a RENAME TO b; SELECT 1", "ERROR(ALTER VIEW a RENAME TO b); SELECT 1", "1:7 Unexpected 'VIEW'"),
    ("EXPLAIN SELEC 1; SELECT 2", "ERROR(EXPLAIN SELEC 1); SELECT 2", "1:9 Expected a statement before 'SELEC'"),
    ("CREATE VIEW v AS x; SELECT 2", "ERROR(CREATE VIEW v AS x); SELECT 2", "1:18 Expected a query before 'x'"),
    ("SELECT a FROM t u v w; SELECT 1", "SELECT a FROM t AS u; ERROR(v w); SELECT 1", "1:19 Unexpected 'v'"),
    ("COMMIT AND CHAIN\nSELECT 1", "COMMIT; ERROR(AND CHAIN); SELECT 1", "1:8 Unexpected 'AND'"),
    ("x (SELECT 1) y SELECT 2", "ERROR(x ( SELECT 1 ) y); SELECT 2", "1:1 Unexpected 'x'"),
    (")", "ERROR())", "1:1 Unexpected ')'"),
    ("SELECT a operator () b", "SELECT a AS operator; ERROR(( ) b)", "1:19 Unexpected '('"),
    ("UPDATE a b c SET d = 1\nSELECT 2", "ERROR(UPDATE a b c SET d = 1); SELECT 2", "1:12 Expected 'SET' before 'c'"),
    ("SELECT a,\nUPDATE t SET b = 1", "SELECT a, ; UPDATE t SET b = 1", "2:1 Expected an expression before 'UPDATE'"),
    ("SELECT a IN FROM t", "SELECT {a IN ()} FROM t", "1:13 Expected '(' before 'FROM'"),
    ("WITH a AS (SELECT 1) DROP TABLE t", "WITH a AS (SELECT 1) SELECT ; DROP TABLE t", "1:22 Expected 'SELECT' before 'DROP'"),
  ])
  func nextStatement(source: String, tree: String, mistake: String) {
    #expect(read(source) == "\(tree) !! \(mistake)")
  }

  @Test("AC 3.1: a word that begins statements does not always begin one", arguments: [
    "x ON DELETE CASCADE ON UPDATE NO ACTION", // behind a word that goes with it
    "x FOR UPDATE OF a", "x UNION ALL SELECT 1", "x THEN DELETE", "x ON COMMIT DELETE ROWS", "x WITH GRANT OPTION",
    "x a, delete, b", // in a list
    "x ORDER BY a DESC, b WITH c SET d", // some words begin one only at the beginning of a line
    "UPDATE t x y\nSET a = 1", // it belongs to the UPDATE, wherever it stands
  ])
  func noStatement(source: String) {
    #expect(read(source).hasPrefix("ERROR(") && SqlParser().parse(source).statements.count == 1)
  }

  @Test("AC 3.1: SET, WITH and others begin a statement at the beginning of a line")
  func atTheBeginningOfALine() {
    #expect(read("x\nSET a = 1") == "ERROR(x); SET a = 1 !! 1:1 Unexpected 'x'")
    #expect(read("x\n  WITH a AS (SELECT 1) SELECT 2") == "ERROR(x); WITH a AS (SELECT 1) SELECT 2 !! 1:1 Unexpected 'x'")
    #expect(read("SELECT a FROM t\nSHOW TABLES") == "SELECT a FROM t; SHOW TABLES")
    #expect(read("SELECT a FROM t show") == "SELECT a FROM t AS show")
    #expect(read("SELECT a FROM t u start") == "SELECT a FROM t AS u; ERROR(start) !! 1:19 Unexpected 'start'")
    #expect(read("SELECT a b DESC FROM t") == "SELECT a AS b; ERROR(DESC FROM t) !! 1:12 Unexpected 'DESC'")
    #expect(read("SELECT 1 a SET b = 2 EXEC c", .sqlServer) == "SELECT 1 AS a; SET b = 2; CALL c()")
  }

  @Test("AC 3.1: an ErrorNode has the tokens, their range, what could stand there, and the message")
  func errorNodes() {
    let result = SqlParser().parse("SELECT 1 a b c;\nx y")
    let nodes = result.statements.compactMap { if case .error(let node) = $0 { node } else { nil } }
    #expect(nodes.map { $0.rawTokens.map(\.text) } == [["b", "c"], ["x", "y"]])
    #expect(nodes.map { [$0.range.start.offset, $0.range.end.offset] } == [[11, 14], [16, 19]])
    #expect(nodes.map(\.expectedKinds) == [[], ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP"]])
    #expect(nodes.map(\.diagnostic) == result.diagnostics.errors)
  }

  @Test("AC 3.1: a mistake in the same statement is why the rest does not fit")
  func restBehindAMistake() {
    #expect(read("SELECT (a b) c d e") == "SELECT (a) AS c; ERROR(d e) !! 1:11 Expected ')' before 'b'")
    #expect(read("SELECT (1 2; SELECT 3)") == "SELECT (1); ERROR(2); SELECT 3; ERROR()) !! 1:11 Expected ')' before '2'; 1:22 Unexpected ')'")
    #expect(mistakes("SELECT ;FROM a") == ["1:8 Expected an expression before ';'", "1:9 Unexpected 'FROM'"])
    #expect(mistakes("WITH a (b c, d) SELECT 1") == ["1:11 Expected ')' before 'c'", "1:17 Expected 'AS' before 'SELECT'"])
    let result = SqlParser().parse("SELECT (a b) = NULL c d") // The warning is not the reason.
    guard case .error(let node)? = result.statements.last else { Issue.record("no error"); return }
    #expect(result.diagnostics.map(\.severity) == [.error, .warning] && node.diagnostic == result.diagnostics.errors.first)
  }

  @Test("Two queries in a row need no semicolon")
  func withoutSemicolon() {
    #expect(read("SELECT 1 SELECT a FROM t DELETE FROM u") == "SELECT 1; SELECT a FROM t; DELETE FROM u")
  }

  // MARK: - One message for one mistake

  @Test("AC 3.2: a missing word or sign gives one message, and the rest is read as if it were there", arguments: [
    ("INSERT t VALUES (1)", "INSERT INTO t VALUES (1)", "1:8 Expected 'INTO' before 't'"),
    ("DELETE t WHERE a", "DELETE FROM t WHERE a", "1:8 Expected 'FROM' before 't'"),
    ("UPDATE t SET a 1, b = 2", "UPDATE t SET a = 1, b = 2", "1:16 Expected '=' before '1'"),
    ("SELECT a FROM t GROUP a", "SELECT a FROM t GROUP BY a", "1:23 Expected 'BY' before 'a'"),
    ("SELECT a FROM t LEFT u ON b", "SELECT a FROM t LEFT JOIN u ON b", "1:22 Expected 'JOIN' before 'u'"),
    ("SELECT a BETWEEN 1, 2", "SELECT {a BETWEEN 1 AND }, 2", "1:19 Expected 'AND' before ','"),
    ("SELECT CAST(a INT)", "SELECT CAST(a AS INT)", "1:15 Expected 'AS' before 'INT'"),
    ("SELECT CAST(a AS)", "SELECT CAST(a AS )", "1:17 Expected a type before ')'"),
    ("WITH a (SELECT 1) SELECT 2", "WITH a AS (SELECT 1) SELECT 2", "1:8 Expected 'AS' before '('"),
    ("WITH a AS NOT (SELECT 1) SELECT 2", "WITH a AS (SELECT 1) SELECT 2", "1:15 Expected 'MATERIALIZED' before '('"),
  ])
  func missingWords(source: String, tree: String, mistake: String) {
    #expect(read(source) == "\(tree) !! \(mistake)")
  }

  @Test("AC 3.1: a missing parenthesis", arguments: [
    ("SELECT f(a FROM t", "SELECT F(a) FROM t", "1:12 Expected ')' before 'FROM'"),
    ("SELECT (a + 1 FROM t", "SELECT ({a + 1}) FROM t", "1:15 Expected ')' before 'FROM'"),
    ("SELECT ((a) FROM t", "SELECT ((a)) FROM t", "1:13 Expected ')' before 'FROM'"),
    ("SELECT (1; SELECT 2", "SELECT (1); SELECT 2", "1:10 Expected ')' before ';'"),
    ("SELECT a IN 1 FROM t", "SELECT {a IN (1)} FROM t", "1:13 Expected '(' before '1'"),
    ("CREATE TABLE t a INT, b INT); SELECT 1", "CREATE TABLE t (a INT, b INT); SELECT 1", "1:16 Expected '(' before 'a'"),
    ("CREATE TABLE t a INT NOT NULL, b INT); SELECT 1", "CREATE TABLE t (a INT NOT NULL, b INT); SELECT 1", "1:16 Expected '(' before 'a'"),
    ("CREATE TABLE t (a INT, b INT; SELECT 1", "CREATE TABLE t (a INT, b INT); SELECT 1", "1:29 Expected ')' before ';'"),
    ("INSERT INTO t VALUES 1, 2) RETURNING a", "INSERT INTO t VALUES (1, 2) RETURNING a", "1:22 Expected '(' before '1'"),
  ])
  func missingParentheses(source: String, tree: String, mistake: String) {
    #expect(read(source) == "\(tree) !! \(mistake)")
  }

  @Test("AC 3.1: what does not fit in parentheses is left out, and the text behind them is read", arguments: [
    ("SELECT f(a b, c) + 1 AS d FROM t", "SELECT {F(a) + 1} AS d FROM t", "1:12 Expected ')' before 'b'"),
    ("SELECT (a b (c)) * 2, d", "SELECT {(a) * 2}, d", "1:11 Expected ')' before 'b'"),
    ("SELECT SUM(a b) OVER (ORDER BY c) FROM t", "SELECT SUM(a) OVER (ORDER BY c) FROM t", "1:14 Expected ')' before 'b'"),
    ("SELECT f(a b, 1) WITHIN GROUP (ORDER BY c) d FROM t", "SELECT F(a) WITHIN GROUP (ORDER BY c) AS d FROM t", "1:12 Expected ')' before 'b'"),
    ("SELECT f(a b) over FROM t", "SELECT F(a) AS over FROM t", "1:12 Expected ')' before 'b'"),
    ("SELECT ((a b) + 1) FROM t", "SELECT ({(a) + 1}) FROM t", "1:12 Expected ')' before 'b'"),
    ("SELECT (a b [1) + 2, c", "SELECT {(a) + 2}, c", "1:11 Expected ')' before 'b'"),
    ("SELECT a FROM t WHERE b IN (SELECT c FROM d e f) AND g", "SELECT a FROM t WHERE {{b IN (SELECT c FROM d AS e)} AND g}", "1:47 Expected ')' before 'f'"),
    ("INSERT INTO t (a b) VALUES (1)", "INSERT INTO t (a) VALUES (1)", "1:18 Expected ')' before 'b'"),
    ("CREATE TABLE t (a INT x y, b INT) SELECT 1", "CREATE TABLE t (a INT, b INT); SELECT 1", "1:23 Unexpected 'x'"),
  ])
  func misfitsInParentheses(source: String, tree: String, mistake: String) {
    #expect(read(source) == "\(tree) !! \(mistake)")
  }

  @Test("AC 2.2: a star is a whole column or argument, and no part of an expression", arguments: [
    ("SELECT a * * b FROM t", "SELECT {{a * } * b} FROM t", "1:12 Expected an expression before '*'"),
    ("SELECT NOT * FROM t", "SELECT {NOT { * }} FROM t", "1:12 Expected an expression before '*'"),
    ("SELECT (*) FROM t", "SELECT ({ * }) FROM t", "1:9 Expected an expression before '*'"),
    ("SELECT * + 1 FROM t", "SELECT *; ERROR(+ 1 FROM t)", "1:10 Unexpected '+'"),
    ("SELECT a WHERE b = *", "SELECT a WHERE {b = { * }}", "1:20 Expected an expression before '*'"),
  ])
  func stars(source: String, tree: String, mistake: String) {
    #expect(read(source) == "\(tree) !! \(mistake)")
    #expect(mistakes("SELECT *, a, t.*, COUNT(*), COUNT(ALL a), F(*, 1) FROM t; DELETE FROM t RETURNING *, a") == [])
  }

  @Test("AC 3.2: mistakes in different places give a message each")
  func severalMistakes() {
    #expect(mistakes("SELECT a +, f(b c), FROM t WHERE; UPDATE") == [
      "1:11 Expected an expression before ','", "1:17 Expected ')' before 'c'", "1:21 Expected an expression before 'FROM'",
      "1:33 Expected an expression before ';'", "1:41 Expected a table name",
    ])
  }

  @Test("AC 3.2: a long text is cut in the message")
  func longTexts() {
    #expect(mistakes("SELECT 1 a '\(String(repeating: "x", count: 40))'") == ["1:12 Unexpected ''\(String(repeating: "x", count: 29))…'"])
  }

  // MARK: - CASE

  @Test("CASE without all of its parts", arguments: [
    ("SELECT CASE END FROM t", "SELECT CASE END FROM t", "1:13 Expected 'WHEN' before 'END'"),
    ("SELECT CASE a END FROM t", "SELECT CASE a END FROM t", "1:15 Expected 'WHEN' before 'END'"),
    ("SELECT CASE WHEN a THEN END FROM t", "SELECT CASE WHEN a THEN  END FROM t", "1:25 Expected an expression before 'END'"),
    ("SELECT CASE WHEN a THEN 1 ELSE END FROM t", "SELECT CASE WHEN a THEN 1 ELSE  END FROM t", "1:32 Expected an expression before 'END'"),
    ("SELECT CASE WHEN a THEN 1 FROM t", "SELECT CASE WHEN a THEN 1 END FROM t", "1:27 Expected 'END' before 'FROM'"),
    ("SELECT CASE WHEN a 1 END FROM t", "SELECT CASE WHEN a THEN 1 END FROM t", "1:20 Expected 'THEN' before '1'"),
  ])
  func cases(source: String, tree: String, mistake: String) {
    #expect(read(source) == "\(tree) !! \(mistake)")
  }

  // MARK: - parseExpression

  @Test("parseExpression reads the whole text", arguments: [
    ("a b", "a", ["Unexpected 'b'"]), ("a, b", "a", ["Unexpected ','"]), ("a;", "a", ["Unexpected ';'"]),
    ("", "", ["Expected an expression"]), ("a +", "{a + }", ["Expected an expression"]), ("(a", "(a)", ["Expected ')'"]),
    ("a + 1", "{a + 1}", []), (".", "{ . }", ["Expected an expression before '.'"]), (". a", "{ . a}", ["Expected an expression before '.'"]),
  ])
  func expressions(source: String, tree: String, messages: [String]) {
    let result = SqlParser().parseExpression(source)
    #expect(result.expression.map(SqlText.expression) == tree)
    #expect(result.diagnostics.map(\.message) == messages)
  }

  @Test("AC 3.1: every sign and word can stand before any other one", arguments: [
    SqlDialect.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle,
  ])
  func pairs(dialect: SqlDialect) {
    let parts = [
      ".", ",", ";", "(", ")", "[", "]", "{", "}", ":", "::", "=", ":=", "<", ">", "!", "!=", "+", "-", "*", "/", "%", "|", "||", "&", "^", "~",
      "?", "@", "#", "$", "\\", "'", "\"", "`", "->", "--", "/*", "\n", "a", "1", "'b'", ":p", "@v",
      "SELECT", "FROM", "AS", "CASE", "WHEN", "END", "NOT", "IN", "IS", "WITH", "SET",
    ]
    let texts = parts + parts.flatMap { first in parts.flatMap { [first + $0, "\(first) \($0)"] } }
    let parser = SqlParser(dialect: dialect)
    let wrong = texts.filter { text in
      let mistakes = parser.parse(text).diagnostics.all + parser.parseExpression(text).diagnostics.all
      return mistakes.contains { $0.range.start.offset > $0.range.end.offset || $0.range.end.offset > text.utf8.count }
    }
    #expect(wrong == [])
  }
}
