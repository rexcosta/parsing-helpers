import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlLexerTests: XCTestCase {
    private let parser = DbmlParser()

    // MARK: - AC-TOK: Token Types

    // AC-TOK-001
    func test_AC_TOK_001_keywordTokens() {
        let keywords: [(String, DbmlTokenKind)] = [
            ("Project", .kwProject),
            ("Table", .kwTable),
            ("Enum", .kwEnum),
            ("Ref", .kwRef),
            ("TableGroup", .kwTableGroup),
            ("TablePartial", .kwTablePartial),
            ("Note", .kwNote),
            ("indexes", .kwIndexes),
            ("checks", .kwChecks),
            ("Records", .kwRecords),
            ("as", .kwAs),
            ("not", .kwNot),
            ("unique", .kwUnique),
            ("pk", .kwPk),
            ("primary", .kwPrimary),
            ("key", .kwKey),
            ("increment", .kwIncrement),
            ("default", .kwDefault),
            ("ref", .kwRefLower),
            ("note", .kwNoteLower),
            ("type", .kwType),
            ("name", .kwName),
            ("cascade", .kwCascade),
            ("restrict", .kwRestrict),
            ("set", .kwSet),
            ("no", .kwNo),
            ("action", .kwAction),
            ("delete", .kwDelete),
            ("update", .kwUpdate),
            ("headercolor", .kwHeadercolor),
            ("color", .kwColor),
            ("btree", .kwBtree),
            ("hash", .kwHash),
            ("check", .kwCheck),
        ]
        for (text, expectedKind) in keywords {
            let tokens = parser.tokenize(text)
            let nonTrivia = tokens.filter { $0.kind != .whitespace && $0.kind != .newline && $0.kind != .eof }
            XCTAssertEqual(nonTrivia.first?.kind, expectedKind, "Expected \(expectedKind) for '\(text)'")
        }
    }

    func test_AC_TOK_001_keywordsInAnyCase() {
        let texts: [(String, DbmlTokenKind)] = [
            ("project", .kwProject), ("TABLE", .kwTable), ("enum", .kwEnum), ("REF", .kwRef), ("tablegroup", .kwTableGroup),
            ("Tablepartial", .kwTablePartial), ("NOTE", .kwNote), ("Indexes", .kwIndexes), ("CHECKS", .kwChecks), ("records", .kwRecords),
            ("As", .kwAs), ("NOT", .kwNot), ("PK", .kwPk), ("Primary", .kwPrimary), ("CASCADE", .kwCascade), ("headerColor", .kwHeadercolor),
        ]
        for (text, kind) in texts {
            XCTAssertEqual(parser.tokenize(text)[0].kind, kind, text)
            XCTAssertEqual(parser.tokenize(text)[0].literal, text)
        }
        XCTAssertEqual(parser.tokenize("tables \"table\" table_1").map(\.kind), [.identifier, .quotedIdentifier, .identifier, .eof])
    }

    // AC-TOK-002
    func test_AC_TOK_002_punctuationTokens() {
        let tokens = parser.tokenize("{ } [ ] ( ) : , . ; ~ +")
        let kinds = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }.map(\.kind)
        XCTAssertEqual(kinds, [
            .leftBrace, .rightBrace,
            .leftBracket, .rightBracket,
            .leftParen, .rightParen,
            .colon, .comma, .dot, .semicolon, .tilde, .plus,
        ])
    }

    // AC-TOK-003
    func test_AC_TOK_003_relationshipOperatorTokens() {
        let tokens = parser.tokenize("< > - <>")
        let kinds = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }.map(\.kind)
        XCTAssertEqual(kinds, [.lessThan, .greaterThan, .dash, .manyToMany])
    }

    func test_AC_TOK_003_optionalSides() {
        let tokens = parser.tokenize("?< -? ?<>?")
        XCTAssertEqual(tokens.map(\.kind), [
            .questionMark, .lessThan, .dash, .questionMark, .questionMark, .manyToMany, .questionMark, .eof,
        ])
    }

    // AC-TOK-004
    func test_AC_TOK_004_singleQuotedStringLiteral() {
        let tokens = parser.tokenize("'hello world'")
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertEqual(tokens[0].stringValue, "hello world")
    }

    // AC-TOK-005
    func test_AC_TOK_005_doubleQuotedIdentifier() {
        let tokens = parser.tokenize("\"my column\"")
        XCTAssertEqual(tokens[0].kind, .quotedIdentifier)
        XCTAssertEqual(tokens[0].stringValue, "my column")
    }

    // AC-TOK-006
    func test_AC_TOK_006_backtickExpressionLiteral() {
        let tokens = parser.tokenize("`NOW()`")
        XCTAssertEqual(tokens[0].kind, .expressionLiteral)
        XCTAssertEqual(tokens[0].stringValue, "NOW()")
    }

    func test_AC_TOK_006_expressionOfSeveralLines() {
        let tokens = parser.tokenize("`a > 0\r\n  AND b` c")
        XCTAssertEqual(tokens.map(\.kind), [.expressionLiteral, .identifier, .eof])
        XCTAssertEqual(tokens[0].stringValue, "a > 0\n  AND b")
        XCTAssertEqual(tokens[1].range.start, SourcePosition(offset: 17, line: 1, column: 9))
        // Without the closing `, it ends with its line
        XCTAssertEqual(parser.tokenize("`a > 0\nb").map(\.kind), [.expressionLiteral, .newline, .identifier, .eof])
    }

    // AC-TOK-007
    func test_AC_TOK_007_multiLineString() {
        let tokens = parser.tokenize("'''line1\nline2\nline3'''")
        XCTAssertEqual(tokens[0].kind, .multiLineString)
        let value = tokens[0].stringValue ?? ""
        XCTAssertTrue(value.contains("line1"))
        XCTAssertTrue(value.contains("line2"))
        XCTAssertTrue(value.contains("line3"))
    }

    func test_AC_TOK_007_lineBreaks() {
        for lineBreak in ["\n", "\r", "\r\n"] {
            let tokens = parser.tokenize("'''a\(lineBreak)b''' x")
            XCTAssertEqual(tokens[0].stringValue, "a\nb")
            XCTAssertEqual(tokens[1].range.start.line, 1)
            XCTAssertEqual(tokens[1].range.start.column, 5)
        }
    }

    func test_AC_TOK_007_indentation() {
        // The indentation of all lines goes away, and the lines without a text at both ends, also the one of the closing quotes
        let texts = [
            "\n    a\n  ": "a", "\n\n    a\n      b\n\n    c\n\n  ": "a\n  b\n\nc", "\n\t\ta\n\t\tb\n\t": "a\nb",
            "a\n  b": "a\n  b", "  a": "a", "\n      \n  \n    a\n      \n    b\n      \n  ": "a\n  \nb", "   ": "", "\n  \n": "", "": "",
        ]
        for (text, value) in texts {
            XCTAssertEqual(parser.tokenize("'''\(text)'''").map(\.stringValue), [value, nil], text)
        }
    }

    // AC-TOK-008
    func test_AC_TOK_008_unquotedIdentifiers() {
        let tokens = parser.tokenize("users my_table _private")
        let nonTrivia = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }
        XCTAssertEqual(nonTrivia.count, 3)
        for token in nonTrivia {
            XCTAssertEqual(token.kind, .identifier)
        }
        XCTAssertEqual(nonTrivia[0].literal, "users")
        XCTAssertEqual(nonTrivia[1].literal, "my_table")
        XCTAssertEqual(nonTrivia[2].literal, "_private")
    }

    func test_AC_TOK_008_digitsInFront() {
        let tokens = parser.tokenize("2fa_secret 1st.id 1_000 0x1F 1e 12年 1e21e2 5E2fa 1e12年").dropLast()
        XCTAssertEqual(tokens.map(\.literal), ["2fa_secret", "1st", ".", "id", "1_000", "0x1F", "1e", "12年", "1e21e2", "5E2fa", "1e12年"])
        XCTAssertEqual(Set(tokens.map(\.kind)), [.identifier, .dot])
    }

    // AC-TOK-009
    func test_AC_TOK_009_singleLineComment() {
        let tokens = parser.tokenize("// this is a comment\nTable")
        XCTAssertEqual(tokens[0].kind, .comment)
        XCTAssertTrue(tokens[0].literal.contains("this is a comment"))
    }

    // AC-TOK-010
    func test_AC_TOK_010_integerLiterals() {
        let tokens = parser.tokenize("42 0 99999")
        let nonTrivia = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }
        XCTAssertEqual(nonTrivia.count, 3)
        for token in nonTrivia {
            XCTAssertEqual(token.kind, .integerLiteral)
        }
        XCTAssertEqual(nonTrivia[0].literal, "42")
        XCTAssertEqual(nonTrivia[1].literal, "0")
        XCTAssertEqual(nonTrivia[2].literal, "99999")
    }

    // AC-TOK-011
    func test_AC_TOK_011_decimalLiterals() {
        let tokens = parser.tokenize("3.14")
        XCTAssertEqual(tokens[0].kind, .decimalLiteral)
        XCTAssertEqual(tokens[0].literal, "3.14")
    }

    func test_AC_TOK_011_decimalForms() {
        let texts = [".5", "5.", "1e2", "1.5E-3", "2e+10", ".5e1"]
        for text in texts {
            let tokens = parser.tokenize("(\(text), 1)")
            XCTAssertEqual(tokens.map(\.literal), ["(", text, ",", "1", ")", ""], text)
            XCTAssertEqual(tokens[1].kind, .decimalLiteral, text)
        }
        XCTAssertEqual(parser.tokenize(".5").map(\.kind), [.decimalLiteral, .eof])
        // The dot between two names
        XCTAssertEqual(parser.tokenize("a.5 \"a\".5 5.id 5.\"id\" 5.(id) café.5 (a).5 5.é").map(\.literal), [
            "a", ".", "5", "\"a\"", ".", "5", "5", ".", "id", "5", ".", "\"id\"", "5", ".", "(", "id", ")",
            "café", ".", "5", "(", "a", ")", ".", "5", "5", ".", "é", "",
        ])
    }

    // AC-TOK-012
    func test_AC_TOK_012_booleanLiterals() {
        let tokens = parser.tokenize("true false")
        let nonTrivia = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }
        XCTAssertEqual(nonTrivia[0].kind, .boolLiteral)
        XCTAssertEqual(nonTrivia[0].literal, "true")
        XCTAssertEqual(nonTrivia[1].kind, .boolLiteral)
        XCTAssertEqual(nonTrivia[1].literal, "false")
        XCTAssertEqual(parser.tokenize("TRUE False").map(\.kind), [.boolLiteral, .boolLiteral, .eof])
        XCTAssertEqual(parser.tokenize("TRUE False").map(\.stringValue), ["true", "false", nil])
    }

    // AC-TOK-013
    func test_AC_TOK_013_nullLiteral() {
        let tokens = parser.tokenize("null NULL")
        XCTAssertEqual(tokens.map(\.kind), [.nullLiteral, .nullLiteral, .eof])
    }

    // AC-TOK-014
    func test_AC_TOK_014_hexColorLiterals() {
        let tokens = parser.tokenize("#FF0000 #3498db")
        let nonTrivia = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }
        XCTAssertEqual(nonTrivia[0].kind, .hexColorLiteral)
        XCTAssertEqual(nonTrivia[0].literal, "#FF0000")
        XCTAssertEqual(nonTrivia[1].kind, .hexColorLiteral)
        XCTAssertEqual(nonTrivia[1].literal, "#3498db")
    }

    // AC-TOK-015
    func test_AC_TOK_015_dotToken() {
        let tokens = parser.tokenize("schema.table.column")
        let kinds = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }.map(\.kind)
        XCTAssertEqual(kinds, [.identifier, .dot, .kwTable, .dot, .identifier])
    }

    // AC-TOK-016
    func test_AC_TOK_016_newlineTokens() {
        let tokens = parser.tokenize("a\nb\nc")
        XCTAssertEqual(tokens[0].kind, .identifier)
        XCTAssertEqual(tokens[1].kind, .newline)
        XCTAssertEqual(tokens[2].kind, .identifier)
        XCTAssertEqual(tokens[2].range.start.line, 1)
        XCTAssertEqual(tokens[3].kind, .newline)
        XCTAssertEqual(tokens[4].kind, .identifier)
        XCTAssertEqual(tokens[4].range.start.line, 2)
    }

    // AC-TOK-017
    func test_AC_TOK_017_whitespaceConsumed() {
        let tokens = parser.tokenize("Table    users")
        let nonTrivia = tokens.filter { $0.kind != .whitespace && $0.kind != .eof }
        XCTAssertEqual(nonTrivia.count, 2)
        XCTAssertEqual(nonTrivia[0].kind, .kwTable)
        XCTAssertEqual(nonTrivia[1].kind, .identifier)
    }

    // AC-TOK-018
    func test_AC_TOK_018_eofToken() {
        let tokens = parser.tokenize("Table")
        XCTAssertTrue(tokens.last!.isEOF)
        XCTAssertEqual(tokens.last!.kind, .eof)
    }

    // AC-TOK-038
    func test_AC_TOK_038_escapes() {
        let texts = [
            #"it\'s"#: "it's",
            #"a\\"#: #"a\"#,
            #"\"a\" \`b\`"#: "\"a\" `b`",
            #"1\n2\t3\r4\05\b6\v7\f8"#: "1\n2\t3\r4\u{0}5\u{8}6\u{B}7\u{C}8",
            #"\u0041\u00e9\uD83D\uDE00"#: "Aé😀",
            #"\uD83D-\uDE00"#: "\u{FFFD}-\u{FFFD}",
            #"\uD83D\uD83D\uDE00"#: "\u{FFFD}😀",
            #"\uD83D-uDE00"#: "\u{FFFD}-uDE00",
            #"\uD83D\tDE00"#: "\u{FFFD}\tDE00",
            #"\u+123\u-000"#: #"\u+123\u-000"#,
            #"\users"#: #"\users"#,
            #"a\ b\qc\年"#: #"a\ bqc年"#,
            "a\\\nb\\\r\nc": "abc",
        ]
        for (text, value) in texts {
            for quote in ["'", "\"", "'''"] {
                let source = quote + text + quote
                var lexer = DbmlLexer(source + " x")
                let tokens = lexer.tokenize()
                XCTAssertEqual(tokens.map(\.literal), [source, "x", ""])
                XCTAssertEqual(tokens[0].stringValue, value, source)
                XCTAssertEqual(tokens[1].range.start.line, text.contains("\n") ? 2 : 0, source)
                XCTAssertTrue(lexer.diagnostics.isEmpty, source)
            }
        }
        XCTAssertEqual(parser.tokenize(#"`a\n\'`"#)[0].stringValue, #"a\n\'"#)
        XCTAssertEqual(parser.tokenize(#"'\u12"#)[0].stringValue, #"\u12"#)
    }

    // MARK: - AC-TOK: Source Position Tracking

    // AC-TOK-019
    func test_AC_TOK_019_sourceRangeCorrectness() {
        let tokens = parser.tokenize("Table users")
        XCTAssertEqual(tokens[0].range.start.line, 0)
        XCTAssertEqual(tokens[0].range.start.column, 0)
        XCTAssertEqual(tokens[0].range.start.offset, 0)
        XCTAssertEqual(tokens[0].range.end.offset, 5)
        let usersToken = tokens.first { $0.kind == .identifier }!
        XCTAssertEqual(usersToken.range.start.column, 6)
        XCTAssertEqual(usersToken.range.start.offset, 6)
    }

    // AC-TOK-020
    func test_AC_TOK_020_substringExtraction() {
        let source = "Table users"
        let tokens = parser.tokenize(source)
        XCTAssertEqual(tokens[0].range.substring(from: source), "Table")
        let usersToken = tokens.first { $0.kind == .identifier }!
        XCTAssertEqual(usersToken.range.substring(from: source), "users")
    }

    // AC-TOK-020
    func test_AC_TOK_020_everyToken() {
        let source = "Table \"a b\" {\r id int [note: 'it\\'s', default: `now()`] // é\r\n /* 😀\r */ x.y #3498db 1.5\n\r}\r"
        let tokens = parser.tokenize(source)
        XCTAssertEqual(tokens.filter { $0.kind == .newline }.map(\.literal), ["\r", "\r\n", "\n", "\r", "\r"])
        for token in tokens { XCTAssertEqual(token.range.substring(from: source), token.literal, "\(token.kind)") }
    }

    // AC-TOK-021
    func test_AC_TOK_021_multiLineByteOffsets() {
        let source = "Table\nEnum"
        let tokens = parser.tokenize(source)
        let enumToken = tokens.first { $0.kind == .kwEnum }!
        XCTAssertEqual(enumToken.range.start.line, 1)
        XCTAssertEqual(enumToken.range.start.column, 0)
    }

    // AC-TOK-022
    func test_AC_TOK_022_tildeToken() {
        let tokens = parser.tokenize("~")
        XCTAssertEqual(tokens[0].kind, .tilde)
    }

    // MARK: - AC-TOK: Lexer Edge Cases

    // AC-TOK-023
    func test_AC_TOK_023_emptyInput() {
        var lexer = DbmlLexer("")
        let tokens = lexer.tokenize()
        XCTAssertEqual(tokens.count, 1)
        XCTAssertTrue(tokens[0].isEOF)
        XCTAssertTrue(lexer.diagnostics.isEmpty)
    }

    // AC-TOK-024
    func test_AC_TOK_024_whitespaceOnlyInput() {
        var lexer = DbmlLexer("   \t  \n  ")
        let tokens = lexer.tokenize()
        XCTAssertTrue(tokens.last!.isEOF)
        XCTAssertTrue(lexer.diagnostics.isEmpty)
        for token in tokens where !token.isEOF {
            XCTAssertTrue(token.kind == .whitespace || token.kind == .newline,
                          "Expected whitespace or newline, got \(token.kind)")
        }
    }

    // AC-TOK-025
    func test_AC_TOK_025_crlfNewlines() {
        let tokens = parser.tokenize("a\r\nb")
        let bToken = tokens.first { $0.kind == .identifier && $0.literal == "b" }!
        XCTAssertEqual(bToken.range.start.line, 1)
    }

    // AC-TOK-026
    func test_AC_TOK_026_bareCR() {
        let tokens = parser.tokenize("a\rb")
        let bToken = tokens.first { $0.kind == .identifier && $0.literal == "b" }!
        XCTAssertEqual(bToken.range.start.line, 1)
    }

    // AC-TOK-027
    func test_AC_TOK_027_utf8BOM() {
        let bom = "\u{FEFF}"
        var lexer = DbmlLexer(bom + "Table")
        let tokens = lexer.tokenize()
        let tableTokens = tokens.filter { $0.kind == .kwTable }
        XCTAssertEqual(tableTokens.count, 1)
        XCTAssertEqual(tableTokens[0].literal, "Table")
        XCTAssertEqual(tableTokens[0].range.start.offset, 3)
    }

    // AC-TOK-028
    func test_AC_TOK_028_unicodeContent() {
        let source = "'hello \u{4E16}\u{754C}'"
        let tokens = parser.tokenize(source)
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertTrue(tokens[0].stringValue?.contains("\u{4E16}\u{754C}") ?? false)
        let extracted = tokens[0].range.substring(from: source)
        XCTAssertEqual(extracted, source)
    }

    // AC-TOK-029
    func test_AC_TOK_029_veryLongString() {
        let longContent = String(repeating: "x", count: 10_000)
        let source = "'\(longContent)'"
        var lexer = DbmlLexer(source)
        let tokens = lexer.tokenize()
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertEqual(tokens[0].stringValue, longContent)
        XCTAssertTrue(lexer.diagnostics.isEmpty)
    }

    // AC-TOK-030
    func test_AC_TOK_030_consecutiveComments() {
        let tokens = parser.tokenize("// comment 1\n// comment 2")
        let comments = tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 2)
    }

    // MARK: - AC-TOK: Lexer Error Recovery

    // AC-TOK-031
    func test_AC_TOK_031_unterminatedString() {
        var lexer = DbmlLexer("'hello")
        let tokens = lexer.tokenize()
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertEqual(tokens[0].stringValue, "hello")
        XCTAssertTrue(lexer.diagnostics.errors.contains(where: {
            $0.code == DbmlDiagnosticCode.unterminatedString.rawValue
        }))
    }

    // AC-TOK-032
    func test_AC_TOK_032_unterminatedQuotedIdentifier() {
        var lexer = DbmlLexer("\"hello")
        let tokens = lexer.tokenize()
        XCTAssertEqual(tokens[0].kind, .quotedIdentifier)
        XCTAssertTrue(lexer.diagnostics.errors.contains(where: {
            $0.code == DbmlDiagnosticCode.unterminatedQuotedIdentifier.rawValue
        }))
    }

    // AC-TOK-033
    func test_AC_TOK_033_unterminatedExpression() {
        var lexer = DbmlLexer("`expr")
        let tokens = lexer.tokenize()
        XCTAssertEqual(tokens[0].kind, .expressionLiteral)
        XCTAssertTrue(lexer.diagnostics.errors.contains(where: {
            $0.code == DbmlDiagnosticCode.unterminatedExpression.rawValue
        }))
    }

    // AC-TOK-034
    func test_AC_TOK_034_unterminatedMultiLineString() {
        var lexer = DbmlLexer("'''hello")
        let tokens = lexer.tokenize()
        XCTAssertEqual(tokens[0].kind, .multiLineString)
        XCTAssertTrue(lexer.diagnostics.errors.contains(where: {
            $0.code == DbmlDiagnosticCode.unterminatedMultiLineString.rawValue
        }))
    }

    // AC-TOK-035
    func test_AC_TOK_035_unexpectedCharacter() {
        for text in ["@", "/", "/ *"] {
            var lexer = DbmlLexer(text)
            let tokens = lexer.tokenize()
            XCTAssertEqual(tokens[0].kind, .unknown, text)
            XCTAssertTrue(lexer.diagnostics.errors.contains(where: {
                $0.code == DbmlDiagnosticCode.unexpectedCharacter.rawValue
            }), text)
        }
    }

    // AC-TOK-036
    func test_AC_TOK_036_multipleDistinctLexerErrors() {
        var lexer = DbmlLexer("@ $ \\")
        let tokens = lexer.tokenize()
        let unknowns = tokens.filter { $0.kind == .unknown }
        XCTAssertEqual(unknowns.count, 3)
        XCTAssertTrue(lexer.diagnostics.errors.count >= 3)
    }

    // AC-TOK-037
    func test_AC_TOK_037_invalidHexColor() {
        var lexer = DbmlLexer("#ZZZZZZ")
        let tokens = lexer.tokenize()
        XCTAssertEqual(tokens[0].kind, .unknown)
        XCTAssertTrue(lexer.diagnostics.errors.contains(where: {
            $0.code == DbmlDiagnosticCode.invalidHexColor.rawValue
        }))
    }
}
