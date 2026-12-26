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
  ])
  func queries(dialect: SqlDialect, source: String) {
    #expect(Self.mistakes(source, dialect, atLeast: 8) == [])
  }

  @Test("AC 1.2: a part that is missing lies inside too", arguments: [
    "SELECT a +  FROM t", "SELECT  FROM t", "SELECT a,  FROM t", "SELECT a FROM  WHERE b", "SELECT f(a,  ) + 1", "SELECT (a,  ), (  )", "SELECT a::  , b[  ]",
    "SELECT a IN (1,  ) AND  ", "SELECT a BETWEEN  AND  ", "SELECT a LIKE  ESCAPE  ", "SELECT a COLLATE  ", "SELECT CASE  WHEN  THEN  ELSE  END", "SELECT CAST(  AS  )",
    "SELECT SUM(a) OVER (ORDER BY  ROWS  )", "SELECT f(a ORDER BY  )", "SELECT f(a) FILTER (WHERE  )", "SELECT f(a AS  )", "SELECT (a).  ", "SELECT INTERVAL '1' + ",
    "SELECT a FROM t JOIN  ON  ", "SELECT a FROM t,  , (  ) JOIN  ", "SELECT a FROM f(  ) b(  ), LATERAL  (  )", "SELECT a FROM (t JOIN  ) JOIN  ON  ON  ",
    "SELECT TOP 5  INTO  FROM a START WITH  CONNECT BY  ", "SELECT a FETCH FIRST  ROWS  ", "(  )", "(SELECT a) LIMIT  ,  ", "WITH a AS (  ) (  ) UNION  ", "SELECT a FROM t ORDER BY  , b LIMIT  ", "SELECT a FROM t ORDER BY  DESC, b  ", "SELECT a UNION  ", "WITH  AS (  ) SELECT  ", "UPDATE t SET a =  WHERE  ",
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
