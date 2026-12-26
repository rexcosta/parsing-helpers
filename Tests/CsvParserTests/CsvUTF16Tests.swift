import CsvParser
import ParserTestUtilities
import Testing

@Suite("CSV stored as UTF-16")
struct CsvUTF16Tests {
  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer")
  func text() {
    #expect(faultsOfReadingUTF16(repeating: "1,é,\"é \"\"a\"\"\",\n") { CsvParser().parse($0) } == [])
  }
}
