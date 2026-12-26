import ParserCore
import ParserTestUtilities
import RtfParser
import Testing

/// The compiler makes the `==` of documents and nodes. It finds enough stack, because the parser puts nested groups side by side.
/// If this fails, one of the types needs `DeepComparison` (ParserCore).
@Suite("RTF equality")
struct RtfEqualityTests {
    @Test("ParserCore AC-EDG-010: the deepest results can be compared", arguments: [
        ("{\\b ", "}"), ("{\\*\\abc ", "}"), ("{\\header ", "}"), ("{\\field{\\*\\fldinst x}{\\fldrslt ", "}}"),
    ])
    func deepest(open: String, close: String) {
        let text = { (inner: String) in
            "{\\rtf1 " + String(repeating: open, count: 250) + inner + String(repeating: close, count: 250) + " \\b \(inner)}"
        }
        #expect(!RtfParser().parse(text("x")).diagnostics.hasErrors)
        #expect(faultsOfDeepEquality(text("x"), other: text("y")) { RtfParser().parse($0) } == [])
        #expect(faultsOfDeepEquality(text("x"), other: "{\\rtf1 x}") { RtfParser().parse($0).ast } == [])
    }
}
