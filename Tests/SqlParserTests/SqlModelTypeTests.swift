import XCTest
import ParserCore
@testable import SqlParser

/// Structural rules for SQL model types: conformances, value semantics and naming.
final class SqlModelTypeTests: XCTestCase {

  // MARK: - Conformances

  func test_expressionResult_codableRoundTrip() throws {
    let original = SqlParser().parseExpression("1 + 2")
    let decoded = try JSONDecoder().decode(ExpressionResult.self, from: JSONEncoder().encode(original))
    XCTAssertEqual(decoded, original)
  }

  func test_stringEscapeStyle_codableRoundTrip() throws {
    let original: [StringEscapeStyle] = [.doubledSingleQuote, .backslashAndDoubled]
    let decoded = try JSONDecoder().decode([StringEscapeStyle].self, from: JSONEncoder().encode(original))
    XCTAssertEqual(decoded, original)
  }

  // MARK: - Box

  func test_box_isValueType() {
    XCTAssertFalse(type(of: Box(1) as Any) is AnyClass)
  }

  func test_box_encodesAsWrappedValue() throws {
    let json = String(decoding: try JSONEncoder().encode([Box(1), Box(2)]), as: UTF8.self)
    XCTAssertEqual(json, "[1,2]")
    XCTAssertEqual(try JSONDecoder().decode([Box<Int>].self, from: Data("[1,2]".utf8)), [Box(1), Box(2)])
  }

  func test_box_equatable() {
    XCTAssertEqual(Box("a"), Box("a"))
    XCTAssertNotEqual(Box("a"), Box("b"))
  }

  func test_nestedAndAbsentBoxes_roundTripThroughCodable() throws {
    let sources = [
      "SELECT a FROM t",
      "SELECT a FROM t UNION SELECT b FROM u",
      "SELECT a FROM (SELECT b FROM (SELECT c FROM t) AS x) AS y WHERE EXISTS (SELECT 1 FROM u)",
      "WITH w AS (SELECT a FROM t) SELECT a FROM w",
      "SELECT a FROM t FOR UPDATE OF t, u WAIT 5 SECONDS FOR SHARE NOWAIT FOR KEY SHARE SKIP LOCKED",
    ]
    for source in sources {
      let value = try XCTUnwrap(SqlParser().parse(source).value, source)
      let decoded = try JSONDecoder().decode(StatementListNode.self, from: JSONEncoder().encode(value))
      XCTAssertEqual(decoded, value, source)
    }
  }

  func test_queryWithoutLocks_hasNoneInItsJSON() throws {
    let value = try XCTUnwrap(SqlParser().parse("SELECT a FROM t LIMIT 1").value)
    // So a tree that was saved before there were locks can still be read, and looks the same today.
    XCTAssertFalse(String(decoding: try JSONEncoder().encode(value), as: UTF8.self).contains("locks"))
    XCTAssertEqual(SelectNode(columns: [], range: .empty).locks, nil)
  }

  // MARK: - Names

  func test_createTableColumns_areSqlColumnDefinition() throws {
    let statement = try XCTUnwrap(SqlParser().parse("CREATE TABLE t (id INT)").statements.first)
    guard case .createTable(let node) = statement else { return XCTFail("expected createTable") }
    let column: SqlColumnDefinition = try XCTUnwrap(node.columns.first)
    XCTAssertEqual(column.name, "id")
  }

  func test_sqlNodes_useRange() {
    XCTAssertEqual(SavepointNode(name: "s", range: .empty).range, .empty)
  }
}
