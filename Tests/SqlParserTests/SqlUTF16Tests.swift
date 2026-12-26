import ParserTestUtilities
import SqlParser
import Testing

@Suite("SQL stored as UTF-16")
struct SqlUTF16Tests {
  static let part = "-- é\nSELECT a, \"é\", 'é''', 1.5e3, $1, $$é$$, b::int /* é */ FROM é WHERE c >= 5;\n"

  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer")
  func text() {
    let parser = SqlParser(dialect: .postgresql)
    #expect(faultsOfReadingUTF16(repeating: Self.part) { parser.parse($0) } == [])
    #expect(faultsOfReadingUTF16(repeating: Self.part) { parser.tokenize($0) } == [])
    #expect(faultsOfReadingUTF16(repeating: "f(a, 'é') + 5 * ", "1") { parser.parseExpression($0) } == [])
  }

  @Test("ParserCore AC-PERF-007: nor does a long literal, where the lexer looks ahead byte by byte")
  func longLiteral() {
    #expect(faultsOfReadingUTF16("SELECT 'é', 0x", repeating: "0F") { SqlParser().parse($0) } == [])
  }

  @Test("ParserCore AC-PERF-007: nor does a lexer that gives one token after the other")
  func lexer() {
    #expect(faultsOfReadingUTF16(repeating: Self.part) { Array(SqlLexer($0, dialect: .postgresql)) } == [])
  }
}
