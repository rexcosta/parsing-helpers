import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlTableGroupTests: XCTestCase {
  private let parser = DbmlParser()

  // AC-GRP-001
  func test_AC_GRP_001_basicGroup() {
    let result = parser.parse("TableGroup ecommerce {\n  users\n  orders\n  products\n}")
    let group = result.schema!.tableGroups.first!
    XCTAssertEqual(group.name, "ecommerce")
    XCTAssertEqual(group.tables.count, 3)
    XCTAssertEqual(group.tables.map(\.name), ["users", "orders", "products"])
  }

  // AC-GRP-002
  func test_AC_GRP_002_groupWithColor() {
    let result = parser.parse("TableGroup ecommerce [color: #FF0000] {\n  users\n}")
    let group = result.schema!.tableGroups.first!
    XCTAssertEqual(group.settings.count, 1)
    if case .color(let c) = group.settings.first! {
      XCTAssertEqual(c, "#FF0000")
    } else {
      XCTFail("Expected .color setting")
    }
  }

  // AC-GRP-003
  func test_AC_GRP_003_schemaQualifiedRefs() {
    let result = parser.parse("TableGroup g {\n  schema1.users\n}")
    let ref = result.schema!.tableGroups.first!.tables.first!
    XCTAssertEqual(ref.schema, "schema1")
    XCTAssertEqual(ref.name, "users")
  }

  // AC-GRP-004
  func test_AC_GRP_004_groupWithNote() {
    let result = parser.parse("TableGroup g {\n  users\n  Note: 'description'\n}")
    let group = result.schema!.tableGroups.first!
    XCTAssertEqual(group.note?.text, "description")
  }

  // AC-GRP-005
  func test_AC_GRP_005_emptyGroup() {
    let result = parser.parse("TableGroup empty { }")
    XCTAssertEqual(result.schema!.tableGroups.first!.tables.count, 0)
  }

  // AC-GRP-006
  func test_AC_GRP_006_sourceRange() {
    let result = parser.parse("TableGroup g {\n  users\n}")
    let group = result.schema!.tableGroups.first!
    XCTAssertEqual(group.range.start.offset, 0)
    XCTAssertTrue(group.range.end.offset > 0)
  }

  // AC-GRP-007
  func test_AC_GRP_007_multipleGroups() {
    let result = parser.parse("TableGroup a { users }\nTableGroup b { orders }")
    XCTAssertEqual(result.schema!.tableGroups.count, 2)
    XCTAssertEqual(result.schema!.tableGroups[0].name, "a")
    XCTAssertEqual(result.schema!.tableGroups[1].name, "b")
  }

  // AC-GRP-008
  func test_AC_GRP_008_noteSetting() {
    let source = "TableGroup g [note: 'text', color: #FFF] { users }\nTableGroup h [note: 'a'] {\n  note\n  note.users\n  Note { 'b' }\n}"
    let result = parser.parse(source)
    let groups = result.schema!.tableGroups
    XCTAssertEqual(result.diagnostics.map(\.message), [])
    XCTAssertEqual(groups.map(\.note?.text), ["text", "b"])
    XCTAssertEqual(groups.map(\.note?.style), [.inlineSetting, .standaloneBlock])
    XCTAssertEqual(groups.map(\.settings), [[.color("#FFF")], []])
    XCTAssertEqual(groups.map { $0.tables.map(\.name) }, [["users"], ["note", "users"]])
    XCTAssertEqual(groups.map { $0.tables.map(\.schema) }, [[nil], [nil, "note"]])
  }
}
