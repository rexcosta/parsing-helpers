import XCTest
import ParserCore
@testable import SqlParser
import ParserTestUtilities

// MARK: - AC 1.1 through 1.8 + AC-LEX-NEW-01

final class SqlLexerACTests: XCTestCase {

    // MARK: - Helpers

    private func tokenize(_ source: String, dialect: SqlDialect = .ansi) -> [SqlToken] {
        var lexer = SqlLexer(source, dialect: dialect)
        return lexer.tokenize()
    }

    private func tokenizeWithDiagnostics(
        _ source: String,
        dialect: SqlDialect = .ansi
    ) -> ([SqlToken], DiagnosticCollection) {
        var lexer = SqlLexer(source, dialect: dialect)
        let tokens = lexer.tokenize()
        return (tokens, lexer.diagnostics)
    }

    /// Non-EOF token kinds for easy comparison.
    private func kinds(_ source: String, dialect: SqlDialect = .ansi) -> [SqlTokenKind] {
        tokenize(source, dialect: dialect)
            .filter { !$0.isEOF }
            .map(\.kind)
    }

    // =========================================================================
    // MARK: - AC 1.1 — Token Types
    // =========================================================================

    // AC 1.1 — Keywords
    func test_AC1_1_keywords() {
        let tokens = tokenize("SELECT FROM WHERE JOIN CREATE GRANT BEGIN COMMIT")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 8)
        for token in nonEOF {
            if case .keyword = token.kind {
                // OK — all should be keywords
            } else {
                XCTFail("Expected keyword, got \(token.kind) for text '\(token.text)'")
            }
        }
        XCTAssertEqual(nonEOF[0].kind, .keyword("SELECT"))
        XCTAssertEqual(nonEOF[7].kind, .keyword("COMMIT"))
    }

    // AC 1.1 — Keywords are case-insensitive, normalized to uppercase
    func test_AC1_1_keywordsCaseInsensitive() {
        let tokens = tokenize("select From WHERE")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF[0].kind, .keyword("SELECT"))
        XCTAssertEqual(nonEOF[1].kind, .keyword("FROM"))
        XCTAssertEqual(nonEOF[2].kind, .keyword("WHERE"))
        // Original text preserved
        XCTAssertEqual(nonEOF[0].text, "select")
        XCTAssertEqual(nonEOF[1].text, "From")
    }

    // AC 1.1 — Identifiers (unquoted)
    func test_AC1_1_unquotedIdentifiers() {
        let tokens = tokenize("users my_table column1")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 3)
        XCTAssertEqual(nonEOF[0].kind, .identifier("users"))
        XCTAssertEqual(nonEOF[1].kind, .identifier("my_table"))
        XCTAssertEqual(nonEOF[2].kind, .identifier("column1"))
    }

    // AC 1.1 — Quoted identifiers (ANSI double quotes)
    func test_AC1_1_quotedIdentifiersAnsi() {
        let tokens = tokenize("\"column\"")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 1)
        XCTAssertEqual(nonEOF[0].kind, .quotedIdentifier("column"))
    }

    // AC 1.1 — String literals
    func test_AC1_1_stringLiterals() {
        let tokens = tokenize("'hello'")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 1)
        XCTAssertEqual(nonEOF[0].kind, .stringLiteral("hello"))
    }

    // AC 1.1 — Numeric literals (integer, decimal)
    func test_AC1_1_numericLiterals() {
        let k = kinds("42 3.14")
        XCTAssertEqual(k[0], .integerLiteral("42"))
        XCTAssertEqual(k[1], .decimalLiteral("3.14"))
    }

    // AC 1.1 — Boolean literals (TRUE / FALSE are keywords)
    func test_AC1_1_booleanLiterals() {
        let k = kinds("TRUE FALSE")
        XCTAssertEqual(k[0], .keyword("TRUE"))
        XCTAssertEqual(k[1], .keyword("FALSE"))
    }

    // AC 1.1 — NULL literal (keyword)
    func test_AC1_1_nullLiteral() {
        let k = kinds("NULL")
        XCTAssertEqual(k[0], .keyword("NULL"))
    }

    // AC 1.1 — Arithmetic operators
    func test_AC1_1_arithmeticOperators() {
        let k = kinds("+ - * / %")
        XCTAssertEqual(k, [.plus, .minus, .asterisk, .slash, .percent])
    }

    // AC 1.1 — Comparison operators
    func test_AC1_1_comparisonOperators() {
        let k = kinds("= != <> < > <= >=")
        XCTAssertEqual(k, [.equals, .notEquals, .notEquals, .lessThan, .greaterThan, .lessOrEqual, .greaterOrEqual])
    }

    // AC 1.1 — Logical operators (AND, OR, NOT are keywords)
    func test_AC1_1_logicalOperators() {
        let k = kinds("AND OR NOT")
        XCTAssertEqual(k[0], .keyword("AND"))
        XCTAssertEqual(k[1], .keyword("OR"))
        XCTAssertEqual(k[2], .keyword("NOT"))
    }

    // AC 1.1 — Bitwise operators
    func test_AC1_1_bitwiseOperators() {
        let k = kinds("& | ^ ~")
        XCTAssertEqual(k, [.bitwiseAnd, .bitwiseOr, .bitwiseXor, .tilde])
    }

    // AC 1.1 — String concatenation operator ||
    func test_AC1_1_stringConcatOperator() {
        let k = kinds("||")
        XCTAssertEqual(k, [.doublePipe])
    }

    // AC 1.1 — Dialect-specific operators: MySQL <=>
    func test_AC1_1_mysqlNullSafeEquals() {
        let k = kinds("<=>", dialect: .mysql)
        XCTAssertEqual(k, [.nullSafeEquals])
    }

    // AC 1.1 — Dialect-specific operators: PostgreSQL regex
    func test_AC1_1_pgRegexOperators() {
        let k = kinds("~*", dialect: .postgresql)
        XCTAssertEqual(k, [.tildeAsterisk])
    }

    // AC 1.1 — Dialect-specific operators: PG !~ and !~*
    func test_AC1_1_pgNegativeRegexOperators() {
        let k = kinds("!~ !~*", dialect: .postgresql)
        XCTAssertEqual(k[0], .exclamationTilde)
        XCTAssertEqual(k[1], .exclamationTildeAsterisk)
    }

    // AC 1.1 — Dialect-specific operators: PG contains operators
    func test_AC1_1_pgContainsOperators() {
        let k = kinds("@> <@", dialect: .postgresql)
        XCTAssertEqual(k[0], .atGreaterThan)
        XCTAssertEqual(k[1], .lessThanAt)
    }

    // AC 1.1 — Dialect-specific operators: PG JSON operators ?| ?&
    func test_AC1_1_pgJsonOperators() {
        let k = kinds("?| ?&", dialect: .postgresql)
        XCTAssertEqual(k[0], .questionPipe)
        XCTAssertEqual(k[1], .questionAmpersand)
    }

    // AC 1.1 — Punctuation
    func test_AC1_1_punctuation() {
        let k = kinds("( ) , ; .")
        XCTAssertEqual(k, [.leftParen, .rightParen, .comma, .semicolon, .dot])
    }

    // AC 1.1 — PG cast operator ::
    func test_AC1_1_pgCastOperator() {
        let k = kinds("::", dialect: .postgresql)
        XCTAssertEqual(k, [.doubleColon])
    }

    // AC 1.1 — Named parameter =>
    func test_AC1_1_namedParamArrow() {
        let k = kinds("=>")
        XCTAssertEqual(k, [.doubleArrowRight])
    }

    // AC 1.1 — Placeholders: ? positional
    func test_AC1_1_questionMarkPlaceholder() {
        let k = kinds("?")
        XCTAssertEqual(k, [.questionMark])
    }

    // AC 1.1 — Placeholders: $1 numbered
    func test_AC1_1_numberedParam() {
        let k = kinds("$1", dialect: .postgresql)
        XCTAssertEqual(k[0], .numberedParam("$1"))
    }

    // AC 1.1 — Placeholders: :name named param
    func test_AC1_1_namedParam() {
        let k = kinds(":name")
        XCTAssertEqual(k[0], .namedParam("name"))
    }

    // AC 1.1 — Hex literal
    func test_AC1_1_hexLiteral() {
        let k = kinds("0xFF", dialect: .mysql)
        XCTAssertEqual(k[0], .hexLiteral("0xFF"))
    }

    // AC 1.1 — ANSI hex literal X'FF'
    func test_AC1_1_ansiHexLiteral() {
        let k = kinds("X'FF'")
        XCTAssertEqual(k[0], .hexLiteral("FF"))
    }

    // AC 1.1 — Unknown/error tokens
    func test_AC1_1_unknownToken() {
        let (tokens, _) = tokenizeWithDiagnostics("@#$")
        let nonEOF = tokens.filter { !$0.isEOF }
        // Should have at least one token for unrecognized characters
        XCTAssertFalse(nonEOF.isEmpty)
    }

    // AC 1.1 — JSON arrow operators
    func test_AC1_1_jsonArrowOperators() {
        let k = kinds("-> ->>")
        XCTAssertEqual(k[0], .arrow)
        XCTAssertEqual(k[1], .doubleArrow)
    }

    // =========================================================================
    // MARK: - AC 1.2 — Source Position Tracking
    // =========================================================================

    // AC 1.2 — Every token carries a SourceRange with accurate positions
    func test_AC1_2_tokenPositions() {
        let tokens = tokenize("SELECT * FROM t")
        let nonEOF = tokens.filter { !$0.isEOF }
        // SELECT at offset 0, length 6
        assertRange(nonEOF[0].range, startOffset: 0, endOffset: 6, startLine: 0, startColumn: 0)
        // * at offset 7, length 1
        assertRange(nonEOF[1].range, startOffset: 7, endOffset: 8, startLine: 0, startColumn: 7)
        // FROM at offset 9, length 4
        assertRange(nonEOF[2].range, startOffset: 9, endOffset: 13, startLine: 0, startColumn: 9)
        // t at offset 14, length 1
        assertRange(nonEOF[3].range, startOffset: 14, endOffset: 15, startLine: 0, startColumn: 14)
    }

    // AC 1.2 — 0-based lines and columns, multi-line
    func test_AC1_2_multiLinePositions() {
        let source = "SELECT\n*"
        let tokens = tokenize(source)
        let nonEOF = tokens.filter { !$0.isEOF }
        // SELECT at line 0, col 0
        XCTAssertEqual(nonEOF[0].range.start.line, 0)
        XCTAssertEqual(nonEOF[0].range.start.column, 0)
        // * at line 1, col 0
        XCTAssertEqual(nonEOF[1].range.start.line, 1)
        XCTAssertEqual(nonEOF[1].range.start.column, 0)
    }

    // AC 1.2 — Extracting substring from SourceRange reproduces token text
    func test_AC1_2_rangeSubstringAccuracy() {
        let source = "SELECT 'hello world' FROM users"
        let tokens = tokenize(source)
        let nonEOF = tokens.filter { !$0.isEOF }
        for token in nonEOF {
            let extracted = token.range.substring(from: source)
            XCTAssertEqual(extracted, token.text, "Range substring mismatch for token \(token.kind)")
        }
    }

    // =========================================================================
    // MARK: - AC 1.3 — Dialect-Aware Keyword Recognition
    // =========================================================================

    // AC 1.3 — LIMIT is a keyword in MySQL but recognized differently in ANSI
    func test_AC1_3_dialectKeywords_mysql() {
        let k = kinds("LIMIT", dialect: .mysql)
        XCTAssertEqual(k[0], .keyword("LIMIT"))
    }

    // AC 1.3 — LIMIT is a keyword in PG
    func test_AC1_3_dialectKeywords_pg() {
        let k = kinds("LIMIT", dialect: .postgresql)
        XCTAssertEqual(k[0], .keyword("LIMIT"))
    }

    // AC 1.3 — PRAGMA is a keyword in SQLite
    func test_AC1_3_dialectKeywords_sqlite() {
        let k = kinds("PRAGMA", dialect: .sqlite)
        XCTAssertEqual(k[0], .keyword("PRAGMA"))
    }

    // AC 1.3 — GO is a keyword (batch separator) in SQL Server
    func test_AC1_3_dialectKeywords_sqlServer_GO() {
        let k = kinds("GO", dialect: .sqlServer)
        // GO should be recognized as batch separator
        XCTAssertEqual(k[0], .batchSeparator)
    }

    // AC 1.3 — Dialect enum acceptance
    func test_AC1_3_allDialectsAccepted() {
        let dialects: [SqlDialect] = [.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle]
        for dialect in dialects {
            let tokens = tokenize("SELECT 1", dialect: dialect)
            XCTAssertFalse(tokens.isEmpty, "Dialect \(dialect) should produce tokens")
        }
    }

    // =========================================================================
    // MARK: - AC 1.4 — String and Identifier Quoting
    // =========================================================================

    // AC 1.4 — ANSI double-quote identifiers
    func test_AC1_4_ansiDoubleQuoteIdentifier() {
        let k = kinds("\"my column\"")
        XCTAssertEqual(k[0], .quotedIdentifier("my column"))
    }

    // AC 1.4 — MySQL backtick identifiers
    func test_AC1_4_mysqlBacktickIdentifier() {
        let k = kinds("`my column`", dialect: .mysql)
        XCTAssertEqual(k[0], .quotedIdentifier("my column"))
    }

    // AC 1.4 — SQLite bracket identifiers
    func test_AC1_4_sqliteBracketIdentifier() {
        let k = kinds("[my column]", dialect: .sqlite)
        XCTAssertEqual(k[0], .quotedIdentifier("my column"))
    }

    // AC 1.4 — SQL Server bracket identifiers
    func test_AC1_4_sqlServerBracketIdentifier() {
        let k = kinds("[my column]", dialect: .sqlServer)
        XCTAssertEqual(k[0], .quotedIdentifier("my column"))
    }

    // AC 1.4 — Escaped single quote in string (ANSI style: '')
    func test_AC1_4_escapedSingleQuote() {
        let k = kinds("'it''s'")
        XCTAssertEqual(k[0], .stringLiteral("it's"))
    }

    // AC 1.4 — Unterminated string produces error token
    func test_AC1_4_unterminatedString() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("'unterminated")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertFalse(nonEOF.isEmpty, "Should produce a token for unterminated string")
        XCTAssertTrue(diagnostics.hasErrors, "Unterminated string should produce an error diagnostic")
    }

    // AC 1.4 — Unterminated quoted identifier produces error
    func test_AC1_4_unterminatedQuotedIdentifier() {
        let (_, diagnostics) = tokenizeWithDiagnostics("\"unterminated")
        XCTAssertTrue(diagnostics.hasErrors)
    }

    // =========================================================================
    // MARK: - AC 1.5 — Numeric Literals
    // =========================================================================

    // AC 1.5 — Integer literal
    func test_AC1_5_integerLiteral() {
        let k = kinds("42")
        XCTAssertEqual(k[0], .integerLiteral("42"))
    }

    // AC 1.5 — Zero
    func test_AC1_5_zero() {
        let k = kinds("0")
        XCTAssertEqual(k[0], .integerLiteral("0"))
    }

    // AC 1.5 — Decimal with leading digit
    func test_AC1_5_decimalLiteral() {
        let k = kinds("3.14")
        XCTAssertEqual(k[0], .decimalLiteral("3.14"))
    }

    // AC 1.5 — Decimal with leading dot
    func test_AC1_5_decimalLeadingDot() {
        let k = kinds(".5")
        XCTAssertEqual(k[0], .decimalLiteral(".5"))
    }

    // AC 1.5 — Decimal with trailing dot
    func test_AC1_5_decimalTrailingDot() {
        let k = kinds("5.")
        XCTAssertEqual(k[0], .decimalLiteral("5."))
    }

    // AC 1.5 — Scientific notation
    func test_AC1_5_scientificNotation() {
        let k = kinds("1.5e10")
        XCTAssertEqual(k[0], .decimalLiteral("1.5e10"))
    }

    // AC 1.5 — Scientific notation with negative exponent
    func test_AC1_5_scientificNotationNegativeExp() {
        let k = kinds("2E-3")
        XCTAssertEqual(k[0], .decimalLiteral("2E-3"))
    }

    // AC 1.5 — Token preserves original text
    func test_AC1_5_preservesOriginalText() {
        let tokens = tokenize("3.14")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF[0].text, "3.14")
    }

    // =========================================================================
    // MARK: - AC 1.6 — Comment Handling
    // =========================================================================

    // AC 1.6 — Single-line comment preserved as trivia
    func test_AC1_6_singleLineComment() {
        let source = "-- this is a comment\nSELECT"
        let tokens = tokenize(source)
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 1)
        XCTAssertEqual(nonEOF[0].kind, .keyword("SELECT"))
        // Comment should be in leading trivia
        let trivia = nonEOF[0].leadingTrivia
        XCTAssertFalse(trivia.isEmpty, "Comment should be preserved as leading trivia")
    }

    // AC 1.6 — Block comment preserved as trivia
    func test_AC1_6_blockComment() {
        let source = "/* block */ SELECT"
        let tokens = tokenize(source)
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 1)
        XCTAssertEqual(nonEOF[0].kind, .keyword("SELECT"))
        XCTAssertFalse(nonEOF[0].leadingTrivia.isEmpty)
    }

    // AC 1.6 — Nested block comments in PostgreSQL
    func test_AC1_6_nestedBlockCommentsPg() {
        let source = "/* outer /* inner */ still outer */ SELECT"
        let tokens = tokenize(source, dialect: .postgresql)
        let nonEOF = tokens.filter { !$0.isEOF }
        // Should parse cleanly with PG nested comments
        XCTAssertEqual(nonEOF.count, 1)
        XCTAssertEqual(nonEOF[0].kind, .keyword("SELECT"))
    }

    // AC 1.6 — Unterminated block comment produces error
    func test_AC1_6_unterminatedBlockComment() {
        let (_, diagnostics) = tokenizeWithDiagnostics("/* unterminated")
        XCTAssertTrue(diagnostics.hasErrors, "Unterminated block comment should produce error")
    }

    // =========================================================================
    // MARK: - AC 1.7 — Whitespace Preservation
    // =========================================================================

    // AC 1.7 — Whitespace preserved in trivia model
    func test_AC1_7_whitespacePreservedAsTrivia() {
        let source = "SELECT  *"
        let tokens = tokenize(source)
        let nonEOF = tokens.filter { !$0.isEOF }
        // Whitespace between SELECT and * should be in trivia
        // The full text via trivia should reconstruct original
        let reconstructed = tokens.map(\.fullText).joined()
        XCTAssertEqual(reconstructed, source)
    }

    // AC 1.7 — Round-trip reconstruction with trivia
    func test_AC1_7_roundTripReconstruction() {
        let source = "SELECT  a , b  FROM  t  WHERE  x = 1"
        let tokens = tokenize(source)
        let reconstructed = tokens.map(\.fullText).joined()
        XCTAssertEqual(reconstructed, source)
    }

    // AC 1.7 — Round-trip with comments and newlines
    func test_AC1_7_roundTripWithCommentsAndNewlines() {
        let source = "-- header\nSELECT /* cols */ *\nFROM t"
        let tokens = tokenize(source)
        let reconstructed = tokens.map(\.fullText).joined()
        XCTAssertEqual(reconstructed, source)
    }

    // =========================================================================
    // MARK: - AC 1.8 — Streaming / Incremental (Sequence conformance)
    // =========================================================================

    // AC 1.8 — SqlLexer conforms to Sequence
    func test_AC1_8_lexerSequenceConformance() {
        var lexer = SqlLexer("SELECT 1", dialect: .ansi)
        var collected: [SqlToken] = []
        while let token = lexer.next() {
            collected.append(token)
        }
        // Should get SELECT, 1 (not EOF — Sequence stops before EOF)
        XCTAssertGreaterThanOrEqual(collected.count, 2)
        XCTAssertEqual(collected[0].kind, .keyword("SELECT"))
        XCTAssertEqual(collected[1].kind, .integerLiteral("1"))
    }

    // AC 1.8 — Lazy iteration (for-in) works
    func test_AC1_8_lexerForInLoop() {
        var lexer = SqlLexer("SELECT a, b FROM t", dialect: .ansi)
        var count = 0
        while let _ = lexer.next() {
            count += 1
        }
        XCTAssertGreaterThan(count, 0, "Lexer should produce tokens via for-in")
    }

    // =========================================================================
    // MARK: - AC-LEX-NEW-01 — Negative Number Tokenization
    // =========================================================================

    // AC-LEX-NEW-01 — -7 produces TWO tokens: .minus at offset 0, .integerLiteral("7") at offset 1
    func test_ACLEXNEW01_negativeNumberTwoTokens() {
        let tokens = tokenize("-7")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 2, "-7 must produce exactly 2 tokens")
        XCTAssertEqual(nonEOF[0].kind, .minus)
        XCTAssertEqual(nonEOF[1].kind, .integerLiteral("7"))
        // Position check
        XCTAssertEqual(nonEOF[0].range.start.offset, 0)
        XCTAssertEqual(nonEOF[1].range.start.offset, 1)
    }

    // AC-LEX-NEW-01 — -3.14 produces .minus + .decimalLiteral
    func test_ACLEXNEW01_negativeDecimalTwoTokens() {
        let tokens = tokenize("-3.14")
        let nonEOF = tokens.filter { !$0.isEOF }
        XCTAssertEqual(nonEOF.count, 2)
        XCTAssertEqual(nonEOF[0].kind, .minus)
        XCTAssertEqual(nonEOF[1].kind, .decimalLiteral("3.14"))
    }
}
