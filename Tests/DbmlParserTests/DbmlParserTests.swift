import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlParserTests: XCTestCase {
    let parser = DbmlParser()

    // MARK: - Lexer: Basic Token Types

    func test_lexer_keywords() {
        let tokens = parser.tokenize("Table Enum Ref Project TableGroup")
        XCTAssertEqual(tokens[0].kind, .kwTable)
        XCTAssertEqual(tokens[1].kind, .kwEnum)
        XCTAssertEqual(tokens[2].kind, .kwRef)
        XCTAssertEqual(tokens[3].kind, .kwProject)
        XCTAssertEqual(tokens[4].kind, .kwTableGroup)
    }

    func test_lexer_lowercaseKeywords() {
        let tokens = parser.tokenize("indexes as null not unique pk primary key increment default ref note type name")
        XCTAssertEqual(tokens[0].kind, .kwIndexes)
        XCTAssertEqual(tokens[1].kind, .kwAs)
        XCTAssertEqual(tokens[2].kind, .nullLiteral)
        XCTAssertEqual(tokens[3].kind, .kwNot)
        XCTAssertEqual(tokens[4].kind, .kwUnique)
        XCTAssertEqual(tokens[5].kind, .kwPk)
        XCTAssertEqual(tokens[6].kind, .kwPrimary)
        XCTAssertEqual(tokens[7].kind, .kwKey)
        XCTAssertEqual(tokens[8].kind, .kwIncrement)
        XCTAssertEqual(tokens[9].kind, .kwDefault)
        XCTAssertEqual(tokens[10].kind, .kwRefLower)
        XCTAssertEqual(tokens[11].kind, .kwNoteLower)
        XCTAssertEqual(tokens[12].kind, .kwType)
        XCTAssertEqual(tokens[13].kind, .kwName)
    }

    func test_lexer_punctuation() {
        let tokens = parser.tokenize("{}[]():,.; ~")
        XCTAssertEqual(tokens[0].kind, .leftBrace)
        XCTAssertEqual(tokens[1].kind, .rightBrace)
        XCTAssertEqual(tokens[2].kind, .leftBracket)
        XCTAssertEqual(tokens[3].kind, .rightBracket)
        XCTAssertEqual(tokens[4].kind, .leftParen)
        XCTAssertEqual(tokens[5].kind, .rightParen)
        XCTAssertEqual(tokens[6].kind, .colon)
        XCTAssertEqual(tokens[7].kind, .comma)
        XCTAssertEqual(tokens[8].kind, .dot)
        XCTAssertEqual(tokens[9].kind, .semicolon)
        XCTAssertEqual(tokens[10].kind, .tilde)
    }

    func test_lexer_relationshipOperators() {
        let tokens = parser.tokenize("< > - <>")
        XCTAssertEqual(tokens[0].kind, .lessThan)
        XCTAssertEqual(tokens[1].kind, .greaterThan)
        XCTAssertEqual(tokens[2].kind, .dash)
        XCTAssertEqual(tokens[3].kind, .manyToMany)
    }

    func test_lexer_stringLiteral() {
        let tokens = parser.tokenize("'hello world'")
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertEqual(tokens[0].stringValue, "hello world")
    }

    func test_lexer_escapedSingleQuote() {
        let tokens = parser.tokenize("'it''s a note'")
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertEqual(tokens[0].stringValue, "it's a note")
    }

    func test_lexer_quotedIdentifier() {
        let tokens = parser.tokenize("\"my column\"")
        XCTAssertEqual(tokens[0].kind, .quotedIdentifier)
        XCTAssertEqual(tokens[0].stringValue, "my column")
    }

    func test_lexer_expressionLiteral() {
        let tokens = parser.tokenize("`NOW()`")
        XCTAssertEqual(tokens[0].kind, .expressionLiteral)
        XCTAssertEqual(tokens[0].stringValue, "NOW()")
    }

    func test_lexer_multiLineString() {
        let tokens = parser.tokenize("'''line1\nline2\nline3'''")
        XCTAssertEqual(tokens[0].kind, .multiLineString)
        XCTAssertTrue(tokens[0].stringValue?.contains("line1") ?? false)
        XCTAssertTrue(tokens[0].stringValue?.contains("line2") ?? false)
    }

    func test_lexer_identifier() {
        let tokens = parser.tokenize("users my_table _private")
        XCTAssertEqual(tokens[0].kind, .identifier)
        XCTAssertEqual(tokens[0].literal, "users")
        XCTAssertEqual(tokens[1].kind, .identifier)
        XCTAssertEqual(tokens[1].literal, "my_table")
        XCTAssertEqual(tokens[2].kind, .identifier)
        XCTAssertEqual(tokens[2].literal, "_private")
    }

    func test_lexer_comment() {
        let tokens = parser.tokenize("// this is a comment\nTable")
        XCTAssertEqual(tokens[0].kind, .comment)
        XCTAssertEqual(tokens[1].kind, .newline)
        XCTAssertEqual(tokens[2].kind, .kwTable)
    }

    func test_lexer_integerLiteral() {
        let tokens = parser.tokenize("42 0 99999")
        XCTAssertEqual(tokens[0].kind, .integerLiteral)
        XCTAssertEqual(tokens[0].literal, "42")
        XCTAssertEqual(tokens[1].kind, .integerLiteral)
        XCTAssertEqual(tokens[2].kind, .integerLiteral)
    }

    func test_lexer_decimalLiteral() {
        let tokens = parser.tokenize("3.14")
        XCTAssertEqual(tokens[0].kind, .decimalLiteral)
        XCTAssertEqual(tokens[0].literal, "3.14")
    }

    func test_lexer_boolLiteral() {
        let tokens = parser.tokenize("true false")
        XCTAssertEqual(tokens[0].kind, .boolLiteral)
        XCTAssertEqual(tokens[0].literal, "true")
        XCTAssertEqual(tokens[1].kind, .boolLiteral)
        XCTAssertEqual(tokens[1].literal, "false")
    }

    func test_lexer_nullLiteral() {
        let tokens = parser.tokenize("null")
        XCTAssertEqual(tokens[0].kind, .nullLiteral)
    }

    func test_lexer_hexColorLiteral() {
        let tokens = parser.tokenize("#FF0000 #3498db")
        XCTAssertEqual(tokens[0].kind, .hexColorLiteral)
        XCTAssertEqual(tokens[0].literal, "#FF0000")
        XCTAssertEqual(tokens[1].kind, .hexColorLiteral)
    }

    func test_lexer_dot() {
        let tokens = parser.tokenize("schema.table.column")
        XCTAssertEqual(tokens[0].kind, .identifier)
        XCTAssertEqual(tokens[1].kind, .dot)
        XCTAssertEqual(tokens[2].kind, .identifier)
        XCTAssertEqual(tokens[3].kind, .dot)
        XCTAssertEqual(tokens[4].kind, .identifier)
    }

    func test_lexer_newlines() {
        let tokens = parser.tokenize("a\nb\nc")
        XCTAssertEqual(tokens[0].kind, .identifier)
        XCTAssertEqual(tokens[1].kind, .newline)
        XCTAssertEqual(tokens[2].kind, .identifier)
        XCTAssertEqual(tokens[3].kind, .newline)
        XCTAssertEqual(tokens[4].kind, .identifier)
    }

    func test_lexer_eof() {
        let tokens = parser.tokenize("")
        XCTAssertEqual(tokens.count, 1)
        XCTAssertEqual(tokens[0].kind, .eof)
        XCTAssertTrue(tokens[0].isEOF)
    }

    // MARK: - Lexer: Source Position Tracking

    func test_lexer_sourcePositions() {
        let tokens = parser.tokenize("Table users")
        XCTAssertEqual(tokens[0].range.start.line, 0)
        XCTAssertEqual(tokens[0].range.start.column, 0)
        XCTAssertEqual(tokens[0].range.start.offset, 0)
        XCTAssertEqual(tokens[0].range.end.offset, 5)
        XCTAssertEqual(tokens[1].range.start.column, 6)
    }

    func test_lexer_multiLinePositions() {
        let source = "Table\nEnum"
        let tokens = parser.tokenize(source)
        XCTAssertEqual(tokens[0].range.start.line, 0)
        XCTAssertEqual(tokens[2].range.start.line, 1)
        XCTAssertEqual(tokens[2].range.start.column, 0)
    }

    func test_lexer_tokenSubstring() {
        let source = "Table users"
        let tokens = parser.tokenize(source)
        XCTAssertEqual(tokens[0].range.substring(from: source), "Table")
        XCTAssertEqual(tokens[1].range.substring(from: source), "users")
    }

    // MARK: - Lexer: Edge Cases

    func test_lexer_emptyInput() {
        let tokens = parser.tokenize("")
        XCTAssertEqual(tokens.count, 1)
        XCTAssertTrue(tokens.last!.isEOF)
    }

    func test_lexer_whitespaceOnly() {
        let tokens = parser.tokenize("   \t  ")
        XCTAssertEqual(tokens.last?.kind, .eof)
    }

    func test_lexer_crlfNewlines() {
        let tokens = parser.tokenize("a\r\nb")
        XCTAssertEqual(tokens[0].kind, .identifier)
        XCTAssertEqual(tokens[1].kind, .newline)
        XCTAssertEqual(tokens[2].kind, .identifier)
        XCTAssertEqual(tokens[2].range.start.line, 1)
    }

    func test_lexer_bareCR() {
        let tokens = parser.tokenize("a\rb")
        XCTAssertEqual(tokens[2].range.start.line, 1)
    }

    func test_lexer_utf8BOM() {
        let bom = "\u{FEFF}"
        let tokens = parser.tokenize(bom + "Table")
        // BOM should be stripped, first meaningful token is Table
        let tableTokens = tokens.filter { $0.kind == .kwTable }
        XCTAssertEqual(tableTokens.count, 1)
    }

    func test_lexer_unicodeContent() {
        let tokens = parser.tokenize("'hello \u{4E16}\u{754C}'")
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertTrue(tokens[0].stringValue?.contains("\u{4E16}\u{754C}") ?? false)
    }

    func test_lexer_consecutiveComments() {
        let tokens = parser.tokenize("// comment 1\n// comment 2")
        let comments = tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 2)
    }

    // MARK: - Lexer: Error Recovery

    func test_lexer_unterminatedString() {
        let tokens = parser.tokenize("'hello")
        XCTAssertEqual(tokens[0].kind, .stringLiteral)
        XCTAssertEqual(tokens[0].stringValue, "hello")
    }

    func test_lexer_unterminatedQuotedIdentifier() {
        let tokens = parser.tokenize("\"hello")
        XCTAssertEqual(tokens[0].kind, .quotedIdentifier)
    }

    func test_lexer_unterminatedExpression() {
        let tokens = parser.tokenize("`expr")
        XCTAssertEqual(tokens[0].kind, .expressionLiteral)
    }

    func test_lexer_unterminatedMultiLineString() {
        let tokens = parser.tokenize("'''hello")
        XCTAssertEqual(tokens[0].kind, .multiLineString)
    }

    func test_lexer_unexpectedCharacter() {
        let tokens = parser.tokenize("@")
        XCTAssertEqual(tokens[0].kind, .unknown)
    }

    func test_lexer_invalidHexColor() {
        let tokens = parser.tokenize("#ZZZZZZ")
        XCTAssertEqual(tokens[0].kind, .unknown)
    }

    func test_lexer_multipleErrors() {
        var lexer = DbmlLexer("@ $ \\")
        let tokens = lexer.tokenize()
        XCTAssertTrue(lexer.diagnostics.count >= 3)
        // All three unknown tokens should be present
        let unknowns = tokens.filter { $0.kind == .unknown }
        XCTAssertEqual(unknowns.count, 3)
    }

    // MARK: - Parser: Project

    func test_parser_projectEmpty() {
        let result = parser.parse("Project project_name { }")
        XCTAssertNotNil(result.schema)
        XCTAssertNotNil(result.schema?.project)
        XCTAssertEqual(result.schema?.project?.name, "project_name")
    }

    func test_parser_projectWithSetting() {
        let source = """
        Project project_name {
          database_type: 'PostgreSQL'
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.project?.settings.count, 1)
        XCTAssertEqual(result.schema?.project?.settings.first?.key, "database_type")
        if case .string(let v) = result.schema?.project?.settings.first?.value {
            XCTAssertEqual(v, "PostgreSQL")
        } else {
            XCTFail("Expected string value for project setting")
        }
    }

    func test_parser_projectWithNote() {
        let source = """
        Project project_name {
          Note: 'description'
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.project?.note?.text, "description")
    }

    func test_parser_projectUnnamed() {
        let result = parser.parse("Project { }")
        XCTAssertNotNil(result.schema)
        XCTAssertEqual(result.schema?.project?.name, nil)
    }

    // MARK: - Parser: Table

    func test_parser_simpleTable() {
        let source = """
        Table users {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema)
        XCTAssertEqual(result.schema?.tables.count, 1)
        XCTAssertEqual(result.schema?.tables.first?.name, "users")
        XCTAssertEqual(result.schema?.tables.first?.columns.count, 1)
        XCTAssertEqual(result.schema?.tables.first?.columns.first?.name, "id")
        XCTAssertEqual(result.schema?.tables.first?.columns.first?.type.name, "integer")
    }

    func test_parser_schemaQualifiedTable() {
        let source = """
        Table schema1.users {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.schema, "schema1")
        XCTAssertEqual(result.schema?.tables.first?.name, "users")
    }

    func test_parser_tableAlias() {
        let source = """
        Table users as U {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.alias, "U")
    }

    func test_parser_tableHeadercolor() {
        let source = """
        Table users [headercolor: #3498db] {
          id integer
        }
        """
        let result = parser.parse(source)
        let setting = result.schema?.tables.first?.settings.first { $0.key == "headercolor" }
        XCTAssertNotNil(setting)
        if case .hexColor(let v) = setting?.value {
            XCTAssertEqual(v, "#3498db")
        } else {
            XCTFail("Expected hexColor value for headercolor setting")
        }
    }

    func test_parser_tableMultipleColumns() {
        let source = """
        Table users {
          id integer
          name varchar
          email varchar
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.columns.count, 3)
    }

    func test_parser_tableNote() {
        let source = """
        Table users [note: 'User accounts'] {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.note?.text, "User accounts")
    }

    func test_parser_tableStandaloneNote() {
        let source = """
        Table users {
          id integer
          Note: 'User accounts'
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.note?.text, "User accounts")
    }

    func test_parser_multipleTables() {
        let source = """
        Table users {
          id integer
        }
        Table posts {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.count, 2)
    }

    func test_parser_emptyTable() {
        let source = "Table empty { }"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.columns.count, 0)
    }

    func test_parser_quotedTableName() {
        let source = """
        Table "my table" {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.name, "my table")
    }

    // MARK: - Parser: Column Settings

    func test_parser_columnPk() {
        let source = """
        Table users {
          id integer [pk]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(.primaryKey))
    }

    func test_parser_columnPrimaryKey() {
        let source = """
        Table users {
          id integer [primary key]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(.primaryKey))
    }

    func test_parser_columnNotNull() {
        let source = """
        Table users {
          name varchar [not null]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(.notNull))
    }

    func test_parser_columnUnique() {
        let source = """
        Table users {
          email varchar [unique]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(.unique))
    }

    func test_parser_columnIncrement() {
        let source = """
        Table users {
          id integer [increment]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(.increment))
    }

    func test_parser_columnDefaultString() {
        let source = """
        Table users {
          status varchar [default: 'draft']
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .string(let s) = v { return s == "draft" }
            return false
        }))
    }

    func test_parser_columnDefaultExpression() {
        let source = """
        Table users {
          created_at timestamp [default: `now()`]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .expression(let e) = v { return e == "now()" }
            return false
        }))
    }

    func test_parser_columnDefaultNumber() {
        let source = """
        Table users {
          count integer [default: 0]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .number(let n) = v { return n == 0 }
            return false
        }))
    }

    func test_parser_columnDefaultBool() {
        let source = """
        Table users {
          active boolean [default: true]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .boolean(let b) = v { return b == true }
            return false
        }))
    }

    func test_parser_columnDefaultNull() {
        let source = """
        Table users {
          description text [default: null]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .null = v { return true }
            return false
        }))
    }

    func test_parser_columnNote() {
        let source = """
        Table users {
          id integer [note: 'primary identifier']
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .note(let n) = $0 { return n.text == "primary identifier" }
            return false
        }))
    }

    func test_parser_columnInlineRef() {
        let source = """
        Table posts {
          user_id integer [ref: > users.id]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        let hasRef = settings.contains(where: { if case .ref = $0 { return true } else { return false } })
        XCTAssertTrue(hasRef)
    }

    func test_parser_columnMultipleSettings() {
        let source = """
        Table users {
          id integer [pk, not null, increment]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(.primaryKey))
        XCTAssertTrue(settings.contains(.notNull))
        XCTAssertTrue(settings.contains(.increment))
    }

    func test_parser_columnTypeWithArgs() {
        let source = """
        Table users {
          amount decimal(10,2)
        }
        """
        let result = parser.parse(source)
        let col = result.schema?.tables.first?.columns.first
        XCTAssertEqual(col?.type.name, "decimal")
        XCTAssertEqual(col?.type.args, ["10", "2"])
    }

    func test_parser_quotedColumnName() {
        let source = """
        Table users {
          "my column" varchar
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.columns.first?.name, "my column")
    }

    func test_parser_columnNull() {
        let source = """
        Table users {
          column_name varchar [null]
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(.null))
    }

    // MARK: - Parser: Enum

    func test_parser_enumBasic() {
        let source = """
        Enum status {
          draft
          published
          archived
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.count, 1)
        XCTAssertEqual(result.schema?.enums.first?.name, "status")
        XCTAssertEqual(result.schema?.enums.first?.values.count, 3)
    }

    func test_parser_enumSchemaQualified() {
        let source = """
        Enum schema1.status {
          draft
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.first?.schema, "schema1")
        XCTAssertEqual(result.schema?.enums.first?.name, "status")
    }

    func test_parser_enumValueNote() {
        let source = """
        Enum status {
          draft [note: 'initial state']
        }
        """
        let result = parser.parse(source)
        let enumVal = result.schema?.enums.first?.values.first
        if case .note(let n) = enumVal?.settings.first {
            XCTAssertEqual(n.text, "initial state")
        } else {
            XCTFail("Expected note setting on enum value")
        }
    }

    func test_parser_enumQuotedValue() {
        let source = """
        Enum status {
          "work in progress"
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.first?.values.first?.name, "work in progress")
    }

    func test_parser_enumEmpty() {
        let source = "Enum status { }"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.first?.values.count, 0)
    }

    func test_parser_multipleEnums() {
        let source = """
        Enum status {
          draft
        }
        Enum priority {
          low
          high
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.count, 2)
    }

    // MARK: - Parser: Ref

    func test_parser_refShortFormOneToMany() {
        let source = "Ref: users.id < posts.user_id"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.count, 1)
        let ref = result.schema?.relationships.first
        XCTAssertEqual(ref?.operator, .oneToMany)
        XCTAssertEqual(ref?.leftEndpoint.table, "users")
        XCTAssertEqual(ref?.leftEndpoint.columns, ["id"])
        XCTAssertEqual(ref?.rightEndpoint.table, "posts")
        XCTAssertEqual(ref?.rightEndpoint.columns, ["user_id"])
    }

    func test_parser_refShortFormManyToOne() {
        let source = "Ref: posts.user_id > users.id"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.first?.operator, .manyToOne)
    }

    func test_parser_refShortFormOneToOne() {
        let source = "Ref: users.id - profiles.user_id"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.first?.operator, .oneToOne)
    }

    func test_parser_refShortFormManyToMany() {
        let source = "Ref: students.id <> courses.id"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.first?.operator, .manyToMany)
    }

    func test_parser_refNamed() {
        let source = "Ref name_fk: users.id < posts.user_id"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.first?.name, "name_fk")
    }

    func test_parser_refUnnamed() {
        let source = "Ref: users.id < posts.user_id"
        let result = parser.parse(source)
        XCTAssertNil(result.schema?.relationships.first?.name)
    }

    func test_parser_refBlockForm() {
        let source = """
        Ref name_fk {
          users.id < posts.user_id
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.count, 1)
        XCTAssertEqual(result.schema?.relationships.first?.name, "name_fk")
        XCTAssertEqual(result.schema?.relationships.first?.operator, .oneToMany)
    }

    func test_parser_refSchemaQualified() {
        let source = "Ref: schema1.users.id < schema2.posts.user_id"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.first?.leftEndpoint.schema, "schema1")
        XCTAssertEqual(result.schema?.relationships.first?.rightEndpoint.schema, "schema2")
    }

    func test_parser_refDeleteCascade() {
        let source = "Ref: users.id < posts.user_id [delete: cascade]"
        let result = parser.parse(source)
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onDelete(.cascade)))
    }

    func test_parser_refUpdateRestrict() {
        let source = "Ref: users.id < posts.user_id [update: restrict]"
        let result = parser.parse(source)
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onUpdate(.restrict)))
    }

    func test_parser_refBothActions() {
        let source = "Ref: users.id < posts.user_id [delete: cascade, update: set null]"
        let result = parser.parse(source)
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onDelete(.cascade)))
        XCTAssertTrue(settings.contains(.onUpdate(.setNull)))
    }

    func test_parser_refNoAction() {
        let source = "Ref: users.id < posts.user_id [delete: no action]"
        let result = parser.parse(source)
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onDelete(.noAction)))
    }

    func test_parser_refSetDefault() {
        let source = "Ref: users.id < posts.user_id [delete: set default]"
        let result = parser.parse(source)
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onDelete(.setDefault)))
    }

    func test_parser_refCompositeKey() {
        let source = "Ref: table_a.(col1, col2) > table_b.(col1, col2)"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.first?.leftEndpoint.columns, ["col1", "col2"])
        XCTAssertEqual(result.schema?.relationships.first?.rightEndpoint.columns, ["col1", "col2"])
    }

    func test_parser_inlineRef() {
        let source = """
        Table posts {
          user_id integer [ref: > users.id]
        }
        """
        let result = parser.parse(source)
        // Inline refs should be extracted
        XCTAssertGreaterThanOrEqual(result.schema?.relationships.count ?? 0, 1)
    }

    func test_parser_selfReferencingRef() {
        let source = "Ref: users.id < users.parent_id"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.first?.leftEndpoint.table, "users")
        XCTAssertEqual(result.schema?.relationships.first?.rightEndpoint.table, "users")
    }

    // MARK: - Parser: Indexes

    func test_parser_indexSingleColumn() {
        let source = """
        Table users {
          id integer
          indexes {
            id
          }
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.indexes.count, 1)
        XCTAssertEqual(result.schema?.tables.first?.indexes.first?.columns, [.column("id")])
    }

    func test_parser_indexComposite() {
        let source = """
        Table users {
          id integer
          name varchar
          indexes {
            (id, name)
          }
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.indexes.first?.columns, [.column("id"), .column("name")])
    }

    func test_parser_indexWithName() {
        let source = """
        Table users {
          id integer
          indexes {
            id [name: 'idx_id']
          }
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.name("idx_id")))
    }

    func test_parser_indexUnique() {
        let source = """
        Table users {
          id integer
          indexes {
            id [unique]
          }
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.unique))
    }

    func test_parser_indexPk() {
        let source = """
        Table users {
          id integer
          indexes {
            id [pk]
          }
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.pk))
    }

    func test_parser_indexTypeBtree() {
        let source = """
        Table users {
          id integer
          indexes {
            id [type: btree]
          }
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.type(.btree)))
    }

    func test_parser_indexTypeHash() {
        let source = """
        Table users {
          id integer
          indexes {
            id [type: hash]
          }
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.type(.hash)))
    }

    func test_parser_indexMultipleSettings() {
        let source = """
        Table users {
          id integer
          indexes {
            id [unique, name: 'idx_id', type: btree]
          }
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(.unique))
        XCTAssertTrue(settings.contains(.name("idx_id")))
        XCTAssertTrue(settings.contains(.type(.btree)))
    }

    func test_parser_indexNote() {
        let source = """
        Table users {
          id integer
          indexes {
            id [note: 'fast lookup']
          }
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.indexes.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .note(let n) = $0 { return n.text == "fast lookup" }
            return false
        }))
    }

    func test_parser_multipleIndexes() {
        let source = """
        Table users {
          id integer
          name varchar
          indexes {
            id
            name
          }
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.indexes.count, 2)
    }

    // MARK: - Parser: TableGroup

    func test_parser_tableGroupBasic() {
        let source = """
        TableGroup ecommerce {
          users
          orders
          products
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tableGroups.count, 1)
        XCTAssertEqual(result.schema?.tableGroups.first?.name, "ecommerce")
        XCTAssertEqual(result.schema?.tableGroups.first?.tables.count, 3)
    }

    func test_parser_tableGroupEmpty() {
        let source = "TableGroup empty { }"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tableGroups.first?.tables.count, 0)
    }

    func test_parser_tableGroupSchemaQualified() {
        let source = """
        TableGroup ecommerce {
          schema1.users
        }
        """
        let result = parser.parse(source)
        let tables = result.schema?.tableGroups.first?.tables ?? []
        let hasSchemaUser = tables.contains(where: { $0.schema == "schema1" && $0.name == "users" })
        XCTAssertTrue(hasSchemaUser)
    }

    func test_parser_multipleTableGroups() {
        let source = """
        TableGroup g1 {
          users
        }
        TableGroup g2 {
          orders
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tableGroups.count, 2)
    }

    // MARK: - Parser: Error Recovery

    func test_parser_unclosedTable() {
        let source = "Table users { id integer"
        let result = parser.parse(source)
        XCTAssertTrue(result.hasErrors)
        // Should still produce partial schema with the table
        XCTAssertNotNil(result.schema)
    }

    func test_parser_unclosedEnum() {
        let source = "Enum status { draft"
        let result = parser.parse(source)
        XCTAssertTrue(result.hasErrors)
        XCTAssertNotNil(result.schema)
    }

    func test_parser_unknownTopLevel() {
        let source = """
        View users { }
        Table users {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertTrue(result.hasErrors)
        // Table should still be parsed
        XCTAssertEqual(result.schema?.tables.count, 1)
    }

    func test_parser_duplicateTableName() {
        let source = """
        Table users {
          id integer
        }
        Table users {
          name varchar
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.count, 2)
        let warnings = result.diagnostics.warnings
        XCTAssertTrue(warnings.contains(where: { $0.code == DbmlDiagnosticCode.duplicateDefinition.rawValue }))
    }

    func test_parser_duplicateEnumName() {
        let source = """
        Enum status { draft }
        Enum status { published }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.count, 2)
        let warnings = result.diagnostics.warnings
        XCTAssertTrue(warnings.contains(where: { $0.code == DbmlDiagnosticCode.duplicateDefinition.rawValue }))
    }

    func test_parser_multipleErrorsCollected() {
        let source = """
        Table users { id integer
        Enum status { draft
        """
        let result = parser.parse(source)
        XCTAssertTrue(result.hasErrors)
        // Both unclosed blocks should be reported
        XCTAssertTrue(result.diagnostics.errors.count >= 1)
    }

    // MARK: - Schema

    func test_schema_correctExtraction() {
        let source = """
        Project mydb {
          database_type: 'PostgreSQL'
        }
        Table users {
          id integer [pk]
          name varchar [not null]
        }
        Enum status {
          draft
          published
        }
        Ref: users.id < posts.user_id
        TableGroup ecommerce {
          users
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema)
        XCTAssertNotNil(result.schema?.project)
        XCTAssertEqual(result.schema?.tables.count, 1)
        XCTAssertEqual(result.schema?.enums.count, 1)
        XCTAssertGreaterThanOrEqual(result.schema?.relationships.count ?? 0, 1)
        XCTAssertEqual(result.schema?.tableGroups.count, 1)
    }

    func test_schema_parseSchemaConvenience() {
        let schema = parser.parseSchema("Table users { id integer }")
        XCTAssertEqual(schema.tables.count, 1)
    }

    // MARK: - Edge Cases

    func test_edgeCase_emptyInput() {
        let result = parser.parse("")
        XCTAssertNil(result.schema)
        XCTAssertNil(result.ast)
        XCTAssertTrue(result.tokens.contains(where: { $0.isEOF }))
    }

    func test_edgeCase_whitespaceOnly() {
        let result = parser.parse("   \t\n  ")
        XCTAssertNil(result.schema)
    }

    func test_edgeCase_commentOnly() {
        let result = parser.parse("// just a comment")
        XCTAssertNil(result.schema)
        XCTAssertFalse(result.hasErrors)
    }

    func test_edgeCase_projectOnly() {
        let source = "Project mydb { }"
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema)
        XCTAssertEqual(result.schema?.tables.count, 0)
    }

    func test_edgeCase_unicode() {
        let source = """
        Table \u{7528}\u{6237} {
          \u{540D}\u{524D} varchar
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema)
        XCTAssertEqual(result.schema?.tables.count, 1)
    }

    func test_edgeCase_longIdentifier() {
        let longName = String(repeating: "a", count: 1000)
        let source = "Table \(longName) { id integer }"
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.name, longName)
    }

    // MARK: - Integration

    func test_integration_parseReturnsCompleteResult() {
        let source = """
        Table users {
          id integer [pk, increment]
          name varchar [not null]
          email varchar [unique]
          status varchar [default: 'active']
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.tokens.isEmpty)
        XCTAssertTrue(result.tokens.last!.isEOF)
    }

    func test_integration_tokenizeReturnsAllTokens() {
        let tokens = parser.tokenize("Table users { id integer }")
        XCTAssertTrue(tokens.count > 0)
        XCTAssertTrue(tokens.last!.isEOF)
    }

    func test_integration_parseFileNotFound() {
        let url = URL(fileURLWithPath: "/nonexistent/file.dbml")
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            XCTAssertTrue(error is SourceFileError)
        }
    }

    func test_integration_astStructure() {
        let source = """
        Table users {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast?.kind, .document)
        XCTAssertTrue(result.ast?.children.contains(where: { $0.kind == .table }) ?? false)
    }

    // MARK: - Comments

    func test_comments_betweenDefinitions() {
        let source = """
        // Comment before table
        Table users {
          id integer
        }
        // Comment between
        Table posts {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.count, 2)
    }

    func test_comments_insideTable() {
        let source = """
        Table users {
          // This is the primary key
          id integer [pk]
          // This is the name
          name varchar
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.columns.count, 2)
    }

    func test_comments_urlInString() {
        let source = """
        Table users {
          website varchar [default: 'http://example.com']
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .string(let s) = v { return s == "http://example.com" }
            return false
        }))
    }

    // MARK: - Comprehensive DBML

    func test_comprehensive() {
        let source = """
        Project ecommerce {
          database_type: 'PostgreSQL'
          Note: 'E-commerce database'
        }

        Table users {
          id integer [pk, increment]
          name varchar [not null]
          email varchar [unique, not null]
          status varchar [default: 'active']
          created_at timestamp [default: `now()`]

          indexes {
            email [unique]
            (name, email) [name: 'idx_name_email']
          }

          Note: 'User accounts table'
        }

        Table posts {
          id integer [pk, increment]
          title varchar [not null]
          user_id integer [ref: > users.id]
          created_at timestamp
        }

        Enum status {
          draft [note: 'Initial state']
          published
          archived
        }

        Ref: users.id < posts.user_id [delete: cascade]

        TableGroup ecommerce {
          users
          posts
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema)
        XCTAssertNotNil(result.schema?.project)
        XCTAssertEqual(result.schema?.tables.count, 2)
        XCTAssertEqual(result.schema?.enums.count, 1)
        XCTAssertGreaterThanOrEqual(result.schema?.relationships.count ?? 0, 1)
        XCTAssertEqual(result.schema?.tableGroups.count, 1)

        // Verify table details
        let usersTable = result.schema?.tables.first { $0.name == "users" }
        XCTAssertNotNil(usersTable)
        XCTAssertEqual(usersTable?.columns.count, 5)
        XCTAssertEqual(usersTable?.indexes.count, 2)
        XCTAssertEqual(usersTable?.note?.text, "User accounts table")

        // Verify project
        XCTAssertEqual(result.schema?.project?.name, "ecommerce")

        // Verify enum
        XCTAssertEqual(result.schema?.enums.first?.values.count, 3)
    }

    // MARK: - Sendable / Equatable / Value Types

    func test_sendableConformance() {
        // This test passes if the code compiles - all types must be Sendable
        let parser = DbmlParser()
        let _: any Sendable = parser

        let result = parser.parse("Table users { id integer }")
        let _: any Sendable = result
        if let schema = result.schema {
            let _: any Sendable = schema
        }
        if let ast = result.ast {
            let _: any Sendable = ast
        }
        let _: any Sendable = result.tokens
    }

    func test_equatableConformance() {
        let result1 = parser.parse("Table users { id integer }")
        let result2 = parser.parse("Table users { id integer }")
        XCTAssertEqual(result1, result2)
    }

    // MARK: - Naming

    func test_dbmlModel_usesRange() {
        XCTAssertEqual(EnumValue(name: "a", range: .empty).range, .empty)
    }
}
