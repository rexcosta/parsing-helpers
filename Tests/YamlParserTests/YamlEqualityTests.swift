import ParserCore
import ParserTestUtilities
import Testing
import YamlParser

/// `==` of a value is written by hand, so that it finds enough stack for deep ones.
@Suite("YAML equality")
struct YamlEqualityTests {
  @Test("ParserCore AC-EDG-010: the deepest results can be compared", arguments: [("- ", ""), ("[", "]"), ("{a: ", "}")])
  func deepest(open: String, close: String) {
    let text = { (inner: String) in String(repeating: open, count: 63) + inner + String(repeating: close, count: 63) }
    #expect(YamlParser().parse(text("xx")).diagnostics.isEmpty)
    #expect(faultsOfDeepEquality(text("xx"), other: text("yy")) { YamlParser().parse($0) } == [])
    #expect(faultsOfDeepEquality(text("xx"), other: text("yy")) { YamlParser().parse($0).value } == [])
  }

  /// Each anchor holds the one before it. Only so can a value have more than 64 levels.
  @Test("ParserCore AC-EDG-010: the deepest values of aliases can be compared")
  func aliases() {
    let text = { (inner: String) in
      "- &a0 \(inner)\n" + (1...8).map { level in
        "- &a\(level) " + String(repeating: "[", count: 61) + "*a\(level - 1)" + String(repeating: "]", count: 61) + "\n"
      }.joined()
    }
    #expect(YamlParser().parse(text("x")).diagnostics.isEmpty)
    #expect(faultsOfDeepEquality(text("x"), other: text("y")) { YamlParser().parse($0) } == [])
    #expect(faultsOfDeepEquality(text("x"), other: text("y")) { result -> YamlValue? in
      // The last item alone. Those before it show the difference at a lower level.
      guard case .sequence(let items)? = YamlParser().parse(result).value?.first?.value else { return nil }
      return items.last
    } == [])
  }

  @Test("each value is equal to itself only")
  func values() {
    let faults = faultsOfEquality(among: { () -> [YamlValue] in
      let lists: [[YamlValue]] = [[], [.null], [.null, .null], [.sequence([])], [.mapping([])]]
      let pairs: [[(key: String, value: YamlValue)]] = [
        [], [("a", .null)], [("b", .null)], [("a", .sequence([]))], [("a", .null), ("b", .null)], [("b", .null), ("a", .null)],
      ]
      return [.null] + lists.map { .sequence($0) } + pairs.map { .mapping($0) }
        + variants(YamlValue.scalar, ("a", "b"), (.plain, .folded)) + variants(YamlValue.alias, ("a", "b"), (.null, .sequence([])))
    })
    #expect(faults == [])
  }
}
