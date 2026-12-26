import XCTest
@testable import DbmlParser
import ParserCore
import ParserTestUtilities

final class DbmlEdgeCaseTests: XCTestCase {
  private let parser = DbmlParser()

  // AC-EDG-001
  func test_AC_EDG_001_emptyInput() {
    let result = parser.parse("")
    XCTAssertNil(result.schema)
    XCTAssertNil(result.ast)
    XCTAssertEqual(result.tokens.last?.kind, .eof)
    let hasEmpty = result.diagnostics.contains { $0.code == DbmlDiagnosticCode.emptyInput.rawValue }
    XCTAssertTrue(hasEmpty)
  }

  // AC-EDG-002
  func test_AC_EDG_002_whitespaceOnly() {
    let result = parser.parse("   \n\n  \t  ")
    XCTAssertNil(result.schema)
    XCTAssertFalse(result.diagnostics.hasErrors)
  }

  // AC-EDG-003
  func test_AC_EDG_003_commentOnly() {
    let result = parser.parse("// just a comment\n// another one")
    XCTAssertNil(result.schema)
    XCTAssertFalse(result.diagnostics.hasErrors)
  }

  // AC-EDG-004
  func test_AC_EDG_004_projectOnlyNoTables() {
    let result = parser.parse("Project p { database_type: 'PostgreSQL' }")
    XCTAssertNotNil(result.schema)
    XCTAssertNotNil(result.schema!.project)
    XCTAssertTrue(result.schema!.tables.isEmpty)
  }

  // AC-EDG-005
  func test_AC_EDG_005_unicodeCharacters() {
    let result = parser.parse("Table 用户 {\n  名前 varchar\n}")
    XCTAssertNotNil(result.schema)
    let table = result.schema!.tables.first!
    XCTAssertEqual(table.name, "用户")
    XCTAssertEqual(table.columns.first!.name, "名前")
  }

  // AC-EDG-006
  func test_AC_EDG_006_emptyTable() {
    let result = parser.parse("Table empty { }")
    let table = result.schema!.tables.first!
    XCTAssertEqual(table.name, "empty")
    XCTAssertTrue(table.columns.isEmpty)
  }

  // AC-EDG-007
  func test_AC_EDG_007_longIdentifier() {
    let longName = String(repeating: "x", count: 1000)
    let result = parser.parse("Table \(longName) { id int }")
    XCTAssertEqual(result.schema!.tables.first!.name, longName)
  }

  // AC-EDG-008
  func test_AC_EDG_008_threePartQualifiedName() {
    let result = parser.parse("Ref: schema.table.column > schema2.table2.column2")
    let ref = result.schema!.relationships.first!
    XCTAssertEqual(ref.leftEndpoint.schema, "schema")
    XCTAssertEqual(ref.leftEndpoint.table, "table")
    XCTAssertEqual(ref.leftEndpoint.columns, ["column"])
  }

  // AC-EDG-009
  func test_AC_EDG_009_selfReferencingRef() {
    let result = parser.parse("Ref: users.id < users.parent_id")
    let ref = result.schema!.relationships.first!
    XCTAssertEqual(ref.leftEndpoint.table, "users")
    XCTAssertEqual(ref.rightEndpoint.table, "users")
  }

  // AC-EDG-010
  func test_AC_EDG_010_columnTypeWithArgs() {
    let result = parser.parse("Table t {\n  amount varchar(255)\n}")
    let col = result.schema!.tables.first!.columns.first!
    XCTAssertEqual(col.type.name, "varchar")
    XCTAssertEqual(col.type.args, ["255"])
  }

  // AC-EDG-011
  func test_AC_EDG_011_keywordAsColumnType() {
    let result = parser.parse("Table t {\n  col table\n}")
    let col = result.schema!.tables.first!.columns.first!
    XCTAssertEqual(col.name, "col")
    XCTAssertEqual(col.type.name, "table")
  }

  // AC-EDG-012
  func test_AC_EDG_012_quotedKeywordAsColumnName() {
    let result = parser.parse("Table t {\n  \"Table\" int\n}")
    let col = result.schema!.tables.first!.columns.first!
    XCTAssertEqual(col.name, "Table")
  }

  // AC-EDG-013
  func test_AC_EDG_013_mixedLineEndings() {
    let source = "Table t {\r\n  id int\r  name varchar\n}"
    let result = parser.parse(source)
    XCTAssertNotNil(result.schema)
    XCTAssertEqual(result.schema!.tables.first!.columns.count, 2)
  }

  // AC-EDG-014
  func test_AC_EDG_014_keywordsAsEnumValues() {
    let result = parser.parse("Enum status {\n  null\n  default\n}")
    let values = result.schema!.enums.first!.values
    XCTAssertEqual(values.count, 2)
    XCTAssertEqual(values[0].name, "null")
    XCTAssertEqual(values[1].name, "default")
  }

  // AC-EDG-015
  func test_AC_EDG_015_compositeThreeColumns() {
    let result = parser.parse("Ref: t1.(a, b, c) > t2.(x, y, z)")
    let ref = result.schema!.relationships.first!
    XCTAssertEqual(ref.leftEndpoint.columns, ["a", "b", "c"])
    XCTAssertEqual(ref.rightEndpoint.columns, ["x", "y", "z"])
  }

  // AC-EDG-016
  func test_AC_EDG_016_emptyStringDefault() {
    let result = parser.parse("Table t {\n  name varchar [default: '']\n}")
    let col = result.schema!.tables.first!.columns.first!
    if case .default(let v) = col.settings.first(where: { if case .default = $0 { return true }; return false })! {
      XCTAssertEqual(v, .string(""))
    } else {
      XCTFail("Expected .default setting")
    }
  }

  // AC-EDG-017
  func test_AC_EDG_017_backtickWithSingleQuotes() {
    let result = parser.parse("Table t {\n  id int [default: `CONCAT('a', 'b')`]\n}")
    let col = result.schema!.tables.first!.columns.first!
    if case .default(let v) = col.settings.first(where: { if case .default = $0 { return true }; return false })! {
      XCTAssertEqual(v, .expression("CONCAT('a', 'b')"))
    } else {
      XCTFail("Expected .default setting")
    }
  }

  /// All letters in the text belong to keywords, so the case of the whole text can change.
  // AC-EDG-018
  func test_AC_EDG_018_keywordsInAnyCase() throws {
    let source = """
      Project _1 { database_type: '1'
        Note: '2' }
      Table _2._3 as _4 [headercolor: #123, note: '3'] {
        _5 _6 [pk, not null, unique, increment, default: true, note: '4', ref: > _2._3._5, check: `1`]
        _7 _6 [primary key, null, default: null]
        ~_8
        indexes { (_5, _7) [unique, pk, name: '5', type: hash, note: '6'] }
        checks { `1` [name: '7'] }
        Records (_5, _7) { 1, false }
        Note { '8' }
      }
      TablePartial _8 [note: '9'] { _9 _6 }
      Enum _6 as _10 { _11 [note: '10'] }
      Ref _12: _2._3._5 > _2._3._7 [delete: set null, update: no action]
      Ref { _2._3._5 < _2._3._7 [delete: set default, update: cascade] }
      Ref: _2._3._5 - _2._3._7 [delete: restrict]
      TableGroup _13 [color: #123, note: '11'] { _2._3 }
      Note _14 { '12' }
      Records _2._3(_5, _7) { 1, null }
      """
    let schema = try XCTUnwrap(parser.parse(source).schema)
    XCTAssertEqual(schema.tables.first?.columns.map(\.settings.count), [8, 3])
    XCTAssertEqual(schema.relationships.map(\.settings.count), [0, 2, 2, 1])
    XCTAssertEqual([schema.tables.count, schema.tablePartials.count, schema.enums.count], [1, 1, 1])
    XCTAssertEqual([schema.tableGroups.count, schema.notes.count, schema.records.count], [1, 1, 1])
    for text in [source, source.lowercased(), source.uppercased()] {
      XCTAssertEqual(parser.parse(text).diagnostics.map(\.message), [], text)
      XCTAssertEqual(parser.parse(text).schema, schema, text)
    }
  }

  // AC-EDG-019
  func test_AC_EDG_019_keywordsAsNames() throws {
    let words = [
      "Project", "Table", "Enum", "Ref", "TableGroup", "TablePartial", "Note", "indexes", "checks", "Records", "as", "not", "null",
      "unique", "pk", "primary", "key", "increment", "default", "type", "name", "set", "no", "delete", "color", "true", "btree", "check",
    ]
    for word in words + words.map({ $0.lowercased() }) {
      let source = """
        Project \(word) { }
        Table \(word) as \(word) {
          \(word) \(word) [ref: > \(word).\(word)]
          id \(word)(1)
          ~\(word)
          indexes { \(word)
            (\(word), id) }
        }
        TablePartial \(word) { \(word) \(word) }
        Enum \(word) { \(word)
          id }
        Ref \(word): \(word).\(word) > \(word).(\(word), id)
        Ref \(word) { \(word).\(word).\(word) > id.\(word) }
        TableGroup \(word) { \(word)
          \(word).\(word) }
        Note \(word) { 'text' }
        Records \(word)(\(word)) { 1 }
        """
      let result = parser.parse(source), schema = try XCTUnwrap(result.schema)
      let table = try XCTUnwrap(schema.tables.first, word)
      XCTAssertEqual(result.diagnostics.map(\.message), [], word)
      XCTAssertEqual([schema.project?.name, table.name, table.alias, schema.notes.first?.name], [word, word, word, word])
      XCTAssertEqual(table.columns.map(\.name), [word, "id"])
      XCTAssertEqual(table.columns.map(\.type.name), [word, word])
      XCTAssertEqual(table.partialInjections.map(\.partialName), [word])
      XCTAssertEqual(table.indexes.map(\.columns), [[.column(word)], [.column(word), .column("id")]])
      XCTAssertEqual(schema.tablePartials.map(\.name) + schema.tablePartials.flatMap { $0.columns.map(\.name) }, [word, word])
      XCTAssertEqual(schema.enums.map(\.name) + schema.enums.flatMap { $0.values.map(\.name) }, [word, word, "id"])
      XCTAssertEqual(schema.relationships.map(\.name), [nil, word, word])
      XCTAssertEqual(schema.relationships.map(\.leftEndpoint.columns), [[word], [word], [word]])
      XCTAssertEqual(schema.tableGroups.map(\.name) + schema.tableGroups.flatMap { $0.tables.map(\.name) }, [word, word, word])
      XCTAssertEqual(schema.records.map(\.table?.name) + schema.records.map(\.columns?.first), [word, word])
    }
  }

  // AC-PERF-004
  func test_AC_PERF_004_deepBracketsFitTheStack() {
    // Each % stands for 100,000 brackets, open ones and then the closed ones.
    let texts = [
      ("{}", "Project p {%}"), ("{}", "Table t {%}"), ("{}", "Table t { Note %\n indexes {%} Records {%} }"), ("{}", "Ref {%}"),
      ("[]", "Table t [%] { id int [%]\n indexes { id [%] } }"), ("[]", "Enum e { a [%] }"), ("[]", "Ref: a.id > b.id [%]"),
      ("()", "Table t { id int%\n indexes { (%) } }"), ("()", "Ref: a.% > b.id"), ("()", "%"),
    ]
    for (kind, text) in texts {
      let brackets = kind.map { String(repeating: $0, count: 100_000) }.joined()
      let depth = onSmallStack {
        func depth(_ node: DbmlASTNode) -> Int { 1 + (node.children.map(depth).max() ?? 0) }
        return DbmlParser().parse(text.replacing("%", with: brackets)).ast.map(depth)
      }
      XCTAssertLessThan(try XCTUnwrap(depth), 5, text)
    }
  }

  // AC-PERF-006
  func test_AC_PERF_006_lineBreaksAroundAText() {
    // The time grows with the text, not with its square
    func time(_ count: Int) -> Duration {
      let breaks = String(repeating: "\n", count: count)
      return (0..<3).map { _ in
        computingTime { XCTAssertEqual(parser.parse("Note: '''\(breaks)a\(breaks)'''").schema?.notes.map(\.text), ["a"]) }
      }.min()!
    }
    XCTAssertLessThan(time(20_000), time(5_000) * 8)
  }

  // AC-PERF-006
  func test_AC_PERF_006_brackets() {
    for (start, part) in [("Table t { a int", "[]"), ("Table t { a int [", "\n"), ("Table t { a int [pk,", "\n"), ("Table t { a int [", "pk,\n")] {
      func time(_ count: Int) -> Duration {
        let text = start + String(repeating: part, count: count) + "pk"
        return (0..<3).map { _ in computingTime { XCTAssertEqual(parser.parse(text).schema?.tables.first?.columns.count, 1) } }.min()!
      }
      XCTAssertLessThan(time(40_000), time(10_000) * 8, start + part)
    }
  }
}
