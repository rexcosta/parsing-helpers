import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlCheckConstraintTests: XCTestCase {
  private let parser = DbmlParser()

  // AC-CHK-001
  func test_AC_CHK_001_basicCheckConstraint() {
    let result = parser.parse("Table orders {\n  amount decimal\n  `amount > 0`\n}")
    let table = result.schema!.tables.first!
    XCTAssertEqual(table.checkConstraints.count, 1)
    XCTAssertEqual(table.checkConstraints.first!.expression, "amount > 0")
    XCTAssertNil(table.checkConstraints.first!.name)
  }

  // AC-CHK-002
  func test_AC_CHK_002_namedCheckConstraint() {
    let result = parser.parse("Table orders {\n  amount decimal\n  `amount > 0` [name: 'positive_amount']\n}")
    let chk = result.schema!.tables.first!.checkConstraints.first!
    XCTAssertEqual(chk.expression, "amount > 0")
    XCTAssertEqual(chk.name, "positive_amount")
  }

  // AC-CHK-003
  func test_AC_CHK_003_multipleCheckConstraints() {
    let result = parser.parse("Table t {\n  a int\n  `a > 0`\n  `a < 100`\n}")
    let checks = result.schema!.tables.first!.checkConstraints
    XCTAssertEqual(checks.count, 2)
    XCTAssertEqual(checks[0].expression, "a > 0")
    XCTAssertEqual(checks[1].expression, "a < 100")
  }

  // AC-CHK-004
  func test_AC_CHK_004_sourceRange() {
    let source = "Table t {\n  a int\n  `a > 0` [name: 'pos']\n}"
    let result = parser.parse(source)
    let chk = result.schema!.tables.first!.checkConstraints.first!
    XCTAssertTrue(chk.range.start.line >= 0)
    XCTAssertTrue(chk.range.end.offset > chk.range.start.offset)
  }

  // AC-CHK-005
  func test_AC_CHK_005_checksBlock() {
    let source = """
      Table orders {
        amount decimal
        checks {
          `amount > 0` [name: 'positive']
          `amount < 100`
        }
        note varchar
        `note <> ''`
      }
      """
    let result = parser.parse(source)
    let table = result.schema!.tables.first!
    XCTAssertEqual(result.diagnostics.map(\.message), [])
    XCTAssertEqual(table.columns.map(\.name), ["amount", "note"])
    XCTAssertEqual(table.checkConstraints.map(\.expression), ["amount > 0", "amount < 100", "note <> ''"])
    XCTAssertEqual(table.checkConstraints.map(\.name), ["positive", nil, nil])
    XCTAssertEqual(table.checkConstraints.first?.range.substring(from: source), "`amount > 0` [name: 'positive']")
    XCTAssertEqual(result.ast!.children.first?.children.map(\.kind), [.column, .checkConstraint, .checkConstraint, .column, .checkConstraint])
  }
}
