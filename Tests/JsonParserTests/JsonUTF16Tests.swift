import JsonParser
import ParserTestUtilities
import Testing

@Suite("JSON stored as UTF-16")
struct JsonUTF16Tests {
  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer")
  func text() {
    let part = "{\"é\": 17, \"a\\n\": [true, null], \"b\": +1, \"c\": é, \"d\": \"é\"},\n"
    #expect(faultsOfReadingUTF16("[", repeating: part, "1]") { JsonParser().parse($0) } == [])
    #expect(faultsOfReadingUTF16("[", repeating: part, "1]") { JsonParser().tokenize($0) } == [])
  }
}
