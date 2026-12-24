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
}
