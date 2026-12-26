import XCTest
import ParserCore
@testable import SqlParser

final class SqlLexerTests: XCTestCase {

    // MARK: - Helper

    private func tokenize(_ source: String, dialect: SqlDialect = .ansi) -> [SqlToken] {
        var lexer = SqlLexer(source, dialect: dialect)
        return lexer.tokenize()
    }

    private func tokenizeWithDiagnostics(_ source: String, dialect: SqlDialect = .ansi) -> ([SqlToken], DiagnosticCollection) {
        var lexer = SqlLexer(source, dialect: dialect)
        let tokens = lexer.tokenize()
        return (tokens, lexer.diagnostics)
    }

    /// Get only meaningful (non-EOF) token kinds for easy comparison.
    private func kinds(_ source: String, dialect: SqlDialect = .ansi) -> [SqlTokenKind] {
        tokenize(source, dialect: dialect)
            .filter { !$0.isEOF }
            .map { $0.kind }
    }

    // MARK: - Empty Input

    func testEmptyInput() {
        let tokens = tokenize("")
        XCTAssertEqual(tokens.count, 1)
        XCTAssertTrue(tokens[0].isEOF)
    }

    func testWhitespaceOnlyInput() {
        let tokens = tokenize("   \t  ")
        XCTAssertEqual(tokens.count, 1) // only EOF
        XCTAssertTrue(tokens[0].isEOF)
        // The whitespace should be leading trivia on EOF
        XCTAssertFalse(tokens[0].leadingTrivia.isEmpty)
    }

    // MARK: - Keywords

    func testSelectKeyword() {
        let k = kinds("SELECT")
        XCTAssertEqual(k, [.keyword("SELECT")])
    }

    func testKeywordsCaseInsensitive() {
        let k = kinds("select FROM Where")
        XCTAssertEqual(k, [.keyword("SELECT"), .keyword("FROM"), .keyword("WHERE")])
    }

    func testAllCoreKeywords() {
        let keywords = ["SELECT", "FROM", "WHERE", "JOIN", "INNER", "LEFT", "RIGHT",
                        "FULL", "OUTER", "CROSS", "ON", "AS", "AND", "OR", "NOT",
                        "IN", "BETWEEN", "LIKE", "IS", "NULL", "TRUE", "FALSE",
                        "INSERT", "INTO", "VALUES", "UPDATE", "SET", "DELETE",
                        "CREATE", "TABLE", "DROP", "ALTER", "INDEX", "VIEW",
                        "GRANT", "REVOKE", "BEGIN", "COMMIT", "ROLLBACK",
                        "ORDER", "BY", "GROUP", "HAVING", "UNION", "INTERSECT",
                        "EXCEPT", "ALL", "DISTINCT", "EXISTS", "CASE", "WHEN",
                        "THEN", "ELSE", "END", "CAST", "PRIMARY", "KEY",
                        "FOREIGN", "REFERENCES", "UNIQUE", "CHECK", "DEFAULT",
                        "CONSTRAINT", "IF", "ASC", "DESC", "WITH", "RECURSIVE",
                        "TRUNCATE", "CALL"]
        for kw in keywords {
            let k = kinds(kw)
            XCTAssertEqual(k, [.keyword(kw)], "Expected \(kw) to be keyword")
        }
    }

    func testNonKeywordIdentifier() {
        let k = kinds("users")
        XCTAssertEqual(k, [.identifier("users")])
    }

    func testMixedKeywordsAndIdentifiers() {
        let k = kinds("SELECT name FROM users")
        XCTAssertEqual(k, [
            .keyword("SELECT"),
            .identifier("name"),
            .keyword("FROM"),
            .identifier("users")
        ])
    }

    // MARK: - Identifiers

    func testSimpleIdentifier() {
        let k = kinds("my_table")
        XCTAssertEqual(k, [.identifier("my_table")])
    }

    func testIdentifierWithDigits() {
        let k = kinds("table1")
        XCTAssertEqual(k, [.identifier("table1")])
    }

    func testIdentifierStartingWithUnderscore() {
        let k = kinds("_private")
        XCTAssertEqual(k, [.identifier("_private")])
    }

    // MARK: - Quoted Identifiers

    func testDoubleQuotedIdentifier() {
        let tokens = tokenize("\"my column\"")
        let token = tokens[0]
        XCTAssertEqual(token.kind, .quotedIdentifier("my column"))
        XCTAssertEqual(token.text, "\"my column\"")
    }

    func testBacktickQuotedIdentifier() {
        let tokens = tokenize("`my column`", dialect: .mysql)
        let token = tokens[0]
        XCTAssertEqual(token.kind, .quotedIdentifier("my column"))
        XCTAssertEqual(token.text, "`my column`")
    }

    func testBracketQuotedIdentifier() {
        let tokens = tokenize("[my column]", dialect: .sqlServer)
        let token = tokens[0]
        XCTAssertEqual(token.kind, .quotedIdentifier("my column"))
        XCTAssertEqual(token.text, "[my column]")
    }

    func testDoubledQuoteInIdentifier() {
        let tokens = tokenize("\"my\"\"col\"")
        let token = tokens[0]
        XCTAssertEqual(token.kind, .quotedIdentifier("my\"col"))
    }

    func testUnterminatedQuotedIdentifier() {
        let (tokens, diags) = tokenizeWithDiagnostics("\"unterminated")
        XCTAssertEqual(tokens[0].kind, .quotedIdentifier("unterminated"))
        XCTAssertTrue(diags.hasErrors)
    }

    // MARK: - String Literals

    func testSimpleStringLiteral() {
        let tokens = tokenize("'hello'")
        XCTAssertEqual(tokens[0].kind, .stringLiteral("hello"))
        XCTAssertEqual(tokens[0].text, "'hello'")
    }

    func testEscapedQuoteInString() {
        let tokens = tokenize("'it''s'")
        XCTAssertEqual(tokens[0].kind, .stringLiteral("it's"))
    }

    func testEmptyString() {
        let tokens = tokenize("''")
        XCTAssertEqual(tokens[0].kind, .stringLiteral(""))
    }

    func testUnterminatedString() {
        let (tokens, diags) = tokenizeWithDiagnostics("'unterminated")
        XCTAssertEqual(tokens[0].kind, .stringLiteral("unterminated"))
        XCTAssertTrue(diags.hasErrors)
    }

    func testMySQLBackslashEscape() {
        let tokens = tokenize("'hello\\nworld'", dialect: .mysql)
        XCTAssertEqual(tokens[0].kind, .stringLiteral("hello\nworld"))
    }

    func testPostgreSQLEscapeString() {
        let tokens = tokenize("E'hello\\nworld'", dialect: .postgresql)
        XCTAssertEqual(tokens[0].kind, .stringLiteral("hello\nworld"))
    }

    func testPostgreSQLDollarQuotedString() {
        let tokens = tokenize("$$hello world$$", dialect: .postgresql)
        XCTAssertEqual(tokens[0].kind, .stringLiteral("hello world"))
    }

    func testPostgreSQLTaggedDollarQuotedString() {
        let tokens = tokenize("$tag$hello world$tag$", dialect: .postgresql)
        XCTAssertEqual(tokens[0].kind, .stringLiteral("hello world"))
    }

    // MARK: - Numbers

    func testIntegerLiteral() {
        let k = kinds("42")
        XCTAssertEqual(k, [.integerLiteral("42")])
    }

    func testZero() {
        let k = kinds("0")
        XCTAssertEqual(k, [.integerLiteral("0")])
    }

    func testDecimalLiteral() {
        let k = kinds("3.14")
        XCTAssertEqual(k, [.decimalLiteral("3.14")])
    }

    func testLeadingDotDecimal() {
        let k = kinds(".5")
        XCTAssertEqual(k, [.decimalLiteral(".5")])
    }

    func testTrailingDotDecimal() {
        let k = kinds("5.")
        XCTAssertEqual(k, [.decimalLiteral("5.")])
    }

    func testScientificNotation() {
        let k = kinds("1.5e10")
        XCTAssertEqual(k, [.decimalLiteral("1.5e10")])
    }

    func testScientificNotationNegativeExponent() {
        let k = kinds("2E-3")
        XCTAssertEqual(k, [.decimalLiteral("2E-3")])
    }

    func testHexLiteral0x() {
        let k = kinds("0xFF")
        XCTAssertEqual(k, [.hexLiteral("0xFF")])
    }

    func testHexLiteralXQuote() {
        let k = kinds("X'FF'")
        XCTAssertEqual(k, [.hexLiteral("FF")])
    }

    func testNegativeNumberIsTwoTokens() {
        let k = kinds("-7")
        XCTAssertEqual(k, [.minus, .integerLiteral("7")])
    }

    func testNegativeDecimalIsTwoTokens() {
        let k = kinds("-3.14")
        XCTAssertEqual(k, [.minus, .decimalLiteral("3.14")])
    }

    // MARK: - Operators

    func testArithmeticOperators() {
        let k = kinds("+ - * / %")
        XCTAssertEqual(k, [.plus, .minus, .asterisk, .slash, .percent])
    }

    func testComparisonOperators() {
        let k = kinds("= != < > <= >=")
        XCTAssertEqual(k, [.equals, .notEquals, .lessThan, .greaterThan, .lessOrEqual, .greaterOrEqual])
    }

    func testNotEqualsAngleBrackets() {
        let k = kinds("<>")
        XCTAssertEqual(k, [.notEquals])
    }

    func testDoublePipe() {
        let k = kinds("||")
        XCTAssertEqual(k, [.doublePipe])
    }

    func testDoubleColon() {
        let k = kinds("::", dialect: .postgresql)
        XCTAssertEqual(k, [.doubleColon])
    }

    func testArrowOperator() {
        let k = kinds("->")
        XCTAssertEqual(k, [.arrow])
    }

    func testDoubleArrowOperator() {
        let k = kinds("->>")
        XCTAssertEqual(k, [.doubleArrow])
    }

    func testNamedParameterArrow() {
        let k = kinds("=>")
        XCTAssertEqual(k, [.doubleArrowRight])
    }

    // MARK: - Punctuation

    func testPunctuation() {
        let k = kinds("( ) , ; .")
        XCTAssertEqual(k, [.leftParen, .rightParen, .comma, .semicolon, .dot])
    }

    // MARK: - Placeholders

    func testQuestionMarkPlaceholder() {
        let k = kinds("?")
        XCTAssertEqual(k, [.questionMark])
    }

    func testNumberedParam() {
        let tokens = tokenize("$1")
        XCTAssertEqual(tokens[0].kind, .numberedParam("$1"))
    }

    func testNamedParamColon() {
        let tokens = tokenize(":name")
        XCTAssertEqual(tokens[0].kind, .namedParam("name"))
        XCTAssertEqual(tokens[0].text, ":name")
    }

    func testNamedParamAt() {
        let tokens = tokenize("@var")
        XCTAssertEqual(tokens[0].kind, .namedParam("var"))
        XCTAssertEqual(tokens[0].text, "@var")
    }

    // MARK: - Comments (as Trivia)

    func testSingleLineComment() {
        let tokens = tokenize("SELECT -- comment\nFROM")
        // SELECT should have trailing trivia with " " and then the comment
        // FROM follows
        let selectToken = tokens[0]
        XCTAssertEqual(selectToken.kind, .keyword("SELECT"))
        let fromToken = tokens[1]
        XCTAssertEqual(fromToken.kind, .keyword("FROM"))
        // The comment text should be in trivia
        let allTrivia = selectToken.trailingTrivia.text + fromToken.leadingTrivia.text
        XCTAssertTrue(allTrivia.contains("-- comment"))
    }

    func testBlockComment() {
        let tokens = tokenize("SELECT /* comment */ FROM")
        let selectToken = tokens[0]
        XCTAssertEqual(selectToken.kind, .keyword("SELECT"))
        let fromToken = tokens[1]
        XCTAssertEqual(fromToken.kind, .keyword("FROM"))
    }

    func testNestedBlockCommentPostgreSQL() {
        let (tokens, diags) = tokenizeWithDiagnostics("SELECT /* outer /* inner */ still */ FROM", dialect: .postgresql)
        XCTAssertFalse(diags.hasErrors, "Nested block comments should be valid in PG")
        let nonEof = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEof.count, 2)
        XCTAssertEqual(nonEof[0].kind, .keyword("SELECT"))
        XCTAssertEqual(nonEof[1].kind, .keyword("FROM"))
    }

    func testUnterminatedBlockComment() {
        let (_, diags) = tokenizeWithDiagnostics("SELECT /* unterminated")
        XCTAssertTrue(diags.hasErrors)
    }

    // MARK: - Whitespace Preservation (Trivia)

    func testWhitespaceAsLeadingTrivia() {
        let tokens = tokenize("  SELECT")
        let selectToken = tokens[0]
        XCTAssertEqual(selectToken.kind, .keyword("SELECT"))
        XCTAssertEqual(selectToken.leadingTrivia.text, "  ")
    }

    func testWhitespaceAsTrailingTrivia() {
        let tokens = tokenize("SELECT  \nFROM")
        let selectToken = tokens[0]
        XCTAssertEqual(selectToken.kind, .keyword("SELECT"))
        // Trailing trivia should include spaces and newline
        XCTAssertFalse(selectToken.trailingTrivia.isEmpty)
    }

    func testTabsPreserved() {
        let tokens = tokenize("\tSELECT")
        let selectToken = tokens[0]
        XCTAssertEqual(selectToken.leadingTrivia.text, "\t")
    }

    // MARK: - Position Tracking

    func testPositionOfFirstToken() {
        let tokens = tokenize("SELECT")
        let t = tokens[0]
        XCTAssertEqual(t.range.start.offset, 0)
        XCTAssertEqual(t.range.start.line, 0)
        XCTAssertEqual(t.range.start.column, 0)
        XCTAssertEqual(t.range.end.offset, 6)
        XCTAssertEqual(t.range.end.line, 0)
        XCTAssertEqual(t.range.end.column, 6)
    }

    func testPositionAfterNewline() {
        let tokens = tokenize("SELECT\nFROM")
        let fromToken = tokens[1]
        XCTAssertEqual(fromToken.range.start.line, 1)
        XCTAssertEqual(fromToken.range.start.column, 0)
    }

    func testPositionWithLeadingSpaces() {
        let tokens = tokenize("  SELECT")
        let selectToken = tokens[0]
        // Token range covers only "SELECT", not the leading spaces
        XCTAssertEqual(selectToken.range.start.offset, 2)
        XCTAssertEqual(selectToken.range.start.column, 2)
        XCTAssertEqual(selectToken.range.end.offset, 8)
    }

    func testOffsetAccuracy() {
        let source = "SELECT name FROM users"
        let tokens = tokenize(source)
        // SELECT at 0..6
        XCTAssertEqual(tokens[0].range.start.offset, 0)
        XCTAssertEqual(tokens[0].range.end.offset, 6)
        // name at 7..11
        XCTAssertEqual(tokens[1].range.start.offset, 7)
        XCTAssertEqual(tokens[1].range.end.offset, 11)
        // FROM at 12..16
        XCTAssertEqual(tokens[2].range.start.offset, 12)
        XCTAssertEqual(tokens[2].range.end.offset, 16)
        // users at 17..22
        XCTAssertEqual(tokens[3].range.start.offset, 17)
        XCTAssertEqual(tokens[3].range.end.offset, 22)
    }

    // MARK: - Round-Trip

    func testRoundTripSimple() {
        let source = "SELECT name FROM users WHERE id = 1"
        assertRoundTrip(source)
    }

    func testRoundTripWithComments() {
        let source = "SELECT -- columns\n  name /* alias */ AS n\nFROM users"
        assertRoundTrip(source)
    }

    func testRoundTripWithMultipleNewlines() {
        let source = "SELECT\n\n\nFROM\nusers"
        assertRoundTrip(source)
    }

    func testRoundTripWithTabs() {
        let source = "\tSELECT\t*\tFROM\tusers"
        assertRoundTrip(source)
    }

    func testRoundTripWithStrings() {
        let source = "SELECT 'hello world' FROM t"
        assertRoundTrip(source)
    }

    func testRoundTripComplex() {
        let source = """
        SELECT u.name, u.email
        FROM users u
        JOIN orders o ON u.id = o.user_id
        WHERE o.total > 100.50
          AND u.active = TRUE
        ORDER BY u.name ASC;
        """
        assertRoundTrip(source)
    }

    func testRoundTripLeadingTrailingWhitespace() {
        let source = "   SELECT * FROM t   "
        assertRoundTrip(source)
    }

    private func assertRoundTrip(_ source: String, dialect: SqlDialect = .ansi, file: StaticString = #filePath, line: UInt = #line) {
        let tokens = tokenize(source, dialect: dialect)
        let reconstructed = tokens.map { $0.fullText }.joined()
        XCTAssertEqual(reconstructed, source, "Round-trip failed", file: file, line: line)
    }

    // MARK: - Multiple Statements

    func testMultipleStatementsSemicolon() {
        let k = kinds("SELECT 1; SELECT 2")
        XCTAssertEqual(k, [
            .keyword("SELECT"), .integerLiteral("1"), .semicolon,
            .keyword("SELECT"), .integerLiteral("2")
        ])
    }

    func testEmptyStatementSemicolons() {
        let k = kinds(";;")
        XCTAssertEqual(k, [.semicolon, .semicolon])
    }

    // MARK: - Edge Cases

    func testCRLFNewlines() {
        let source = "SELECT\r\nFROM"
        let tokens = tokenize(source)
        let fromToken = tokens[1]
        XCTAssertEqual(fromToken.kind, .keyword("FROM"))
        XCTAssertEqual(fromToken.range.start.line, 1)
        XCTAssertEqual(fromToken.range.start.column, 0)
        assertRoundTrip(source)
    }

    func testUnicodeIdentifier() {
        let k = kinds("SELECT nombre FROM usuarios")
        XCTAssertEqual(k.count, 4)
        XCTAssertEqual(k[1], .identifier("nombre"))
        XCTAssertEqual(k[3], .identifier("usuarios"))
    }

    func testLongString() {
        let longString = "'" + String(repeating: "x", count: 10000) + "'"
        let tokens = tokenize(longString)
        if case .stringLiteral(let val) = tokens[0].kind {
            XCTAssertEqual(val.count, 10000)
        } else {
            XCTFail("Expected string literal")
        }
    }

    // MARK: - Batch Separator

    func testGoBatchSeparator() {
        let k = kinds("SELECT 1\nGO\nSELECT 2", dialect: .sqlServer)
        XCTAssertTrue(k.contains(.batchSeparator))
    }

    // MARK: - Full SQL Query

    func testFullQuery() {
        let source = "SELECT u.name, COUNT(*) AS cnt FROM users u WHERE u.active = TRUE GROUP BY u.name HAVING COUNT(*) > 1 ORDER BY cnt DESC LIMIT 10;"
        let tokens = tokenize(source)
        let nonEof = tokens.filter { !$0.isEOF }
        XCTAssertTrue(nonEof.count > 20, "Full query should produce many tokens")
        // Should end with semicolon
        XCTAssertEqual(nonEof.last?.kind, .semicolon)
        assertRoundTrip(source)
    }

    func testCreateTable() {
        let source = """
        CREATE TABLE users (
            id INTEGER PRIMARY KEY,
            name VARCHAR(255) NOT NULL,
            email TEXT UNIQUE
        );
        """
        let tokens = tokenize(source)
        let nonEof = tokens.filter { !$0.isEOF }
        XCTAssertTrue(nonEof.count > 10)
        XCTAssertEqual(nonEof[0].kind, .keyword("CREATE"))
        XCTAssertEqual(nonEof[1].kind, .keyword("TABLE"))
        assertRoundTrip(source)
    }

    // MARK: - Dialect-Specific

    func testMySQLLimitKeyword() {
        let k = kinds("LIMIT", dialect: .mysql)
        XCTAssertEqual(k, [.keyword("LIMIT")])
    }

    func testAnsiLimitNotKeyword() {
        let k = kinds("LIMIT", dialect: .ansi)
        // LIMIT is not in ANSI base keywords
        XCTAssertEqual(k, [.identifier("LIMIT")])
    }

    func testPostgreSQLDoubleColon() {
        let k = kinds("x::int", dialect: .postgresql)
        XCTAssertEqual(k, [.identifier("x"), .doubleColon, .keyword("INT")])
    }

    func testSQLiteMultipleQuoteStyles() {
        // SQLite supports ", `, and [ for quoted identifiers
        let t1 = tokenize("\"col\"", dialect: .sqlite)
        XCTAssertEqual(t1[0].kind, .quotedIdentifier("col"))

        let t2 = tokenize("`col`", dialect: .sqlite)
        XCTAssertEqual(t2[0].kind, .quotedIdentifier("col"))

        let t3 = tokenize("[col]", dialect: .sqlite)
        XCTAssertEqual(t3[0].kind, .quotedIdentifier("col"))
    }

    // MARK: - Scientific Notation Edge Cases

    func testScientificNotationPositiveExponent() {
        let k = kinds("1e+5")
        XCTAssertEqual(k, [.decimalLiteral("1e+5")])
    }

    func testIntegerExponent() {
        let k = kinds("2E3")
        XCTAssertEqual(k, [.decimalLiteral("2E3")])
    }
}
