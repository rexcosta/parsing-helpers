import ParserTestUtilities
import Testing
import YamlParser

@Suite("YAML stored as UTF-16")
struct YamlUTF16Tests {
  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer")
  func text() {
    let part = "- &a é: 'é' # é\n  b: \"é\\n\"\n  c: |\n    é\n  d: >-\n    é\n  e: [*a, !!str é, {f: é}]\n  ? g\n  : é\n"
    #expect(faultsOfReadingUTF16(repeating: part) { YamlParser().parse($0) } == [])
    #expect(faultsOfReadingUTF16(repeating: part) { YamlParser().tokenize($0) } == [])
  }
}
