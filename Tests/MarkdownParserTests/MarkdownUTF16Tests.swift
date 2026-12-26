import MarkdownParser
import ParserTestUtilities
import Testing

@Suite("Markdown stored as UTF-16")
struct MarkdownUTF16Tests {
  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer")
  func text() {
    let part = "# é\n\n- é\n  1. é\n\n> é\né\n\n```\né\n```\n\n| é | a |\n|---|---|\n| é | b |\n\n***\n\n"
    #expect(faultsOfReadingUTF16(repeating: part) { MarkdownParser().parse($0) } == [])
    let inline = "é *é* **é** ~~é~~ `é` [é](a) ![é](b) \\* "
    #expect(faultsOfReadingUTF16(repeating: inline) { MarkdownParser().parse($0) } == [])
    #expect(faultsOfReadingUTF16(repeating: inline) { MarkdownParser().parseInline($0) } == [])
  }
}
