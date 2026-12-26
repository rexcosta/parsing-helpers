import Testing
import ParserCore
import SqlParser

/// The tokens that only some dialects have.
@Suite("SQL tokens")
struct SqlTokenTests {
  private static let dialects: [SqlDialect] = [.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle]

  private func kinds(_ source: String, _ dialect: SqlDialect) -> [SqlTokenKind] {
    SqlParser(dialect: dialect).tokenize(source).map(\.kind).dropLast() // without the end
  }
  private func string(_ source: String, _ dialect: SqlDialect) -> String? {
    if case .stringLiteral(let text)? = kinds(source, dialect).first { text } else { nil }
  }

  // MARK: - Texts

  @Test("AC 1.4: double quotes hold a text in MySQL, and a name in all other dialects", arguments: dialects)
  func doubleQuotes(dialect: SqlDialect) {
    #expect(kinds(#""it's" "a""b""#, dialect) == (dialect == .mysql
      ? [.stringLiteral("it's"), .stringLiteral("a\"b")]
      : [.quotedIdentifier("it's"), .quotedIdentifier("a\"b")]))
    #expect(string(#"'say ""x""'"#, dialect) == #"say ""x"""#)
  }

  @Test("AC 1.4: escapes in MySQL", arguments: [
    (#"\'"#, "'"), (#"\""#, "\""), (#"\\"#, "\\"), (#"\0"#, "\0"), (#"\b"#, "\u{8}"), (#"\n"#, "\n"), (#"\r"#, "\r"), (#"\t"#, "\t"),
    (#"\Z"#, "\u{1A}"), (#"\%"#, #"\%"#), (#"\_"#, #"\_"#), (#"\d"#, "d"), (#"\é"#, "é"), ("\\\n", "\n"),
  ])
  func mysqlEscapes(escape: String, character: String) {
    #expect(string("'é\(escape)-'", .mysql) == "é\(character)-")
    #expect(string("\"é\(escape)-\"", .mysql) == "é\(character)-")
  }

  @Test("AC 1.4: escapes in PostgreSQL, only behind an E", arguments: [
    (#"\'"#, "'"), (#"\\"#, "\\"), (#"\b"#, "\u{8}"), (#"\f"#, "\u{C}"), (#"\n"#, "\n"), (#"\r"#, "\r"), (#"\t"#, "\t"), (#"\d"#, "d"),
    (#"\é"#, "é"), (#"\x41"#, "A"), (#"\xc3\xA9"#, "é"), (#"\101"#, "A"), (#"\0601"#, "01"), (#"\u00e9"#, "é"), (#"\U0001F600"#, "😀"), (#"\x-"#, "x-"),
    (#"\7"#, "\u{7}"), (#"\18"#, "\u{1}8"), (#"\u0041\u0042"#, "AB"), (#"\ud83d\ude00"#, "😀"),
  ])
  func postgresEscapes(escape: String, character: String) {
    #expect(string("E'é\(escape)-'", .postgresql) == "é\(character)-")
    if escape != #"\'"# { #expect(string("'é\(escape)-'", .postgresql) == "é\(escape)-") }
  }

  @Test("AC 1.4: a code that is no character stays as it is, with an error", arguments: [
    #"\u12"#, #"\ud83d"#, #"\U00110000"#, #"\xff"#, #"\ud83d\u0041"#, #"\ud83d\u12"#, #"\ud83dxude00"#, #"\ud83d\\de00"#,
  ])
  func invalidEscapes(escape: String) {
    let result = SqlParser(dialect: .postgresql).parseExpression("E'é\(escape)-'")
    guard case .stringLiteral(let text, _)? = result.expression else { Issue.record("no text"); return }
    #expect(text == "é\(escape)-")
    #expect(result.diagnostics.map(\.code) == [SqlDiagnosticCode.invalidEscapeSequence.rawValue])
  }

  @Test("AC 1.4: N stands before a text in any dialect", arguments: dialects)
  func nationalText(dialect: SqlDialect) {
    #expect(kinds("N'é''s' n'x' N 'y' n", dialect) == [
      .stringLiteral("é's"), .stringLiteral("x"), .identifier("N"), .stringLiteral("y"), .identifier("n"),
    ])
  }

  @Test("AC 1.4: U& with the codes of characters", arguments: [SqlDialect.ansi, .postgresql])
  func unicodeTexts(dialect: SqlDialect) {
    #expect(kinds(#"U&'d\0061t\+01F600 it''s \\' u&"\00e9""b" U & 'x'"#, dialect) == [
      .stringLiteral(#"dat😀 it's \"#), .quotedIdentifier("é\"b"), .identifier("U"), .bitwiseAnd, .stringLiteral("x"),
    ])
    let result = SqlParser(dialect: dialect).parseExpression(#"U&'a\00g0'"#)
    #expect(result.expression.map(SqlText.expression) == #"'a\00g0'"#)
    #expect(result.diagnostics.map(\.code) == [SqlDiagnosticCode.invalidEscapeSequence.rawValue])
    #expect(SqlParser(dialect: dialect).parseExpression(#"U&'\0061'"#).diagnostics.isEmpty)
    #expect(SqlParser(dialect: dialect).parseExpression("U&\"a").diagnostics.map(\.code) == [SqlDiagnosticCode.unterminatedQuotedIdentifier.rawValue])
    #expect(kinds("U&'x'", .mysql) == [.identifier("U"), .bitwiseAnd, .stringLiteral("x")])
  }

  @Test("AC 1.4: Oracle takes any quotes behind a Q", arguments: [
    "q'[it's]'", "Q'{it's}'", "q'(it's)'", "q'<it's>'", "q'!it's!'", "nq'[it's]'", "q'éit'sé'",
  ])
  func alternativeQuotes(source: String) {
    #expect(kinds(source + ", q", .oracle) == [.stringLiteral("it's"), .comma, .identifier("q")])
    #expect(kinds("q'x'", .ansi) == [.identifier("q"), .stringLiteral("x")])
  }

  @Test("AC 1.4: a text that is not closed gives an error", arguments: [
    ("'a", SqlDialect.ansi), ("\"a", .mysql), ("E'a", .postgresql), ("E'\\x4", .postgresql), ("N'a", .sqlServer), ("q'[a", .oracle), ("q'[a]", .oracle), ("q'", .oracle), ("'a\\", .mysql),
  ])
  func notClosed(source: String, dialect: SqlDialect) {
    let result = SqlParser(dialect: dialect).parseExpression(source)
    #expect(result.diagnostics.map(\.code) == [SqlDiagnosticCode.unterminatedString.rawValue])
    #expect(SqlParser(dialect: dialect).tokenize(source).map(\.text) == [source, ""])
    #expect(kinds("E'\\ud83d", .postgresql) == [.stringLiteral("\\ud83d")])
  }

  @Test("AC 1.2: the lines in a text count")
  func linesInTexts() {
    for (dialect, start) in [(SqlDialect.ansi, "'"), (.mysql, "'\\\n"), (.postgresql, "E'\\\n"), (.oracle, "q'[")] {
      let source = start + "a\nb\r\nc\rd" + (dialect == .oracle ? "]'" : "'") + " e"
      let position = SqlParser(dialect: dialect).tokenize(source).dropLast().last?.range.start
      #expect(position?.line == (start.contains("\n") ? 4 : 3) && position?.offset == source.utf8.count - 1)
    }
  }

  @Test("AC 1.1: bits", arguments: dialects)
  func bits(dialect: SqlDialect) {
    #expect(kinds("b'101' B''", dialect) == [.bitLiteral("101"), .bitLiteral("")])
    #expect(kinds("b'x' b'12'", dialect) == [.identifier("b"), .stringLiteral("x"), .identifier("b"), .stringLiteral("12")])
  }

  // MARK: - Numbers

  @Test("AC 1.1: numbers in all dialects", arguments: dialects)
  func numbers(dialect: SqlDialect) {
    #expect(kinds("1 12.50 .5 5. 1e5 1.5E-3 2e+7", dialect) == [
      .integerLiteral("1"), .decimalLiteral("12.50"), .decimalLiteral(".5"), .decimalLiteral("5."), .decimalLiteral("1e5"), .decimalLiteral("1.5E-3"),
      .decimalLiteral("2e+7"),
    ])
    #expect(kinds("0xfF 0b101", dialect) == [.hexLiteral("0xfF"), .bitLiteral("0b101")])
  }

  @Test("A letter behind a number is not an exponent without digits")
  func numbersWithLetters() {
    #expect(kinds("1else 2e 3.e-a", .ansi) == [
      .integerLiteral("1"), .keyword("ELSE"), .integerLiteral("2"), .identifier("e"), .decimalLiteral("3."), .identifier("e"), .minus, .identifier("a"),
    ])
    #expect(kinds("0b12 0x 0", .ansi) == [.integerLiteral("0"), .identifier("b12"), .integerLiteral("0"), .identifier("x"), .integerLiteral("0")])
    #expect(kinds("1b1 1x1", .ansi) == [.integerLiteral("1"), .identifier("b1"), .integerLiteral("1"), .identifier("x1")])
    #expect(kinds("(0x)", .sqlServer) == [.leftParen, .hexLiteral("0x"), .rightParen]) // no bytes
  }

  @Test("Digits in groups")
  func groups() {
    #expect(kinds("1_000_000 1_0.2_5 0xFF_FF 0o17", .postgresql) == [
      .integerLiteral("1_000_000"), .decimalLiteral("1_0.2_5"), .hexLiteral("0xFF_FF"), .integerLiteral("0o17"),
    ])
    #expect(kinds("1e1_0", .postgresql) == [.decimalLiteral("1e1_0")])
    #expect(kinds("1__0 1_", .postgresql) == [.integerLiteral("1"), .identifier("__0"), .integerLiteral("1"), .identifier("_")])
  }

  @Test("AC 1.1: an amount of money in SQL Server")
  func money() {
    #expect(kinds("$1.50 -$2 $action", .sqlServer) == [.decimalLiteral("$1.50"), .minus, .decimalLiteral("$2"), .namedParam("action")])
    #expect(kinds("$1", .postgresql) == [.numberedParam("$1")])
  }

  @Test("In MySQL a name can begin with digits")
  func namesWithDigits() {
    #expect(kinds("2020_sales 1a 1e5 1ea 0xg 5", .mysql) == [
      .identifier("2020_sales"), .identifier("1a"), .decimalLiteral("1e5"), .identifier("1ea"), .identifier("0xg"), .integerLiteral("5"),
    ])
    #expect(kinds("1.5a", .mysql) == [.decimalLiteral("1.5"), .identifier("a")])
  }

  // MARK: - Names

  @Test("Names with $ and #")
  func signsInNames() {
    for dialect in Self.dialects { #expect(kinds("v$session, a$", dialect) == [.identifier("v$session"), .comma, .identifier("a$")]) }
    #expect(kinds("#temp ##all a#b", .sqlServer) == [.identifier("#temp"), .identifier("##all"), .identifier("a#b")])
    #expect(kinds("a#b", .oracle) == [.identifier("a#b")])
    #expect(kinds("a#b", .postgresql) == [.identifier("a"), .otherOperator("#"), .identifier("b")])
    #expect(kinds("a#b", .ansi) == [.identifier("a"), .unknown("#"), .identifier("b")])
  }

  @Test("AC 2.5: GO is a name, but not in SQL Server in a line of its own", arguments: dialects)
  func go(dialect: SqlDialect) {
    #expect(kinds("go, GO", dialect) == [.identifier("go"), .comma, .identifier("GO")])
    let isSeparator = dialect == .sqlServer || dialect == .ansi
    #expect(kinds("a\n GO 5 -- b\ngo", dialect) == (isSeparator ? [.identifier("a"), .batchSeparator, .batchSeparator]
      : [.identifier("a"), .identifier("GO"), .integerLiteral("5"), .identifier("go")]))
  }

  @Test("AC 1.1: numbers and names of parameters")
  func parameters() {
    #expect(kinds("$1 :a @b ?", .ansi) == [.numberedParam("$1"), .namedParam("a"), .namedParam("b"), .questionMark])
    #expect(kinds("?1 $a :2", .sqlite) == [.numberedParam("?1"), .namedParam("a"), .numberedParam(":2")])
    #expect(kinds("a[1:2]", .postgresql) == [
      .identifier("a"), .leftBracket, .integerLiteral("1"), .otherOperator(":"), .integerLiteral("2"), .rightBracket,
    ])
    #expect(kinds(":(", .ansi) == [.otherOperator(":"), .leftParen]) // Without a name behind it, a sign is no parameter.
    #expect(kinds("@ 1 $ a", .ansi) == [.unknown("@"), .integerLiteral("1"), .unknown("$"), .identifier("a")])
  }

  // MARK: - Signs

  @Test("AC 1.1: signs that every dialect has", arguments: dialects)
  func signs(dialect: SqlDialect) {
    #expect(kinds("a << 1 >> 2 && b := c", dialect) == [
      .identifier("a"), .otherOperator("<<"), .integerLiteral("1"), .otherOperator(">>"), .integerLiteral("2"),
      .otherOperator("&&"), .identifier("b"), .otherOperator(":="), .identifier("c"),
    ])
    #expect(kinds("a->'b'->>'c' == d", dialect) == [
      .identifier("a"), .arrow, .stringLiteral("b"), .doubleArrow, .stringLiteral("c"), .equals, .identifier("d"),
    ])
    #expect(SqlParser(dialect: dialect).tokenize("a==b").map(\.text) == ["a", "==", "b", ""])
  }

  @Test("AC 1.1: PostgreSQL reads all signs that stand together as one", arguments: [
    "#>", "#>>", "#-", "@@", "@?", "<->", "<=>", "~~", "!~~*", "&<|", "-|-", "|/", "@-", "*<>",
  ])
  func operators(sign: String) {
    #expect(kinds("a\(sign)b", .postgresql) == [.identifier("a"), .otherOperator(sign), .identifier("b")])
  }

  @Test("A long row of signs is not read again for each of them", .timeLimit(.minutes(1)))
  func longRowOfSigns() {
    #expect(kinds("a<\(String(repeating: "+", count: 40_000))1", .postgresql).count == 40_003)
  }

  @Test("AC 1.1: but a minus, a placeholder or a comment behind a sign is not a part of it")
  func signsApart() {
    #expect(kinds("a*-1", .postgresql) == [.identifier("a"), .asterisk, .minus, .integerLiteral("1")])
    #expect(kinds("a=-b>-+c", .postgresql) == [.identifier("a"), .equals, .minus, .identifier("b"), .greaterThan, .minus, .plus, .identifier("c")])
    #expect(kinds("a=? OR b>=?", .postgresql) == [.identifier("a"), .equals, .questionMark, .keyword("OR"), .identifier("b"), .greaterOrEqual, .questionMark])
    #expect(kinds("a@/* b */c", .postgresql) == [.identifier("a"), .otherOperator("@"), .identifier("c")])
    #expect(kinds("a=@b", .postgresql) == [.identifier("a"), .equals, .namedParam("b")]) // as Npgsql writes it
    #expect(kinds("a+--b\nc", .postgresql) == [.identifier("a"), .plus, .identifier("c")])
    #expect(kinds("a !~* b ~* c !~ d @> e <@ f ?| g ?& h::i", .postgresql).filter { if case .identifier = $0 { false } else { true } } == [
      .exclamationTildeAsterisk, .tildeAsterisk, .exclamationTilde, .atGreaterThan, .lessThanAt, .questionPipe, .questionAmpersand, .doubleColon,
    ])
  }

  @Test("AC 1.1: signs of PostgreSQL that do not stand apart")
  func signsTogether() {
    let a = SqlTokenKind.identifier("a"), b = SqlTokenKind.identifier("b")
    #expect(kinds("a@--b\na", .postgresql) == [a, .otherOperator("@"), a])
    #expect(kinds("a<@b a=@ b", .postgresql) == [a, .lessThanAt, b, a, .otherOperator("=@"), b])
    #expect(kinds("a=?||'%'", .postgresql) == [a, .equals, .questionMark, .doublePipe, .stringLiteral("%")])
    #expect(kinds("a?|b", .sqlite) == [a, .questionMark, .bitwiseOr, b])
  }

  @Test("AC 1.4: a $ that begins no text")
  func noDollarQuotes() {
    let a = SqlTokenKind.identifier("a"), dollar = SqlTokenKind.unknown("$")
    #expect(kinds("$a-b$ $a", .postgresql) == [dollar, a, .minus, .identifier("b$"), dollar, a])
    #expect(kinds("$a$ $ $a$ a", .postgresql) == [.stringLiteral(" $ "), a])
  }

  @Test("AC 1.1: signs that only one dialect has")
  func signsOfOneDialect() {
    #expect(kinds("!a != b", .mysql) == [.otherOperator("!"), .identifier("a"), .notEquals, .identifier("b")])
    #expect(kinds("a !< b !> c", .sqlServer) == [.identifier("a"), .otherOperator("!<"), .identifier("b"), .otherOperator("!>"), .identifier("c")])
    for sign in ["+=", "-=", "*=", "/=", "%=", "&=", "|=", "^="] {
      #expect(kinds("@a \(sign) -1", .sqlServer) == [.namedParam("a"), .otherOperator(sign), .minus, .integerLiteral("1")])
    }
    #expect(kinds("a ^= b ~= c", .oracle) == [.identifier("a"), .notEquals, .identifier("b"), .notEquals, .identifier("c")])
    #expect(kinds("a ^= b", .mysql) == [.identifier("a"), .bitwiseXor, .equals, .identifier("b")])
    #expect(kinds("!a !< +=", .ansi) == [.unknown("!"), .identifier("a"), .unknown("!"), .lessThan, .plus, .equals])
  }

  @Test("AC 1.1: a colon right behind an operand begins no parameter", arguments: [SqlDialect.ansi, .postgresql])
  func colonsInSlices(dialect: SqlDialect) {
    let colon = SqlTokenKind.otherOperator(":"), a = SqlTokenKind.identifier("a"), b = SqlTokenKind.identifier("b")
    #expect(kinds("[a:b]", dialect) == [.leftBracket, a, colon, b, .rightBracket])
    #expect(kinds("[1:2]", dialect) == [.leftBracket, .integerLiteral("1"), colon, .integerLiteral("2"), .rightBracket])
    #expect(kinds(#"(a):b [a]:b "a":b 'x':b"#, dialect) == [
      .leftParen, a, .rightParen, colon, b, .leftBracket, a, .rightBracket, colon, b, .quotedIdentifier("a"), colon, b, .stringLiteral("x"), colon, b,
    ])
    #expect(kinds("a=:b (:b,:b) a :b", dialect) == [
      a, .equals, .namedParam("b"), .leftParen, .namedParam("b"), .comma, .namedParam("b"), .rightParen, a, .namedParam("b"),
    ])
  }

  @Test("Brackets are a name in SQLite and SQL Server, and a sign in all other dialects")
  func brackets() {
    for dialect in Self.dialects {
      #expect(kinds("[a]", dialect) == (dialect == .sqlite || dialect == .sqlServer
        ? [.quotedIdentifier("a")] : [.leftBracket, .identifier("a"), .rightBracket]))
    }
    #expect(kinds("[a]]b]", .sqlServer) == [.quotedIdentifier("a]b")])
    #expect(kinds("[a]]", .sqlite) == [.quotedIdentifier("a"), .rightBracket])
  }

  // MARK: - Comments and blanks

  @Test("AC 1.6: comments with # in MySQL, and -- only with a blank behind it")
  func mysqlComments() {
    let tokens = SqlParser(dialect: .mysql).tokenize("a # b\n--\tc\n5--1 --")
    #expect(tokens.map(\.kind) == [.identifier("a"), .integerLiteral("5"), .minus, .minus, .integerLiteral("1"), .eof])
    #expect(tokens[0].trailingTrivia.pieces == [.whitespace(" "), .singleLineComment("# b"), .newline("\n")])
    #expect(kinds("5--1", .ansi) == [.integerLiteral("5")])
  }

  @Test("AC 1.7: every sign for a blank", arguments: dialects)
  func blanks(dialect: SqlDialect) {
    let tokens = SqlParser(dialect: dialect).tokenize("a\u{C}\u{B}\t b")
    #expect(tokens.map(\.kind) == [.identifier("a"), .identifier("b"), .eof])
    #expect(tokens[0].trailingTrivia.pieces == [.whitespace("\u{C}\u{B}\t ")])
  }
}
