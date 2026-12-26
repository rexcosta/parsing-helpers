import ParserCore
import ParserTestUtilities
import Testing
import XmlParser

/// `==` of a value and of a node is written by hand, so that it finds enough stack for deep ones.
@Suite("XML equality")
struct XmlEqualityTests {
  @Test("ParserCore AC-EDG-010: the deepest results can be compared")
  func deepest() {
    let text = { (inner: String) in String(repeating: "<a b='c'>", count: 512) + inner + String(repeating: "</a>", count: 512) }
    #expect(XmlParser().parse(text("1234567")).diagnostics.isEmpty)
    #expect(faultsOfDeepEquality(text("1234567"), other: text("1234568")) { XmlParser().parse($0) } == [])
    #expect(faultsOfDeepEquality(text("1234567"), other: text("1234568")) { XmlParser().parse($0).value } == [])
    #expect(faultsOfDeepEquality(text("1234567"), other: text("<!---->")) { XmlParser().parse($0).ast } == [])
  }

  @Test("each value is equal to itself only")
  func values() {
    let faults = faultsOfEquality(among: { () -> [XmlValue] in
      let names: (String?, String?) = (nil, "a"), items: ([XmlValue], [XmlValue]) = ([], [.text("")])
      let attributes = ([XmlAttribute](), [XmlAttribute(prefix: nil, localName: "a", namespaceURI: nil, value: "")])
      let declarations: (XmlDeclaration?, XmlDeclaration?) = (nil, XmlDeclaration(version: "1.0"))
      let types: (DoctypeDeclaration?, DoctypeDeclaration?) = (nil, DoctypeDeclaration(rootName: "a"))
      let roots: (XmlValue?, XmlValue?) = (nil, .text(""))
      let cases: [[XmlValue]] = [
        variants(XmlValue.document, declarations, types, items, roots, items),
        variants(XmlValue.element, names, ("a", "b"), names, attributes, items),
        variants(XmlValue.text, ("a", "b")),
        variants(XmlValue.cdata, ("a", "b")),
        variants(XmlValue.comment, ("a", "b")),
        variants(XmlValue.processingInstruction, ("a", "b"), names),
      ]
      return cases.flatMap { $0 }
    })
    #expect(faults == [])
  }

  @Test("== sees each property of a node, and each part of its kind")
  func nodes() {
    let range = SourceRange(start: .zero, end: SourcePosition(offset: 1, line: 0, column: 1))
    let node = { XmlASTNode(kind: .document, range: .empty, children: [XmlASTNode(kind: .text, range: .empty)]) }
    let faults = faultsOfEquality(node, changed: [
      "kind": XmlASTNode(kind: .doctype, range: .empty, children: node().children),
      "range": XmlASTNode(kind: .document, range: range, children: node().children),
      "children": XmlASTNode(kind: .document, range: .empty, children: [XmlASTNode(kind: .cdata, range: .empty)]),
    ])
    #expect(faults == [])
    let kindFaults = faultsOfEquality(among: { () -> [XmlASTNodeKind] in
      let prefixes: (String?, String?) = (nil, "a")
      let cases: [[XmlASTNodeKind]] = [
        [.document, .xmlDeclaration, .doctype, .text, .cdata, .comment, .dtdDeclaration],
        variants(XmlASTNodeKind.element, prefixes, ("a", "b"), (false, true)),
        variants(XmlASTNodeKind.attribute, prefixes, ("a", "b"), ("a", "b")),
        variants(XmlASTNodeKind.processingInstruction, ("a", "b")),
        variants(XmlASTNodeKind.error, ("a", "b")),
        variants(XmlASTNodeKind.entityReference, ("a", "b")),
      ]
      return cases.flatMap { $0 }
    })
    #expect(kindFaults == [])
  }
}
