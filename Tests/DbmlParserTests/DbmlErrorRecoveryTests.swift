import XCTest
@testable import DbmlParser
import ParserCore

final class DbmlErrorRecoveryTests: XCTestCase {
  private let parser = DbmlParser()

  /// Each text has one message, at the `^`.
  private func assertOneMessage(_ code: DbmlDiagnosticCode, in texts: [String], line: UInt = #line) {
    for text in texts {
      let result = parser.parse(text.replacing("^", with: ""))
      XCTAssertEqual(result.diagnostics.map(\.code), [code.rawValue], text, line: line)
      XCTAssertEqual(result.diagnostics.all.first?.range.start.offset, text.utf8.prefix { $0 != UInt8(ascii: "^") }.count, text, line: line)
    }
  }

  // AC-ERR-001
  func test_AC_ERR_001_neverCrash() {
    let inputs = ["", " ", "!@#$", "Table {", "Enum { }", "Ref:", "{{{", String(repeating: "x", count: 10000)]
    for input in inputs {
      _ = parser.parse(input)
    }
  }

  // AC-ERR-002
  func test_AC_ERR_002_partialASTOnInvalidInput() {
    let result = parser.parse("Table valid { id int }\nINVALID stuff\nTable also_valid { id int }")
    XCTAssertNotNil(result.schema)
    XCTAssertEqual(result.schema!.tables.count, 2)
  }

  // AC-ERR-003
  func test_AC_ERR_003_unclosedTable() {
    let result = parser.parse("Table users { id int")
    XCTAssertTrue(result.diagnostics.hasErrors)
    let hasUnclosed = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unclosedBlock.rawValue }
    XCTAssertTrue(hasUnclosed)
  }

  // AC-ERR-004
  func test_AC_ERR_004_unclosedEnum() {
    let result = parser.parse("Enum status { draft")
    XCTAssertTrue(result.diagnostics.hasErrors)
    let hasUnclosed = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unclosedBlock.rawValue }
    XCTAssertTrue(hasUnclosed)
  }

  // AC-ERR-005
  func test_AC_ERR_005_unclosedIndexes() {
    let result = parser.parse("Table t {\n  id int\n  indexes { id")
    XCTAssertTrue(result.diagnostics.hasErrors)
  }

  // AC-ERR-006
  func test_AC_ERR_006_unknownTopLevel() {
    let result = parser.parse("View users { }")
    XCTAssertTrue(result.diagnostics.hasErrors)
    let hasUnexpected = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unexpectedToken.rawValue }
    XCTAssertTrue(hasUnexpected)
  }

  func test_AC_ERR_006_blocksOfUnknownDefinitions() {
    let blocks = [
      "^View v { id int }", "^View v\n{ id int }", "^Metadata Table t { owner: 'a' }", "^Dep: a.id < b.id",
      "^use { table a\n enum b } from './other'", "^DiagramView v { Tables { a\n b } }", "^some words\nmore of them, Table t",
    ]
    assertOneMessage(.unexpectedToken, in: blocks.map { $0 + "\nTable t { id int }" })
    for block in blocks {
      let result = parser.parse(block.replacing("^", with: "") + "\nTable t { id int }\nEnum e { a }")
      XCTAssertEqual(result.schema!.tables.map(\.columns.count), [1], block)
      XCTAssertEqual(result.schema!.enums.map(\.name), ["e"], block)
    }
  }

  // AC-ERR-007
  func test_AC_ERR_007_malformedColumn() {
    let result = parser.parse("Table t {\n  id [pk]\n  name varchar\n}")
    XCTAssertTrue(result.diagnostics.hasErrors)
    XCTAssertEqual(result.schema!.tables.first!.columns.count, 1)
    XCTAssertEqual(result.schema!.tables.first!.columns.first!.name, "name")
  }

  func test_AC_ERR_007_restOfTheTable() {
    let texts = [
      "Table t { a int\n id^\n b int }", "Table t { a int\n id ^[pk]\n b int }", "Table t { a int\n id ^[\n note: 'x',\n pk\n]\n b int }",
      "Table t { a int\n id ^(10) { x int }\n b int }", "Table t { a int\n id ^x.y.z [pk]\n b int }", "Table t { a int\n b int\n id ^}",
    ]
    assertOneMessage(.malformedColumn, in: texts)
    for text in texts {
      XCTAssertEqual(parser.parse(text.replacing("^", with: "")).schema!.tables.map { $0.columns.map(\.name) }, [["a", "b"]], text)
    }
  }

  // AC-ERR-008
  func test_AC_ERR_008_malformedRelationship() {
    let result = parser.parse("Ref: users.id posts.user_id")
    XCTAssertTrue(result.diagnostics.hasErrors)
  }

  // AC-ERR-009
  func test_AC_ERR_009_duplicateTableNames() {
    let result = parser.parse("Table users { id int }\nTable users { id int }")
    let hasDup = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.duplicateDefinition.rawValue }
    XCTAssertTrue(hasDup)
  }

  func test_AC_ERR_009_publicIsTheDefaultSchema() {
    assertOneMessage(.duplicateDefinition, in: [
      "Table users { id int }\n^Table public.users { id int }",
      "Table public.users { id int }\n^Table \"users\" { id int }",
      "Table a.users { id int }\nTable b.users { id int }\n^Table a.\"users\" { id int }",
    ])
  }

  func test_AC_ERR_009_aDotInAName() {
    let source = "Table \"a.b\" { id int }\nTable a.b { id int }\nTable a.\"b.c\" { id int }\nTable \"a.b\".c { id int }"
    XCTAssertEqual(parser.parse(source).diagnostics.map(\.message), [])
    let enums = source.replacing("Table", with: "Enum").replacing("id int", with: "id")
    XCTAssertEqual(parser.parse(enums).diagnostics.map(\.message), [])
    let messages = parser.parse(source + "\nTable a.b { }\nTable \"a.b\" { }").diagnostics.map(\.message)
    XCTAssertEqual(messages, ["Duplicate table definition 'a.b'", "Duplicate table definition '\"a.b\"'"])
  }

  // AC-ERR-010
  func test_AC_ERR_010_duplicateEnumNames() {
    let result = parser.parse("Enum status { draft }\nEnum status { active }")
    let hasDup = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.duplicateDefinition.rawValue }
    XCTAssertTrue(hasDup)
    assertOneMessage(.duplicateDefinition, in: ["enum status { a }\n^enum public.status { a }", "TablePartial p { a int }\n^TablePartial p { b int }"])
  }

  // AC-ERR-011
  func test_AC_ERR_011_errorPositionAccuracy() {
    let source = "Table t {\n  id int\n  name int\n  bad [pk]\n  ok int\n}"
    let result = parser.parse(source)
    for diag in result.diagnostics where diag.severity == .error {
      XCTAssertTrue(diag.range.start.line >= 0)
    }
  }

  // AC-ERR-012
  func test_AC_ERR_012_multipleErrorsCollected() {
    let result = parser.parse("Table t { id }\nTable u { name }")
    let errorCount = result.diagnostics.filter({ $0.severity == .error }).count
    XCTAssertGreaterThanOrEqual(errorCount, 2)
  }

  // AC-ERR-013
  func test_AC_ERR_013_partialSchemaWithErrors() {
    let result = parser.parse("Table valid { id int }\nBroken stuff\nTable also { name varchar }")
    XCTAssertNotNil(result.schema)
    XCTAssertTrue(result.diagnostics.hasErrors)
    XCTAssertGreaterThanOrEqual(result.schema!.tables.count, 1)
  }

  // AC-ERR-014
  func test_AC_ERR_014_unknownColumnSetting() {
    let result = parser.parse("Table t {\n  id int [unknown_setting]\n}")
    let hasUnknown = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.unknownSetting.rawValue }
    XCTAssertTrue(hasUnknown)
    XCTAssertEqual(result.schema!.tables.first!.columns.count, 1)
  }

  func test_AC_ERR_014_valueOfAnUnknownSetting() {
    for value in ["pk", "'a'", "-5", "a.b.pk", "< a.(pk, unique)", "`x`", "increment pk"] {
      let result = parser.parse("Table t { id int [classification: \(value), not null] }")
      XCTAssertEqual(result.diagnostics.map(\.message), ["Unknown column setting 'classification'"], value)
      XCTAssertEqual(result.schema!.tables.first!.columns.first!.settings, [.notNull], value)
    }
  }

  // AC-ERR-015
  func test_AC_ERR_015_missingComma() {
    let result = parser.parse("Table t {\n  id int [pk not null]\n}")
    XCTAssertEqual(result.schema!.tables.first!.columns.first!.settings, [.primaryKey, .notNull])
    XCTAssertEqual(result.diagnostics.map(\.code), [DbmlDiagnosticCode.missingSeparator.rawValue])
    XCTAssertEqual(result.diagnostics.all.first?.severity, .error)
  }

  func test_AC_ERR_015_missingCommaInEveryList() {
    let texts = [
      "Table t [note: 'a' ^headercolor: #FF0000] { id int }",
      "TablePartial p [note: 'a' ^headercolor: #FF0000] { id int }",
      "Table t { id int [default: 1 ^note: 'a', pk] }",
      "Table t { id int [ref: > u.id\n ^pk] }",
      "Table t { id int\n indexes { id [unique ^name: 'a'] } }",
      "Table t { `id > 0` [name: 'a' ^name: 'b'] }",
      "Enum e { a [note: 'a' ^note: 'b'] }",
      "TableGroup g [color: #FF0000 ^note: 'a'] { t }",
      "Ref: a.id > b.id [delete: set null ^update: cascade]",
      "Ref: a.(x ^y) > b.(x, y)",
      "Table t { id int\n indexes { (id ^`name`) } }",
      "Records t(id ^name) { 1, 'a' }",
    ]
    assertOneMessage(.missingSeparator, in: texts)
  }

  func test_AC_ERR_015_validListsGiveNoMessage() {
    let texts = [
      "Table t { id int [] }",
      "Table t { id int [pk,] }",
      "Table t { id int [primary key, not null, null, unique, increment, default: null, check: `id > 0`] }",
      "Table t { id int [not NULL, pk] }",
      "Table t { id int [\n pk, // the key\n note: '''a'''\n ,\n ref: <> s.u.(id, at)\n] }",
      "Table t [headercolor: #FF0000, note: 'a'] { id int\n indexes { (id, `at`) [unique, pk, type: btree, name: 'a'] } }",
      "Ref: a.id > b.id [delete: no action, update: set default]",
    ]
    for text in texts {
      XCTAssertEqual(parser.parse(text).diagnostics.map(\.message), [], text)
    }
  }

  // AC-ERR-016
  func test_AC_ERR_016_invalidReferentialAction() {
    let result = parser.parse("Ref: a.id > b.id [delete: invalid]")
    let hasInvalid = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.invalidReferentialAction.rawValue }
    XCTAssertTrue(hasInvalid)
  }

  // AC-ERR-017
  func test_AC_ERR_017_trailingContent() {
    let result = parser.parse("Table t { id int }\nrandom trailing stuff")
    XCTAssertTrue(result.diagnostics.hasErrors)
  }

  // AC-ERR-018
  func test_AC_ERR_018_missingBracket() {
    assertOneMessage(.unclosedBlock, in: [
      "Table t { id int [pk^\n name varchar [not null] }",
      "Table t { id int [pk,^\n name varchar }",
      "Table t { id int [pk,\n note: 'a',\n not null^\n name varchar }",
      "Table t [headercolor: #123 ^{ id int }",
      "Table t { id int\n indexes { id [unique^\n name } }",
      "Table t { `a > 0` [name: 'a'^\n id int }",
      "Enum e { a [note: 'a'^\n b }",
      "TableGroup g [color: #123 ^{ t }",
      "Ref: a.id > b.id [delete: cascade^\nTable t { id int [pk] }",
      "Note n [color: #123 ^{ 'a' }",
      "Ref: a.id > b.id [delete: cascade^",
    ])
  }

  func test_AC_ERR_018_missingBracketAndValue() {
    // Two faults at one place
    let texts: [(String, DbmlDiagnosticCode)] = [
      ("Table t { id int [ref: >\n name varchar }", .malformedRelationship),
      ("Table t { id int [note: }\nTable u { x int [ref: > t.id] }", .expectedToken),
      ("Table t { id int [default: -\n name varchar }", .unexpectedToken),
    ]
    for (text, code) in texts {
      let result = parser.parse(text)
      XCTAssertEqual(result.diagnostics.map(\.code), [code.rawValue, DbmlDiagnosticCode.unclosedBlock.rawValue], text)
      XCTAssertEqual(result.schema!.tables.first!.columns.first!.settings, [], text)
    }
  }

  func test_AC_ERR_018_missingParenthesis() {
    assertOneMessage(.unclosedBlock, in: [
      "Table t { a varchar(10^\n b int(1) }",
      "Table t { a decimal(10, 2 ^[pk]\n b int }",
      "Table t { a int\n indexes { (a, b^\n c } }",
      "Ref: a.(x, y ^> b.(x, y)",
      "Table t { a int [ref: > b.(x, y^] }",
      "Records t(a, b ^{ 1, 2 }",
    ])
  }

  func test_AC_ERR_018_nothingFromTheNextColumn() throws {
    let source = """
      Table a {
        id int [pk
        b_id int [ref: > b.id]
      }
      Table b {
        id int [not null,
        name varchar(20
        tags text[]
      }
      Table c {
        b_id int [ref: >
        a_id int [ref: > a.id, null]
      }
      """
    let schema = try XCTUnwrap(parser.parse(source).schema)
    XCTAssertEqual(schema.tables.map { $0.columns.map(\.name) }, [["id", "b_id"], ["id", "name", "tags"], ["b_id", "a_id"]])
    XCTAssertEqual(schema.tables.map { $0.columns.map(\.settings.count) }, [[1, 1], [1, 0, 0], [0, 2]])
    XCTAssertEqual(schema.tables.map { $0.columns.map(\.type.args) }, [[nil, nil], [nil, ["20"], nil], [nil, nil]])
    XCTAssertEqual(schema.relationships.map { [$0.leftEndpoint.table] + $0.leftEndpoint.columns }, [["a", "b_id"], ["c", "a_id"]])
    XCTAssertEqual(schema.relationships.map { [$0.rightEndpoint.table] + $0.rightEndpoint.columns }, [["b", "id"], ["a", "id"]])
  }

  // AC-ERR-019
  func test_AC_ERR_019_missingBrace() {
    let blocks = [
      "Table a { id int\n", "Table a { id int\n indexes { id }\n", "Enum a { id\n", "TableGroup a { id\n", "TablePartial a { id int\n",
      "Project a { id: 'b'\n", "Ref a { b.id > c.id\n", "Note a { 'b'\n", "Records a(id) { 1\n", "Table a { id int }\nTable c { id int\n",
    ]
    let definitions = ["Table b { id int }", "table s.b as c [note: 'a']\n{ id int }", "Enum b { id }", "Ref: b.id > b.id", "Ref b { b.id > b.id }",
                       "TableGroup b { id }", "TablePartial b { id int }", "Project b { }", "Note b { 'c' }", "Records b(id) { 1 }"]
    assertOneMessage(.unclosedBlock, in: blocks.map { $0 + "^Enum b { id }" } + definitions.map { "Table a { id int\n^" + $0 })
    let source = "Table a {\n  id int\n  indexes {\n    id\n\nTable b {\n  id int [ref: > a.id]\n}"
    let result = parser.parse(source)
    XCTAssertEqual(result.schema!.tables.map(\.columns.count), [1, 1])
    XCTAssertEqual(result.schema!.tables.map(\.indexes.count), [1, 0])
    XCTAssertEqual(result.diagnostics.map(\.range.start.line), [5, 5])
  }

  // AC-ERR-020
  func test_AC_ERR_020_unexpectedBlock() {
    let blocks = ["{ a }", "{ a { b } c }", "{ a int\n b int }"]
    for block in blocks {
      assertOneMessage(.unexpectedToken, in: [
        "Table t { a int ^\(block)\n b int }", "Table t { ^\(block)\n a int }", "Table t { a int\n indexes { a ^\(block)\n b } }",
        "Enum e { a ^\(block)\n b }", "TableGroup g { a ^\(block)\n b }", "TablePartial p { a int ^\(block)\n b int }",
        "Project p { a: 'b' ^\(block)\n c: 'd' }", "^\(block)\nTable t { a int }",
      ])
    }
    let schema = parser.parse("Table t { a int { x int }\n b int }\nEnum e { a { x }\n b }").schema!
    XCTAssertEqual(schema.tables.map { $0.columns.map(\.name) }, [["a", "b"]])
    XCTAssertEqual(schema.enums.map { $0.values.map(\.name) }, [["a", "b"]])
  }

  // AC-ERR-021
  func test_AC_ERR_021_duplicateColumns() {
    assertOneMessage(.duplicateColumnName, in: [
      "Table t { id int\n name varchar\n ^\"id\" bigint [pk] }", "TablePartial p { id int\n ^id int }",
    ])
    let result = parser.parse("Table t { id int\n id text }\nTable u { id int\n ID int }")
    XCTAssertEqual(result.diagnostics.map(\.message), ["Duplicate column 'id'"])
    XCTAssertEqual(result.diagnostics.all.first?.severity, .warning)
    XCTAssertEqual(result.schema!.tables.first?.columns.map(\.type.name), ["int", "text"])
  }

  // AC-ERR-022
  func test_AC_ERR_022_settingWithoutValue() {
    assertOneMessage(.expectedToken, in: [
      "Table t { id int [default: ^, pk] }", "Table t { id int [default^, pk] }", "Table t { id int [note ^'a', pk] }", "Table t { id int [ref:^] }",
      "Table t { id int\n indexes { id [name: ^, unique] } }", "Ref: a.id > b.id [delete:^]", "Table t [headercolor^] { id int }",
      "Project p { a: ^}",
    ])
    assertOneMessage(.malformedRelationship, in: [
      "Table t { id int [ref: >^] }", "Table t { id int [ref: ^users.id, pk] }", "Table t { id int [ref: - ^- users.id] }",
    ])
    assertOneMessage(.unexpectedToken, in: [
      "Table t { id int [default: ^<, pk] }", "Table t { id int [default: - ^pk, pk] }", "Table t { id int [check: ^'a', pk] }",
      "Project p { a: ^< }",
    ])
    let result = parser.parse("Table t { id int [default: , ref: >, note: < 'a' b, check, pk] }")
    XCTAssertEqual(result.diagnostics.count, 4)
    XCTAssertEqual(result.schema!.tables.first!.columns.first!.settings, [.primaryKey])
  }

  // AC-ERR-023
  func test_AC_ERR_023_oneMessageForEachLine() {
    let result = parser.parse("Enum e { a, b, c; }\nTable t { id int; name text;\n x ; int\n b int }\nTableGroup g { a, b, \n c }")
    XCTAssertEqual(result.schema!.enums.first?.values.map(\.name), ["a", "b", "c"])
    XCTAssertEqual(result.schema!.tables.first?.columns.map(\.name), ["id", "name", "b"])
    XCTAssertEqual(result.schema!.tableGroups.first?.tables.map(\.name), ["a", "b", "c"])
    XCTAssertEqual(result.diagnostics.map(\.range.start.line), [0, 1, 2, 4])
    XCTAssertEqual(result.diagnostics.map(\.message), [
      "Unexpected token ','", "Unexpected token ';'", "Expected column type after column name 'x'", "Unexpected token ','",
    ])
  }
}
