import ParserCore
import SqlParser
import Testing

/// Expressions. In the trees, an operator stands with its operands in `{}`.
@Suite("SQL expressions")
struct SqlExpressionTests {
  private static let dialects: [SqlDialect] = [.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle]

  // MARK: - Operators

  @Test("AC 2.2: the order of operators that all dialects share", arguments: dialects)
  func operators(dialect: SqlDialect) {
    for (source, tree) in [
      ("a + b * c - d / e % f", "{{a + {b * c}} - {{d / e} % f}}"),
      ("a OR b AND NOT c = d", "{a OR {b AND {NOT {c = d}}}}"),
      ("NOT a AND b", "{{NOT a} AND b}"),
      ("NOT NOT a", "{NOT {NOT a}}"),
      ("a = NOT b", "{a = {NOT b}}"),
      ("a + 1 < b * 2", "{{a + 1} < {b * 2}}"),
      ("a - - b", "{a - {- b}}"),
      ("a = b IS NULL", "{{a = b} IS NULL}"),
      ("a LIKE b = c", "{{a LIKE b} = c}"),
      ("a + 1 IN (1) = b", "{{{a + 1} IN (1)} = b}"),
      ("NOT a IN (1)", "{NOT {a IN (1)}}"),
      ("a BETWEEN 1 + 1 AND 2 * 2 AND b", "{{a BETWEEN {1 + 1} AND {2 * 2}} AND b}"),
      ("a NOT BETWEEN b AND c OR d", "{{a NOT BETWEEN b AND c} OR d}"),
      ("a LIKE b + c ESCAPE '!' AND d", "{{a LIKE {b + c} ESCAPE '!'} AND d}"),
      ("a == b", "{a = b}"),
      ("a -> 'b' ->> 'c' = 'd'", "{{{a -> 'b'} ->> 'c'} = 'd'}"),
      ("a::int + 1", "{CAST(a AS INT) + 1}"),
      ("a XOR b AND c OR d", "{{a XOR {b AND c}} OR d}"),
    ] {
      #expect(readExpression(source, dialect) == tree)
    }
  }

  @Test("AC 2.2: the order of operators that each dialect has its own", arguments: [
    (SqlDialect.ansi, "- a * b", "{{- a} * b}"), (.ansi, "+ a * b", "{{+ a} * b}"), (.ansi, "a || b + c", "{{a || b} + c}"), (.ansi, "a || b * c", "{a || {b * c}}"),
    (.oracle, "a - b || c", "{{a - b} || c}"),
    (.postgresql, "a || b + c", "{a || {b + c}}"), (.postgresql, "a || b < c", "{{a || b} < c}"), (.postgresql, "a || b LIKE c || d", "{{a || b} LIKE {c || d}}"),
    (.postgresql, "a ^ b * c", "{{a ^ b} * c}"), (.postgresql, "a * b ^ c", "{a * {b ^ c}}"), (.postgresql, "- a ^ 2", "{{- a} ^ 2}"),
    (.postgresql, "a & b | c # d << 1", "{{{{a & b} | c} # d} << 1}"), (.postgresql, "a & b + c", "{a & {b + c}}"),
    (.postgresql, "a ~ 'x' || 'y'", "{{a ~ 'x'} || 'y'}"), (.postgresql, "a !~* b AND c ~* d", "{{a !~* b} AND {c ~* d}}"),
    (.postgresql, "a @> b AND c <@ d", "{{a @> b} AND {c <@ d}}"), (.postgresql, "a ? 'b' AND a ?| c", "{{a ? 'b'} AND {a ?| c}}"),
    (.postgresql, "a #>> '{b}' = 'c' && d", "{{a #>> '{b}'} = {'c' && d}}"), (.postgresql, "a <-> b < 5", "{{a <-> b} < 5}"),
    (.postgresql, "|/ 25 + 1", "{|/ {25 + 1}}"), (.postgresql, "@ -5 = 5", "{{@ {- 5}} = 5}"), (.postgresql, "a = -1", "{a = {- 1}}"),
    (.postgresql, "a = b LIKE c", "{a = {b LIKE c}}"), (.postgresql, "a < b IN (c)", "{a < {b IN (c)}}"), (.postgresql, "a = b IS NULL", "{{a = b} IS NULL}"),
    (.postgresql, "~ a + b", "{~ {a + b}}"), (.mysql, "~ a + b", "{{~ a} + b}"), (.mysql, "a = b LIKE c", "{a = {b LIKE c}}"), (.mysql, "a = b < c", "{{a = b} < c}"),
    (.sqlite, "a = b LIKE c", "{{a = b} LIKE c}"), (.sqlite, "a = b < c", "{a = {b < c}}"), (.sqlite, "a BETWEEN b AND c < d", "{a BETWEEN b AND {c < d}}"),
    (.sqlite, "a IS TRUE + 1", "{a IS {TRUE + 1}}"), (.postgresql, "a AT TIME ZONE b COLLATE c", "{a AT TIME ZONE {b COLLATE c}}"),
    (.sqlite, "a || b * c", "{{a || b} * c}"), (.sqlite, "a -> b || c * d", "{{{a -> b} || c} * d}"), (.sqlite, "a & b + c | d << 1", "{{{a & {b + c}} | d} << 1}"),
    (.mysql, "a || b && c", "{a OR {b AND c}}"), (.mysql, "a | b & c << d + e", "{a | {b & {c << {d + e}}}}"),
    (.mysql, "a ^ b * c", "{{a ^ b} * c}"), (.mysql, "a <=> b AND c", "{{a <=> b} AND c}"), (.mysql, "!a = b", "{{! a} = b}"), (.mysql, "NOT a <=> b", "{NOT {a <=> b}}"),
    (.mysql, "@a := @a + 1", "{:a := {:a + 1}}"), (.mysql, "a := b := c OR d", "{a := {b := {c OR d}}}"), (.mysql, "a->'$.b' = 1", "{{a -> '$.b'} = 1}"),
    (.sqlServer, "a & b + c | d ^ e", "{{{{a & b} + c} | d} ^ e}"), (.sqlServer, "a & b * c", "{a & {b * c}}"), (.sqlServer, "@a += b * 2", "{:a += {b * 2}}"),
    (.oracle, "a ^= b AND c", "{{a != b} AND c}"), (.oracle, ":new.id = :old.id", "{{:new . id} = {:old . id}}"), (.mysql, "@@global.a + 1", "{{:@global . a} + 1}"),
    (.sqlServer, "- a * b", "{- {a * b}}"), (.sqlServer, "+ a * b", "{+ {a * b}}"), (.sqlServer, "- a + b", "{{- a} + b}"), (.sqlServer, "~ a * b", "{{~ a} * b}"),
    (.mysql, "a SOUNDS LIKE b OR 1 MEMBER OF (c)", "{{a SOUNDS LIKE b} OR {1 MEMBER OF (c)}}"), (.mysql, "BINARY a = b MOD c", "{{BINARY a} = {b MOD c}}"),
    (.ansi, "a MOD b * c", "{{a MOD b} * c}"), (.mysql, "a + b DIV c", "{a + {b DIV c}}"),
    (.sqlServer, "+ a * b", "{+ {a * b}}"), (.sqlServer, "a ^ b + c", "{{a ^ b} + c}"), (.sqlServer, "a << b + c", "{{a << b} + c}"), (.ansi, "a ^ b + c", "{a ^ {b + c}}"),
    (.sqlite, "a != b < c", "{a != {b < c}}"), (.ansi, "a != b < c", "{{a != b} < c}"), (.postgresql, "a -> b + c", "{a -> {b + c}}"),
    (.postgresql, "a + b OPERATOR(pg_catalog.~) c COLLATE d.default = e", "{{{a + b} OPERATOR(pg_catalog.~) {c COLLATE d.default}} = e}"),
    (.postgresql, "a operator (public.<=>) b", "{a OPERATOR(public.<=>) b}"), (.postgresql, "operator + operator", "{operator + operator}"),
    (.postgresql, "a !~ b AND c ?& d", "{{a !~ b} AND {c ?& d}}"), (.postgresql, "a ILIKE @ b", "{a ILIKE {@ b}}"), (.postgresql, "a = $1 + 1", "{a = {$1 + 1}}"),
  ])
  func operatorsOfADialect(dialect: SqlDialect, source: String, tree: String) {
    #expect(readExpression(source, dialect) == tree)
  }

  @Test("Words that are operators only between two operands", arguments: [
    ("SELECT a mod, b div FROM t", "SELECT a AS mod, b AS div FROM t"), ("SELECT a operator, b FROM t", "SELECT a AS operator, b FROM t"),
    ("SELECT mod, div, xor, glob, match, regexp, rlike, similar, at FROM t", "SELECT mod, div, xor, glob, match, regexp, rlike, similar, at FROM t"),
    ("SELECT a match, b glob, c regexp, d at FROM t", "SELECT a AS match, b AS glob, c AS regexp, d AS at FROM t"),
    ("SELECT mod(a, 2) MOD 2", "SELECT {MOD(a, 2) MOD 2}"),
    ("SELECT a mod\nSELECT 2", "SELECT a AS mod; SELECT 2"), ("SELECT a mod\nstart.b", "SELECT {a MOD start.b}"), ("SELECT a mod\nSHOW TABLES", "SELECT a AS mod; SHOW TABLES"),
    ("SELECT a xor, b overlaps, c sounds, d member, e against FROM t", "SELECT a AS xor, b AS overlaps, c AS sounds, d AS member, e AS against FROM t"),
    ("SELECT a XOR left(b, 1)", "SELECT {a XOR LEFT(b, 1)}"), ("SELECT next value, exists, cast FROM t", "SELECT next AS value, exists, cast FROM t"),
    ("SELECT mod mod mod FROM t", "SELECT {mod MOD mod} FROM t"),
    ("SELECT a FROM t mod WHERE b", "SELECT a FROM t AS mod WHERE b"),
  ])
  func operatorsOrNames(source: String, tree: String) {
    #expect(read(source) == tree)
  }

  // MARK: - Tests

  @Test("AC 2.2: IS, IN and the operators for patterns", arguments: [
    ("a IS NOT NULL AND b", "{{a IS NOT NULL} AND b}"), ("a IS TRUE", "{a IS TRUE}"), ("a IS NOT FALSE", "{a IS NOT FALSE}"),
    ("a IS UNKNOWN", "{a IS UNKNOWN}"), ("a IS NOT b + 1", "{a IS NOT {b + 1}}"),
    ("a IS TRUE = b", "{{a IS TRUE} = b}"), ("a IS NOT UNKNOWN + 1", "{{a IS NOT UNKNOWN} + 1}"), ("a IS DISTINCT FROM TRUE = b", "{a IS DISTINCT FROM {TRUE = b}}"),
    ("a IS DISTINCT FROM b AND c", "{{a IS DISTINCT FROM b} AND c}"), ("a IS NOT DISTINCT FROM b + 1", "{a IS NOT DISTINCT FROM {b + 1}}"),
    ("a ISNULL OR b NOTNULL", "{{a IS NULL} OR {b IS NOT NULL}}"), ("a NOT NULL AND b", "{{a IS NOT NULL} AND b}"),
    ("a IN ()", "{a IN ()}"), ("a NOT IN (1, 2)", "{a NOT IN (1, 2)}"), ("a IN (SELECT b)", "{a IN (SELECT b)}"),
    ("a IN t AND b NOT IN s.t", "{{a IN t} AND {b NOT IN s.t}}"), ("a IN ?", "{a IN ?}"), (#"a IN "t""#, "{a IN t}"), ("a IN $1", "{a IN $1}"), ("a IN :b", "{a IN :b}"),
    ("(a, b) IN ((1, 2), (3, 4))", "{ROW(a, b) IN (ROW(1, 2), ROW(3, 4))}"), ("(a, b) IN (SELECT 1, 2)", "{ROW(a, b) IN (SELECT 1, 2)}"),
    ("a ILIKE b ESCAPE '!'", "{a ILIKE b ESCAPE '!'}"), ("a NOT ILIKE b", "{a NOT ILIKE b}"),
    ("a SIMILAR TO b OR c", "{{a SIMILAR TO b} OR c}"), ("a NOT SIMILAR TO b ESCAPE c", "{a NOT SIMILAR TO b ESCAPE c}"),
    ("a GLOB 'x*'", "{a GLOB 'x*'}"), ("a NOT REGEXP b", "{a NOT REGEXP b}"), ("a RLIKE b", "{a RLIKE b}"), ("a MATCH b + c", "{a MATCH {b + c}}"),
    ("a LIKE ANY (ARRAY['x'])", "{a LIKE ANY(ARRAY['x'])}"),
    ("a = ANY (SELECT b)", "{a = ANY((SELECT b))}"), ("a > ALL (SELECT b) AND c = SOME (d)", "{{a > ALL((SELECT b))} AND {c = SOME(d)}}"),
    ("(a, b) OVERLAPS (c, d)", "{ROW(a, b) OVERLAPS ROW(c, d)}"),
    ("a COLLATE nocase < b", "{{a COLLATE nocase} < b}"), (#"a::text COLLATE "de_DE" || b"#, "{{CAST(a AS TEXT) COLLATE de_DE} || b}"),
    ("a AT TIME ZONE 'UTC' AT TIME ZONE b > c", "{{{a AT TIME ZONE 'UTC'} AT TIME ZONE b} > c}"),
    ("- a COLLATE b", "{{- a} COLLATE b}"),
  ])
  func tests(source: String, tree: String) {
    #expect(readExpression(source) == tree)
  }

  @Test("A default value ends before NOT NULL")
  func defaultValues() {
    #expect(read("CREATE TABLE t (a INT DEFAULT 1 NOT NULL, b INT DEFAULT -1 + 2 NULL, c INT DEFAULT f(1) UNIQUE)")
      == "CREATE TABLE t (a INT DEFAULT 1 NOT NULL, b INT DEFAULT {{- 1} + 2}, c INT DEFAULT F(1) UNIQUE)")
  }

  // MARK: - Behind an operand

  @Test("AC 2.2: elements of arrays, and parts of a value", arguments: [
    ("a[1]", "a[1]"), ("a.b[1][c + 1]", "a.b[1][{c + 1}]"), ("a[1:2]", "a[1:2]"), ("a[:2]", "a[:2]"), ("a[1:]", "a[1:]"), ("a[:]", "a[:]"), ("a[:f(b)]", "a[:F(b)]"),
    ("a[2:f(a, 1)]", "a[2:F(a, 1)]"), ("a[b : c]", "a[b:c]"), ("a[b:c]", "a[b:c]"), ("a[b:c + 1]", "a[b:{c + 1}]"), ("a[:b]", "a[:b]"), ("a[1] + 1", "{a[1] + 1}"), ("- a[1]", "{- a[1]}"),
    ("(a).b", "{(a) . b}"), ("(a).b.c", "{{(a) . b} . c}"), ("(a).*", "{(a) . *}"), ("f(a).b + 1", "{{F(a) . b} + 1}"), ("a[1].b", "{a[1] . b}"),
    ("(a).f(b)", "{(a) . F(b)}"), ("(ARRAY[1, 2])[1]", "(ARRAY[1, 2])[1]"), ("f(a)[1]", "F(a)[1]"),
  ])
  func postfixes(source: String, tree: String) {
    #expect(readExpression(source, .postgresql) == tree)
  }

  @Test("AC 2.2: casts", arguments: [
    ("a::int::text", "CAST(CAST(a AS INT) AS TEXT)"), ("-1::int", "{- CAST(1 AS INT)}"), ("(a + b)::int", "CAST(({a + b}) AS INT)"),
    ("a::numeric(10, 2) * 2", "{CAST(a AS NUMERIC(10,2)) * 2}"), ("a::double precision", "CAST(a AS DOUBLE PRECISION)"),
    ("a::timestamp with time zone", "CAST(a AS TIMESTAMP WITH TIME ZONE)"), ("a::time(3) without time zone", "CAST(a AS TIME(3) WITHOUT TIME ZONE)"),
    ("a::character varying(10)", "CAST(a AS CHARACTER VARYING(10))"), ("a::bit varying", "CAST(a AS BIT VARYING)"),
    ("a::int[]", "CAST(a AS INT[])"), ("a::int[3][]", "CAST(a AS INT[3][])"), ("(a::int[])[1]", "(CAST(a AS INT[]))[1]"),
    ("a::s.t", "CAST(a AS S.T)"), ("CAST(a AS s.t)", "CAST(a AS S.T)"), (#"a::"My Type""#, "CAST(a AS My Type)"), ("'1'::jsonb -> 'a'", "{CAST('1' AS JSONB) -> 'a'}"),
    ("a::interval day to second", "CAST(a AS INTERVAL DAY TO SECOND)"), ("a::timestamp with local time zone", "CAST(a AS TIMESTAMP WITH LOCAL TIME ZONE)"),
    ("a::timestamp AT TIME ZONE b", "{CAST(a AS TIMESTAMP) AT TIME ZONE b}"),
    ("a::national char(3)", "CAST(a AS NATIONAL CHAR(3))"), ("a::national character varying(10)", "CAST(a AS NATIONAL CHARACTER VARYING(10))"),
    ("CAST(a AS decimal(10, 2))", "CAST(a AS DECIMAL(10,2))"), ("CAST(a AS unsigned integer)", "CAST(a AS UNSIGNED INTEGER)"),
    ("CAST(a AS char(5) character set utf8mb4)", "CAST(a AS CHAR(5) CHARACTER SET UTF8MB4)"), ("CAST(a AS int[])", "CAST(a AS INT[])"),
    ("CAST(a AS timestamp(3) with time zone)", "CAST(a AS TIMESTAMP(3) WITH TIME ZONE)"), ("CAST(a AS varchar(max))", "CAST(a AS VARCHAR(MAX))"),
    ("CAST(a AS varchar2(10 char))", "CAST(a AS VARCHAR2(10 CHAR))"),
    ("TRY_CAST(a AS int)", "TRY_CAST(CAST(a AS INT))"), ("CONVERT(varchar(10), a, 120)", "CONVERT(VARCHAR(10), a, 120)"),
  ])
  func casts(source: String, tree: String) {
    #expect(readExpression(source, .postgresql) == tree)
  }

  @Test("What stands behind the type of a cast")
  func behindCasts() {
    #expect(read("SELECT a::int b, a::date time, a::double c, a::timestamp with FROM t", .postgresql)
      == "SELECT CAST(a AS INT) AS b, CAST(a AS DATE) AS time, CAST(a AS DOUBLE) AS c, CAST(a AS TIMESTAMP); ERROR(with FROM t) !! 1:58 Unexpected 'with'")
    #expect(read("SELECT a::int IS NULL FROM t WHERE b::date BETWEEN c AND d", .postgresql)
      == "SELECT {CAST(a AS INT) IS NULL} FROM t WHERE {CAST(b AS DATE) BETWEEN c AND d}")
  }

  // MARK: - Literals

  @Test("AC 2.2: bytes, bits, and texts with a type", arguments: dialects)
  func literals(dialect: SqlDialect) {
    #expect(readExpression("0xFF + X'0a'", dialect) == "{0xFF + X'0a'}")
    #expect(readExpression("B'101' | 0b1", dialect) == "{B'101' | 0b1}")
    #expect(readExpression("DATE '2020-01-01' < TIMESTAMP '2020-01-01 10:00'", dialect)
      == "{CAST('2020-01-01' AS DATE) < CAST('2020-01-01 10:00' AS TIMESTAMP)}")
    #expect(readExpression("TIME WITH TIME ZONE '10:00+01'", dialect) == "CAST('10:00+01' AS TIME WITH TIME ZONE)")
    #expect(readExpression("TIME(3) '10:00:00.123'", dialect) == "CAST('10:00:00.123' AS TIME(3))")
    #expect(read("SELECT DATE(a) 'b', TIME(CAST(a AS date)) 'c'", dialect).hasPrefix("SELECT DATE(a) AS b, TIME(CAST(a AS DATE)) AS c"))
    #expect(read("SELECT date, time a FROM t", dialect) == "SELECT date, time AS a FROM t")
  }

  @Test("In PostgreSQL any type can stand before a text, and in MySQL its alphabet")
  func typedTexts() {
    #expect(readExpression("jsonb '{}' -> 'a'", .postgresql) == "{CAST('{}' AS JSONB) -> 'a'}")
    #expect(readExpression("double precision '1'", .postgresql) == "CAST('1' AS DOUBLE PRECISION)")
    #expect(read("SELECT SELECT 'a'", .postgresql) == "SELECT ; SELECT 'a' !! 1:8 Expected an expression before 'SELECT'")
    #expect(readExpression("interval(3) '1 day'", .postgresql) == "CAST('1 day' AS INTERVAL(3))")
    #expect(readExpression("_utf8mb4 'x' = a", .mysql) == "{CAST('x' AS _UTF8MB4) = a}")
    #expect(read("SELECT a 'x' FROM t", .mysql) == "SELECT a AS x FROM t")
    #expect(read("SELECT a 'x' FROM t", .sqlite) == "SELECT a AS x FROM t")
  }

  @Test("Texts in a row are one text, if the dialect says so", arguments: [
    (SqlDialect.ansi, "SELECT 'a'\n 'b' -- c\n'd'", "SELECT 'abd'"), (.postgresql, "SELECT 'a'\n'b' FROM t", "SELECT 'ab' FROM t"),
    (.ansi, "SELECT 'a' 'b'", "SELECT 'a' AS b"), (.mysql, "SELECT 'a' 'b' \"c\"", "SELECT 'abc'"),
    (.sqlite, "SELECT 'a'\n'b'", "SELECT 'a' AS b"), (.sqlServer, "SELECT 'a'\n'b'", "SELECT 'a' AS b"),
  ])
  func textsInARow(dialect: SqlDialect, source: String, tree: String) {
    #expect(read(source, dialect) == tree)
  }

  @Test("AC 2.2: intervals", arguments: [
    ("INTERVAL '1 day'", "INTERVAL '1 day'"), ("INTERVAL '1' DAY", "INTERVAL '1' DAY"), ("a + INTERVAL 1 DAY - b", "{{a + INTERVAL 1 DAY} - b}"),
    ("INTERVAL '1-2' YEAR TO MONTH", "INTERVAL '1-2' YEAR TO MONTH"), ("INTERVAL '4 5:12' DAY(2) TO SECOND(3)", "INTERVAL '4 5:12' DAY(2) TO SECOND(3)"),
    ("INTERVAL a + 1 HOUR", "INTERVAL {a + 1} HOUR"), ("INTERVAL -1 minute", "INTERVAL {- 1} MINUTE"), ("INTERVAL (a) SECOND", "INTERVAL (a) SECOND"),
    ("INTERVAL '1:1' MINUTE_SECOND", "INTERVAL '1:1' MINUTE_SECOND"), ("INTERVAL ? DAY", "INTERVAL ? DAY"), ("INTERVAL NULL DAY", "INTERVAL NULL DAY"),
    ("interval - INTERVAL '1' YEAR", "{interval - INTERVAL '1' YEAR}"), ("INTERVAL a.b week", "INTERVAL a.b WEEK"),
    ("INTERVAL '1 day' + b", "{INTERVAL '1 day' + b}"), ("INTERVAL '1' + b", "{INTERVAL '1' + b}"),
    ("INTERVAL(1, 2, 3)", "INTERVAL(1, 2, 3)"), ("interval + 1", "{interval + 1}"), ("(SELECT INTERVAL '1' DAY to FROM a)", "(SELECT INTERVAL '1' DAY AS to FROM a)"),
    ("DATE_ADD(a, INTERVAL 1 MONTH)", "DATE_ADD(a, INTERVAL 1 MONTH)"),
  ])
  func intervals(source: String, tree: String) {
    #expect(readExpression(source) == tree)
    #expect(readExpression(source, .mysql) == tree)
  }

  @Test("AC 2.2: INTERVAL is a name if no unit belongs to what follows", arguments: [
    ("SELECT interval - day, interval = a day FROM t", "SELECT {interval - day}, {interval = a} AS day FROM t"), ("SELECT interval + a b FROM t", "SELECT {interval + a} AS b FROM t"),
    ("SELECT interval + a, b day FROM t", "SELECT {interval + a}, b AS day FROM t"), ("SELECT (interval + a) + b day FROM t", "SELECT {({interval + a}) + b} AS day FROM t"),
    ("SELECT c[interval + a] + b day FROM t", "SELECT {c[{interval + a}] + b} AS day FROM t"), ("SELECT interval + 1; USE day", "SELECT {interval + 1}; USE day"),
  ])
  func intervalWithoutAUnit(source: String, tree: String) {
    #expect(read(source) == tree)
  }

  @Test("AC 2.2: a value with a unit is no interval in every dialect", arguments: [SqlDialect.oracle, .postgresql, .sqlite, .sqlServer])
  func intervalAsAName(dialect: SqlDialect) {
    #expect(read("SELECT interval + a year, interval '1' day", dialect) == "SELECT {interval + a} AS year, INTERVAL '1' DAY")
  }

  @Test("AC 2.2: rows and arrays", arguments: [
    ("(a, b) = (1, 'x')", "{ROW(a, b) = ROW(1, 'x')}"), ("ROW(a, b)", "ROW(a, b)"), ("ROW(a)", "ROW(a)"), ("ROW()", "ROW()"), ("(a)", "(a)"),
    ("((a, b), c)", "ROW(ROW(a, b), c)"), ("((a), b)", "ROW((a), b)"), ("((a) + 1, b)", "ROW({(a) + 1}, b)"), ("(((a, b)))", "((ROW(a, b)))"),
    ("ARRAY[1, a + 2]", "ARRAY[1, {a + 2}]"), ("ARRAY[[1, 2], [3]]", "ARRAY[ARRAY[1, 2], ARRAY[3]]"), ("ARRAY[]::int[]", "CAST(ARRAY[] AS INT[])"),
    ("ARRAY(SELECT a FROM t)", "ARRAY((SELECT a FROM t))"), ("ARRAY[1] || 2", "{ARRAY[1] || 2}"), ("[1, 2]", "ARRAY[1, 2]"),
  ])
  func rowsAndArrays(source: String, tree: String) {
    #expect(readExpression(source, .postgresql) == tree)
  }

  @Test("AC 2.2: ROW and the words behind a call have cases of their own only if they mean something")
  func ownCases() {
    guard case .row(let items, _)? = SqlParser().parseExpression("ROW(a)").expression else { Issue.record("no row"); return }
    #expect(items.count == 1)
    guard case .select(let node)? = SqlParser().parse("SELECT COUNT(*) over, F(a) filter").statements.first,
      case .expr(.aggregate, alias: "over")? = node.columns.first, case .expr(.functionCall, alias: "filter")? = node.columns.last
    else { Issue.record("a call with options, but there are none"); return }
  }

  // MARK: - Calls

  @Test("AC 2.2: calls with words between the arguments", arguments: [
    ("EXTRACT(YEAR FROM a.b)", "EXTRACT(YEAR, {FROM a.b})"), ("EXTRACT('year' FROM a)", "EXTRACT('year', {FROM a})"),
    ("SUBSTRING(a FROM 2 FOR 3)", "SUBSTRING(a, {FROM 2}, {FOR 3})"), ("SUBSTRING(a FOR 3)", "SUBSTRING(a, {FOR 3})"), ("SUBSTRING(a, 2, 3)", "SUBSTRING(a, 2, 3)"),
    ("TRIM(BOTH 'x' FROM a)", "TRIM({BOTH 'x'}, {FROM a})"), ("TRIM(LEADING FROM a)", "TRIM(LEADING, {FROM a})"), ("TRIM('x' FROM a)", "TRIM('x', {FROM a})"),
    ("TRIM(TRAILING b FROM a)", "TRIM({TRAILING b}, {FROM a})"), ("TRIM(a)", "TRIM(a)"),
    ("POSITION('a' IN b)", "POSITION({'a' IN b})"), ("POSITION('a' IN 'b')", "POSITION({'a' IN 'b'})"), ("POSITION('a' IN CAST(b AS text))", "POSITION({'a' IN CAST(b AS TEXT)})"),
    ("OVERLAY(a PLACING b FROM 1 FOR 2)", "OVERLAY(a, {PLACING b}, {FROM 1}, {FOR 2})"),
    ("CONVERT(a USING utf8mb4)", "CONVERT(a, {USING utf8mb4})"), ("CONVERT(binary(16), a)", "CONVERT(BINARY(16), a)"),
    ("f(+1)", "F({+ 1})"), ("f(a => 1, b := 2)", "F({a => 1}, {b := 2})"), (#"f(from => a OR g("B" => 2 + 3), 4)"#, "F({from => {a OR G({B => {2 + 3}})}}, 4)"), ("f(VARIADIC a)", "F({VARIADIC a})"), ("f(BULK 'a', b = 'c')", "F({BULK 'a'}, {b = 'c'})"), ("f(*)", "F(*)"), ("COUNT(ALL a)", "COUNT(a)"),
    ("xmlforest(a AS b, c)", "XMLFOREST(a AS b, c)"), ("f((SELECT 1), 2)", "F((SELECT 1), 2)"), ("CURSOR(SELECT 1)", "CURSOR((SELECT 1))"),
    ("MULTISET(SELECT 1)", "MULTISET((SELECT 1))"), ("JSON_ARRAY(SELECT 1)", "JSON_ARRAY((SELECT 1))"), ("UNIQUE (SELECT 1)", "UNIQUE((SELECT 1))"),
    ("GREATEST(VALUES(a), VALUES(b))", "GREATEST(VALUES(a), VALUES(b))"),
    ("NOT EXISTS (SELECT 1)", "{NOT EXISTS (SELECT 1)}"), ("PRIOR a = b", "{{PRIOR a} = b}"), ("BINARY 'a' = b", "{{BINARY 'a'} = b}"),
    ("NEXT VALUE FOR s.a + 1", "{{NEXT VALUE FOR s.a} + 1}"), ("PARSE('1' AS decimal(4, 2) USING 'de')", "PARSE(CAST('1' AS DECIMAL(4,2)), {USING 'de'})"),
    ("MATCH (a, b) AGAINST ('x y' IN BOOLEAN MODE) > 0", "{{MATCH(a, b) AGAINST IN BOOLEAN MODE 'x y'} > 0}"), ("MATCH (a) AGAINST ('x')", "{MATCH(a) AGAINST 'x'}"),
    ("prior + binary", "{prior + binary}"), ("CONNECT_BY_ROOT a.b", "{CONNECT_BY_ROOT a.b}"),
  ])
  func calls(source: String, tree: String) {
    #expect(readExpression(source) == tree)
  }

  @Test("AC 2.2: order, separator, filter and nulls of a call", arguments: [
    ("STRING_AGG(DISTINCT a, ',' ORDER BY b DESC NULLS LAST, c)", "STRING_AGG(DISTINCT a, ',' ORDER BY b DESC NULLS LAST, c)"),
    ("GROUP_CONCAT(a ORDER BY b SEPARATOR ';')", "GROUP_CONCAT(a ORDER BY b SEPARATOR ';')"), ("GROUP_CONCAT(a SEPARATOR ';')", "GROUP_CONCAT(a SEPARATOR ';')"),
    ("LISTAGG(a, ',') WITHIN GROUP (ORDER BY b) + 1", "{LISTAGG(a, ',') WITHIN GROUP (ORDER BY b) + 1}"),
    ("COUNT(*) FILTER (WHERE a > 1)", "COUNT(*) FILTER (WHERE {a > 1})"),
    ("COUNT(*) FILTER (WHERE a) OVER (ORDER BY b)", "COUNT(*) FILTER (WHERE a) OVER (ORDER BY b)"),
    ("LAG(a) IGNORE NULLS OVER (ORDER BY b)", "LAG(a) IGNORE NULLS OVER (ORDER BY b)"), ("LAG(a RESPECT NULLS) OVER w", "LAG(a) RESPECT NULLS OVER (w)"),
    ("LAST_VALUE(a IGNORE NULLS)", "LAST_VALUE(a) IGNORE NULLS"),
  ])
  func options(source: String, tree: String) {
    #expect(readExpression(source) == tree)
  }

  @Test("AC 2.2: windows", arguments: [
    ("ROW_NUMBER() OVER ()", "ROW_NUMBER() OVER ()"), ("SUM(a) OVER w", "SUM(a) OVER (w)"), ("SUM(a) OVER (w ORDER BY b)", "SUM(a) OVER (w ORDER BY b)"),
    ("RANK() OVER (PARTITION BY a, b + 1 ORDER BY c DESC NULLS FIRST, d) = 1", "{RANK() OVER (PARTITION BY a, {b + 1} ORDER BY c DESC NULLS FIRST, d) = 1}"),
    ("SUM(a) OVER (ROWS UNBOUNDED PRECEDING)", "SUM(a) OVER (ROWS UNBOUNDED PRECEDING)"),
    ("SUM(a) OVER (ORDER BY b ROWS BETWEEN 1 + 1 PRECEDING AND CURRENT ROW)", "SUM(a) OVER (ORDER BY b ROWS BETWEEN {1 + 1} PRECEDING AND CURRENT ROW)"),
    ("SUM(a) OVER (RANGE BETWEEN INTERVAL '1' DAY PRECEDING AND UNBOUNDED FOLLOWING)",
      "SUM(a) OVER (RANGE BETWEEN INTERVAL '1' DAY PRECEDING AND UNBOUNDED FOLLOWING)"),
    ("SUM(a) OVER (GROUPS BETWEEN CURRENT ROW AND 2 FOLLOWING EXCLUDE CURRENT ROW)",
      "SUM(a) OVER (GROUPS BETWEEN CURRENT ROW AND 2 FOLLOWING EXCLUDE CURRENT ROW)"),
    ("SUM(a) OVER (ROWS 1 PRECEDING EXCLUDE NO OTHERS)", "SUM(a) OVER (ROWS 1 PRECEDING EXCLUDE NO OTHERS)"),
    ("SUM(a) OVER (ROWS CURRENT ROW EXCLUDE GROUP)", "SUM(a) OVER (ROWS CURRENT ROW EXCLUDE GROUP)"),
    ("SUM(a) OVER (ROWS CURRENT ROW EXCLUDE TIES)", "SUM(a) OVER (ROWS CURRENT ROW EXCLUDE TIES)"),
    ("SUM(a) OVER (partition)", "SUM(a) OVER (partition)"),
  ])
  func windows(source: String, tree: String) {
    #expect(readExpression(source) == tree)
  }

  @Test("AC 2.2: windows with a name, and words that are names without what follows", arguments: [
    ("SELECT SUM(a) OVER w total FROM t WINDOW w AS (PARTITION BY a), v AS (w ORDER BY b) ORDER BY c",
      "SELECT SUM(a) OVER (w) AS total FROM t WINDOW w AS (PARTITION BY a), v AS (w ORDER BY b) ORDER BY c"),
    ("SELECT SUM(a) OVER (ORDER BY b) AS c, d FROM t", "SELECT SUM(a) OVER (ORDER BY b) AS c, d FROM t"),
    ("SELECT SUM(a) OVER w ORDER BY b", "SELECT SUM(a) OVER (w) ORDER BY b"), ("SELECT f(a ORDER BY b) c GROUP BY d", "SELECT F(a ORDER BY b) AS c GROUP BY d"),
    ("SELECT a FROM t ORDER BY MAX(a ORDER BY b) DESC NULLS LAST", "SELECT a FROM t ORDER BY MAX(a ORDER BY b) DESC NULLS LAST"),
    ("SELECT over, filter, partition, rows, within, a filter FROM t", "SELECT over, filter, partition, rows, within, a AS filter FROM t"),
    ("SELECT COUNT(*) over, COUNT(*) filter, COUNT(*) within, COUNT(*) ignore FROM t window",
      "SELECT COUNT(*) AS over, COUNT(*) AS filter, COUNT(*) AS within, COUNT(*) AS ignore FROM t AS window"),
  ])
  func namedWindows(source: String, tree: String) {
    #expect(read(source) == tree)
  }

  // MARK: - Hints

  @Test("AC-EDG-010: a comparison with NULL is never true", arguments: [
    ("a = NULL", "{a = NULL}", "1:3 '= NULL' is never true; use 'IS NULL'"), ("NULL = a", "{NULL = a}", "1:6 '= NULL' is never true; use 'IS NULL'"),
    ("a <> NULL AND b", "{{a != NULL} AND b}", "1:3 '<> NULL' is never true; use 'IS NOT NULL'"),
  ])
  func nullComparisons(source: String, tree: String, warning: String) {
    #expect(readExpression(source) == "\(tree) !! \(warning)")
    let result = SqlParser().parseExpression(source)
    #expect(result.diagnostics.map(\.severity) == [.warning] && result.diagnostics.map(\.code) == [SqlDiagnosticCode.nullComparisonWarning.rawValue])
  }

  @Test("AC-EDG-010: these set a value or are true for NULL")
  func noNullComparisons() {
    #expect(readExpression("a <=> NULL", .mysql) == "{a <=> NULL}")
    #expect(readExpression("@a = NULL", .sqlServer) == "{:a = NULL}")
    #expect(read("UPDATE t SET a = NULL") == "UPDATE t SET a = NULL")
    #expect(readExpression("a < NULL + 1") == "{a < {NULL + 1}}")
  }

  @Test("RQ-8: old signs give a warning")
  func deprecatedSigns() {
    #expect(readExpression("a.b = c.d(+) AND e", .oracle) == "{{a.b = {(+) c.d}} AND e} !! 1:10 '(+)' is deprecated; use 'LEFT OUTER JOIN'")
    #expect(readExpression("a !< b", .sqlServer) == "{a !< b} !! 1:3 '!<' is deprecated; use '>='")
    #expect(readExpression("a !> b", .sqlServer) == "{a !> b} !! 1:3 '!>' is deprecated; use '<='")
    #expect(SqlParser(dialect: .oracle).parseExpression("a(+)").diagnostics.map(\.code) == [SqlDiagnosticCode.deprecatedSyntax.rawValue])
  }

  @Test("AC 2.1: a procedure has the arguments of a function")
  func argumentsOfProcedures() {
    #expect(read("CALL a(b => 1, (SELECT 2)); CALL c()", .postgresql) == "CALL a({b => 1}, (SELECT 2)); CALL c()")
  }

  // MARK: - Mistakes

  @Test("AC 3.2: one message for a mistake inside of an expression", arguments: [
    ("a => 1", "a", "1:3 Unexpected '=>'"), ("f((a => 1), b)", "F((a), b)", "1:6 Expected ')' before '=>'"), ("f(1 => 2)", "F(1)", "1:5 Expected ')' before '=>'"),
    ("a::", "CAST(a AS )", "1:4 Expected a type"), ("a[1", "a[1]", "1:4 Expected ']'"), ("a[]", "a[]", "1:3 Expected an expression before ']'"),
    ("a[1 2] + 1", "{a[1] + 1}", "1:5 Expected ']' before '2'"), ("ARRAY[1, ]", "ARRAY[1, ]", "1:10 Expected an expression before ']'"), ("ARRAY[1", "ARRAY[1]", "1:8 Expected ']'"),
    ("(a, )", "ROW(a, )", "1:5 Expected an expression before ')'"), ("()", "()", "1:2 Expected an expression before ')'"), ("(a, b", "ROW(a, b)", "1:6 Expected ')'"),
    ("a IS", "{a IS }", "1:5 Expected an expression"), ("a IS DISTINCT b", "{a IS }", "1:6 Expected an expression before 'DISTINCT'"), ("a NOT b", "a", "1:3 Unexpected 'NOT'"),
    ("a COLLATE", "{a COLLATE }", "1:10 Expected a name"), ("a SIMILAR b", "a", "1:3 Unexpected 'SIMILAR'"),
    ("(a).", "{(a) . }", "1:5 Expected a name behind '.'"), ("f(a FROM)", "F(a, {FROM })", "1:9 Expected an expression before ')'"),
    ("SUM(a) OVER (PARTITION a)", "SUM(a) OVER (PARTITION BY a)", "1:24 Expected 'BY' before 'a'"), ("SUM(a) OVER (ORDER a)", "SUM(a) OVER (ORDER BY a)", "1:20 Expected 'BY' before 'a'"),
    ("SUM(a) OVER (ROWS 1)", "SUM(a) OVER (ROWS 1 PRECEDING)", "1:20 Expected 'PRECEDING' before ')'"),
    ("SUM(a) OVER (ROWS BETWEEN 1 PRECEDING)", "SUM(a) OVER (ROWS BETWEEN 1 PRECEDING AND CURRENT ROW)", "1:38 Expected 'AND' before ')'"),
    ("SUM(a) OVER (ROWS CURRENT ROW EXCLUDE b)", "SUM(a) OVER (ROWS CURRENT ROW)", "1:39 Expected 'CURRENT ROW', 'GROUP', 'TIES' or 'NO OTHERS' before 'b'"),
    ("COUNT(*) FILTER (a) + 1", "{COUNT(*) FILTER (WHERE a) + 1}", "1:18 Expected 'WHERE' before 'a'"),
    ("LISTAGG(a) WITHIN GROUP (b)", "LISTAGG(a) WITHIN GROUP (ORDER BY b)", "1:26 Expected 'ORDER' before 'b'"),
    ("CAST(a AS int b, c) + 1", "{CAST(a AS INT B) + 1}", "1:16 Expected ')' before ','"),
    ("a::s.", "{CAST(a AS S) . }", "1:6 Expected a name behind '.'"), ("a::int(3)(4)", "CAST(a AS INT(3))", "1:10 Unexpected '('"),
    ("(a[1) + 1", "{(a[1]) + 1}", "1:5 Expected ']' before ')'"), ("(a]) + 1", "{(a) + 1}", "1:3 Expected ')' before ']'"),
    ("(a IN 1) + 2", "{({a IN (1)}) + 2}", "1:7 Expected '(' before '1'"), ("f(a, +)", "F(a, {+ })", "1:7 Expected an expression before ')'"),
    ("f(SELECT a)", "F((SELECT a))", "1:3 Expected an expression before 'SELECT'"), ("f(1, WITH a AS (SELECT 1) SELECT 2)", "F(1, (WITH a AS (SELECT 1) SELECT 2))", "1:6 Expected an expression before 'WITH'"),
    ("a::numeric(10 2)", "CAST(a AS NUMERIC(10 2))", "1:15 Expected ',' before '2'"), ("CAST(a AS enum('b' 'c'))", "CAST(a AS ENUM('b''c'))", "1:20 Expected ',' before ''c''"),
    ("a > ALL b", "{a > }", "1:5 Expected an expression before 'ALL'"),
  ])
  func mistakes(source: String, tree: String, mistake: String) {
    #expect(readExpression(source, .postgresql) == "\(tree) !! \(mistake)")
  }

  @Test("AC 3.2: signs and words that fit nowhere", arguments: [
    (SqlDialect.ansi, "a + << b", "{{a + } << b} !! 1:5 Expected an expression before '<<'"), (.postgresql, "a + : b", "{a + } !! 1:5 Expected an expression before ':'"),
    (.postgresql, "a + := b", "{{a + } := b} !! 1:5 Expected an expression before ':='"), (.ansi, "a ? b", "a !! 1:3 Unexpected '?'"), (.postgresql, "a ?", "a !! 1:3 Unexpected '?'"),
    (.mysql, "a ! b", "a !! 1:3 Unexpected '!'"), (.ansi, "a mod << b", "a !! 1:3 Unexpected 'mod'"), (.ansi, "a NOT NOT LIKE b", "a !! 1:3 Unexpected 'NOT'"),
    (.ansi, "a NOT AND b", "a !! 1:3 Unexpected 'NOT'"), (.oracle, "a mod(b, 2)", "a !! 1:3 Unexpected 'mod'"), (.postgresql, "a div b", "a !! 1:3 Unexpected 'div'"),
    (.ansi, "'a'.b", "'a' !! 1:4 Unexpected '.'"), (.ansi, "1 .b", "1 !! 1:3 Unexpected '.'"), (.ansi, "1.5 .b", "1.5 !! 1:5 Unexpected '.'"),
    (.ansi, "0xFF.b", "0xFF !! 1:5 Unexpected '.'"), (.ansi, "B'1'.b", "B'1' !! 1:5 Unexpected '.'"),
    (.ansi, "like = 1", "{{ LIKE } = 1} !! 1:1 Expected an expression before 'like'"),
    (.sqlite, "LIKE 'x%'", "{ LIKE 'x%'} !! 1:1 Expected an expression before 'LIKE'"), (.sqlite, "a AND LIKE 'x%'", "{a AND { LIKE 'x%'}} !! 1:7 Expected an expression before 'LIKE'"),
  ])
  func misfits(dialect: SqlDialect, source: String, tree: String) {
    #expect(readExpression(source, dialect) == tree)
  }
}
