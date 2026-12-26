import DbmlParser
import ParserTestUtilities
import Testing

@Suite("DBML stored as UTF-16")
struct DbmlUTF16Tests {
  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer")
  func text() {
    let part = "// é\nTable \"é\" [headercolor: #abc] {\n  a int [default: `é`, note: 'é']\n  b char(2)\n  Note: '''é\n  é'''\n}\n"
    #expect(faultsOfReadingUTF16(repeating: part) { DbmlParser().parse($0) } == [])
    #expect(faultsOfReadingUTF16(repeating: part) { DbmlParser().tokenize($0) } == [])
    #expect(faultsOfReadingUTF16(repeating: part) { DbmlParser().parseSchema($0) } == [])
  }
}
