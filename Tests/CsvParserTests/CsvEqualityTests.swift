import CsvParser
import ParserTestUtilities
import Testing

/// The compiler makes the `==` of documents. A document has no levels, so it finds enough stack.
@Suite("CSV equality")
struct CsvEqualityTests {
  @Test("ParserCore AC-EDG-010: large results can be compared")
  func large() {
    let text = { (last: String) in String(repeating: "a,1,\"b \"\"c\"\"\"\n", count: 5_000) + "\"" + String(repeating: "\"\"", count: 5_000) + last }
    #expect(faultsOfDeepEquality(text("a"), other: text("b")) { CsvParser().parse($0) } == [])
  }
}
