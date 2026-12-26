import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlCommentTests: XCTestCase {
    private let parser = DbmlParser()

    // AC-CMT-001
    func test_AC_CMT_001_commentDoesNotProduceASTNodes() {
        // Single-line comment // text is consumed by the lexer and does not produce AST nodes
        let source = """
        // this is a comment
        Table users {
          id integer
        }
        """
        let result = parser.parse(source)
        // The comment should not affect the schema — only one table, no extra nodes
        XCTAssertEqual(result.schema?.tables.count, 1)
        XCTAssertEqual(result.schema?.tables.first?.name, "users")
        // Verify the comment token exists in the token stream
        let commentTokens = result.tokens.filter { $0.kind == .comment }
        XCTAssertGreaterThanOrEqual(commentTokens.count, 1)
    }

    // AC-CMT-002
    func test_AC_CMT_002_commentsBetweenTopLevelDefinitions() {
        // Comments can appear between any top-level definitions without affecting parsing
        let source = """
        Table users {
          id integer
        }
        // separator comment
        Table posts {
          id integer
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.count, 2)
        XCTAssertEqual(result.schema?.tables[0].name, "users")
        XCTAssertEqual(result.schema?.tables[1].name, "posts")
    }

    // AC-CMT-003
    func test_AC_CMT_003_commentsBetweenColumns() {
        // Comments can appear between column definitions inside a table body without affecting parsing
        let source = """
        Table users {
          id integer
          // this is a column comment
          name varchar
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.tables.first?.columns.count, 2)
        XCTAssertEqual(result.schema?.tables.first?.columns[0].name, "id")
        XCTAssertEqual(result.schema?.tables.first?.columns[1].name, "name")
    }

    // AC-CMT-004
    func test_AC_CMT_004_commentsInsideBlockConstruct() {
        // Comments inside a block construct do not terminate the block
        let source = """
        Enum status {
          draft
          // middle comment
          published
          // end comment
          archived
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.first?.values.count, 3)
    }

    // AC-CMT-005
    func test_AC_CMT_005_trailingComment() {
        // A trailing comment on the same line after a definition does not affect parsing
        let source = """
        Table users {
          id integer [pk] // primary key
          name varchar // user name
        }
        """
        let result = parser.parse(source)
        let columns = result.schema?.tables.first?.columns ?? []
        XCTAssertEqual(columns.count, 2)
        XCTAssertEqual(columns[0].name, "id")
        XCTAssertTrue(columns[0].settings.contains(.primaryKey))
        XCTAssertEqual(columns[1].name, "name")
    }

    // AC-CMT-006
    func test_AC_CMT_006_doubleSlashInsideString() {
        // // inside a single-quoted string literal does NOT start a comment
        let source = """
        Table users {
          url varchar [default: 'http://example.com']
        }
        """
        let result = parser.parse(source)
        let settings = result.schema?.tables.first?.columns.first?.settings ?? []
        XCTAssertTrue(settings.contains(where: {
            if case .default(let v) = $0, case .string(let s) = v {
                return s == "http://example.com"
            }
            return false
        }))
    }

    // AC-CMT-007
    func test_AC_CMT_007_blockComments() {
        let source = """
        /* several lines
           Table no { id int } // */
        /* before */ Table /**/ users /* the name */ { /* in a block */
          id /* key */ integer /* , */ [pk, /* text */ note: /* text */ 'x /* y */'] /* over
          two lines */ name varchar(/* length */ 10)
          /* text */ email /***/ varchar // rest /* of the line
          indexes { /* two */ (id, /* and */ name) /* columns */ [unique] }
        }
        Ref /* its name */ r /* text */ : users.id /* text */ > /* text */ a.b /* end */
        Ref: users.name - /* over
        two lines */ a.c
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.diagnostics.map(\.message), [])
        XCTAssertEqual(result.schema?.tables.map(\.name), ["users"])
        let columns = result.schema?.tables.first?.columns ?? []
        XCTAssertEqual(columns.map(\.name), ["id", "name", "email"])
        XCTAssertEqual(columns.map(\.type.name), ["integer", "varchar", "varchar"])
        XCTAssertEqual(columns.map(\.type.args), [nil, ["10"], nil])
        XCTAssertEqual(columns.map(\.settings.count), [2, 0, 0])
        XCTAssertEqual(columns.first?.settings.first, .primaryKey)
        XCTAssertEqual(columns.first?.settings.last.flatMap { if case .note(let note) = $0 { note.text } else { nil } }, "x /* y */")
        XCTAssertEqual(result.schema?.tables.first?.indexes.map(\.columns), [[.column("id"), .column("name")]])
        XCTAssertEqual(result.schema?.relationships.map(\.name), ["r", nil])
        XCTAssertEqual(result.schema?.relationships.map(\.rightEndpoint.columns), [["b"], ["c"]])
        // They are tokens, with their text
        let comments = result.tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 23)
        for comment in comments { XCTAssertEqual(comment.range.substring(from: source), comment.literal) }
        XCTAssertEqual(comments.first?.literal, "/* several lines\n   Table no { id int } // */")
    }

    // AC-CMT-007
    func test_AC_CMT_007_whereABlockCommentEnds() {
        for (source, comments) in [
            ("/**/Table t { id int }", ["/**/"]), ("/* a /* b */Table t { id int }", ["/* a /* b */"]), ("/* * / **/Table t { id int }", ["/* * / **/"]),
            ("/*\r\n*/Table t { id int }", ["/*\r\n*/"]), ("// /*\nTable t { id int }", ["// /*"]), ("Table t { id int }/* é 😀 */// */", ["/* é 😀 */", "// */"]),
        ] {
            let result = parser.parse(source)
            XCTAssertEqual(result.diagnostics.map(\.message), [], source)
            XCTAssertEqual(result.tokens.filter { $0.kind == .comment }.map(\.literal), comments, source)
            XCTAssertEqual(result.schema?.tables.map(\.columns.count), [1], source)
        }
        // The lines go on behind it
        XCTAssertEqual(parser.parse("/*\n\r\n\r*/ Table t { }").schema?.tables.first?.range.start, SourcePosition(offset: 9, line: 3, column: 3))
    }

    // AC-CMT-008
    func test_AC_CMT_008_unterminatedBlockComment() {
        for comment in ["/* text\nTable u { id int }", "/*", "/*/", "/* *"] {
            let source = "Table t { id int }\n" + comment
            let result = parser.parse(source)
            XCTAssertEqual(result.diagnostics.map(\.code), [DbmlDiagnosticCode.unterminatedComment.rawValue], comment)
            XCTAssertEqual(result.diagnostics.map { $0.range.substring(from: source) }, [comment])
            XCTAssertEqual(result.diagnostics.map(\.severity), [.error])
            XCTAssertEqual(result.schema?.tables.map(\.name), ["t"], comment)
        }
        XCTAssertEqual(parser.parse("Table t {\n id int /* text\n}").diagnostics.map(\.code), ["unterminatedComment", "unclosedBlock"])
    }
}
