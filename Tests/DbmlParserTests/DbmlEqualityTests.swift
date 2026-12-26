import DbmlParser
import ParserTestUtilities
import Testing

/// The compiler makes the `==` of schemas and nodes. It finds enough stack, because a schema has only a few levels.
/// If this fails, one of the types needs `DeepComparison` (ParserCore).
@Suite("DBML equality")
struct DbmlEqualityTests {
  @Test("ParserCore AC-EDG-010: the deepest results can be compared")
  func deepest() {
    let text = { (note: String) in
      "TableGroup g { t }\n" + String(repeating: "// comment\n", count: 500)
        + "Table t { id int [pk, note: 'x'] indexes { (id, `a`) [unique, note: '\(note)'] } }\n" + String(repeating: "{ [", count: 5_000)
    }
    #expect(faultsOfDeepEquality(text("a"), other: text("b")) { DbmlParser().parse($0) } == [])
    #expect(faultsOfDeepEquality(text("a"), other: text("b")) { DbmlParser().parse($0).value } == [])
  }
}
