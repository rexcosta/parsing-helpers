import ParserTestUtilities
import RtfParser
import Testing

@Suite("RTF stored as UTF-16")
struct RtfUTF16Tests {
    @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer")
    func text() {
        let part = "{\\b é\\'e9\\u233 ?}{\\*\\a é}{\\field{\\*\\fldinst HYPERLINK \"é\"}{\\fldrslt é}}\\par\n"
        #expect(faultsOfReadingUTF16("{\\rtf1 ", repeating: part, "}") { RtfParser().parse($0) } == [])
        #expect(faultsOfReadingUTF16("{\\rtf1 ", repeating: part, "}") { RtfParser().tokenize($0) } == [])
    }
}
