import ParserTestUtilities
import Testing
import XmlParser

@Suite("XML stored as UTF-16")
struct XmlUTF16Tests {
  @Test("ParserCore AC-PERF-007: a text stored as UTF-16 does not take much longer", arguments: [
    ("<r>", "<a b='é &amp; &#233;'><!-- é --><?p é?><![CDATA[é]]>é &lt; &#xE9; &x;</a>\n", "</r>"),
    ("<!DOCTYPE r [\n", "<!ELEMENT a (#PCDATA)>\n<!ATTLIST a b CDATA #IMPLIED>\n<!ENTITY c 'é'>\n%d;\n<!-- é -->\n", "]>\n<r/>"),
  ])
  func text(start: String, part: String, end: String) {
    #expect(faultsOfReadingUTF16(start, repeating: part, end) { XmlParser().parse($0) } == [])
    #expect(faultsOfReadingUTF16(start, repeating: part, end) { XmlParser().tokenize($0) } == [])
  }
}
