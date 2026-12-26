import JsonParser
import ParserCore
import ParserTestUtilities
import Testing

/// `==` of a value and of a node is written by hand, so that it finds enough stack for deep ones.
@Suite("JSON equality")
struct JsonEqualityTests {
  @Test("ParserCore AC-EDG-010: the deepest results can be compared", arguments: [("[", "]"), ("{\"a\":", "}")])
  func deepest(open: String, close: String) {
    let text = { (inner: String) in String(repeating: open, count: 512) + inner + String(repeating: close, count: 512) }
    #expect(JsonParser().parse(text("10")).diagnostics.isEmpty)
    #expect(faultsOfDeepEquality(text("10"), other: text("11")) { JsonParser().parse($0) } == [])
    #expect(faultsOfDeepEquality(text("10"), other: text("11")) { JsonParser().parse($0).value } == [])
    #expect(faultsOfDeepEquality(text("10"), other: text("\"\"")) { JsonParser().parse($0).ast } == [])
  }

  @Test("each value is equal to itself only, and NaN is equal to NaN")
  func values() {
    let faults = faultsOfEquality(among: { () -> [JsonValue] in
      let lists: [[JsonValue]] = [[], [.null], [.null, .null], [.array([])], [.object([])]]
      let members: [[(key: String, value: JsonValue)]] = [
        [], [("a", .null)], [("b", .null)], [("a", .bool(true))], [("a", .null), ("b", .null)], [("b", .null), ("a", .null)],
      ]
      return [.null, .bool(true), .bool(false), .number(0), .number(1), .number(.nan), .number(.infinity), .string(""), .string("a")]
        + lists.map { .array($0) } + members.map { .object($0) }
    })
    #expect(faults == [])
  }

  @Test("== sees each property of a node, and each kind")
  func nodes() {
    let range = SourceRange(start: .zero, end: SourcePosition(offset: 1, line: 0, column: 1))
    let node = { JsonASTNode(kind: .array, range: .empty, children: [JsonASTNode(kind: .null, range: .empty)]) }
    let faults = faultsOfEquality(node, changed: [
      "kind": JsonASTNode(kind: .object, range: .empty, children: node().children),
      "range": JsonASTNode(kind: .array, range: range, children: node().children),
      "children": JsonASTNode(kind: .array, range: .empty, children: [JsonASTNode(kind: .bool, range: .empty)]),
    ])
    #expect(faults == [])
    let kinds: [JsonASTNodeKind] = [.object, .array, .member(key: "a"), .member(key: "b"), .string, .number, .bool, .null, .error]
    #expect(faultsOfEquality(among: { kinds }) == [])
  }
}
