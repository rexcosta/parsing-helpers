import MarkdownParser
import ParserTestUtilities
import Testing

/// The compiler makes the `==` of blocks and inline content. It finds enough stack, because the parser stops at a depth at
/// which it has used more itself. If this fails, one of the types needs `DeepComparison` (ParserCore).
@Suite("Markdown equality")
struct MarkdownEqualityTests {
  @Test("ParserCore AC-EDG-010: the deepest results can be compared", arguments: [
    ("> ", ""), ("[", "](u)"), ("[*", "*](u)"), ("[**", "**](u)"), ("[~~", "~~](u)"),
  ])
  func deepest(open: String, close: String) {
    let text = { (inner: String) in String(repeating: open, count: 5_000) + inner + String(repeating: close, count: 5_000) }
    #expect(faultsOfDeepEquality(text("a"), other: text("b")) { MarkdownParser().parse($0) } == [])
    #expect(faultsOfDeepEquality("- " + text("a"), other: "- " + text("b")) { MarkdownParser().parse($0) } == [])
    #expect(faultsOfDeepEquality("> # " + text("a"), other: "> # " + text("b")) { MarkdownParser().parse($0) } == [])
  }
}
