import XCTest
import XmlParser
import ParserCore

final class XmlNamespaceACTests: XCTestCase {

  private let parser = XmlParser()

  // MARK: - Helpers

  private func extractRoot(_ result: XmlParseResult) -> XmlValue? {
    guard case let .document(_, _, _, root, _) = result.value else { return nil }
    return root
  }

  private func extractRootAST(_ result: XmlParseResult) -> XmlASTNode? {
    result.ast?.children.first { if case .element = $0.kind { return true } else { return false } }
  }

  // ============================================================================
  // MARK: - NS-01 through NS-22: Namespace Tests
  // ============================================================================

  // MARK: NS-01
  func test_AC_NS_001_defaultNamespace() {
    let result = parser.parse("<root xmlns=\"http://example.com\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, localName, nsURI, _, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(localName, "root")
    XCTAssertEqual(nsURI, "http://example.com")
  }

  // MARK: NS-02
  func test_AC_NS_002_prefixedNamespace() {
    let result = parser.parse("<root xmlns:ns=\"http://example.com\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    // The xmlns:ns attribute registers prefix ns with URI http://example.com
    let nsAttr = attrs.first { $0.localName == "ns" && $0.prefix == "xmlns" }
    XCTAssertNotNil(nsAttr)
    XCTAssertEqual(nsAttr?.value, "http://example.com")
  }

  // MARK: NS-03
  func test_AC_NS_003_prefixedElementResolution() {
    let result = parser.parse("<root xmlns:ns=\"http://example.com\"><ns:child/></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let childElements = children.compactMap { child -> XmlValue? in
      if case .element = child { return child } else { return nil }
    }
    XCTAssertEqual(childElements.count, 1)
    guard case let .element(prefix, localName, nsURI, _, _) = childElements[0] else {
      XCTFail("Expected child element"); return
    }
    XCTAssertEqual(prefix, "ns")
    XCTAssertEqual(localName, "child")
    XCTAssertEqual(nsURI, "http://example.com")
  }

  // MARK: NS-04
  func test_AC_NS_004_prefixedAttributeResolution() {
    let result = parser.parse("<root xmlns:ns=\"http://example.com\" ns:attr=\"val\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let nsAttr = attrs.first { $0.localName == "attr" && $0.prefix == "ns" }
    XCTAssertNotNil(nsAttr)
    XCTAssertEqual(nsAttr?.namespaceURI, "http://example.com")
  }

  // MARK: NS-05
  func test_AC_NS_005_namespaceInheritance() {
    let result = parser.parse("<root xmlns=\"http://example.com\"><child><grandchild/></child></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, rootNS, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(rootNS, "http://example.com")
    guard case let .element(_, _, childNS, _, grandChildren) = children.first else {
      XCTFail("Expected child element"); return
    }
    XCTAssertEqual(childNS, "http://example.com")
    guard case let .element(_, _, grandNS, _, _) = grandChildren.first else {
      XCTFail("Expected grandchild element"); return
    }
    XCTAssertEqual(grandNS, "http://example.com")
  }

  // MARK: NS-06
  func test_AC_NS_006_overrideDefaultNamespace() {
    let result = parser.parse("<root xmlns=\"uri1\"><child xmlns=\"uri2\"/></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, rootNS, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(rootNS, "uri1")
    guard case let .element(_, _, childNS, _, _) = children.first else {
      XCTFail("Expected child element"); return
    }
    XCTAssertEqual(childNS, "uri2")
  }

  // MARK: NS-07
  func test_AC_NS_007_rebindPrefix() {
    let result = parser.parse("<root xmlns:ns=\"uri1\"><child xmlns:ns=\"uri2\"><ns:elem/></child></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, rootChildren) = extractRoot(result) else {
      XCTFail("Expected root"); return
    }
    guard case let .element(_, _, _, _, childChildren) = rootChildren.first else {
      XCTFail("Expected child"); return
    }
    // ns:elem should resolve to uri2 (the inner rebinding)
    guard case let .element(prefix, localName, nsURI, _, _) = childChildren.first else {
      XCTFail("Expected ns:elem"); return
    }
    XCTAssertEqual(prefix, "ns")
    XCTAssertEqual(localName, "elem")
    XCTAssertEqual(nsURI, "uri2")
  }

  // MARK: NS-08
  func test_AC_NS_008_lexicalScopingRestore() {
    let result = parser.parse("<root xmlns:ns=\"uri1\"><child xmlns:ns=\"uri2\"/><ns:elem/></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, rootChildren) = extractRoot(result) else {
      XCTFail("Expected root"); return
    }
    // The ns:elem (second child of root) should resolve to uri1 (restored scope)
    let nsElements = rootChildren.compactMap { child -> XmlValue? in
      if case let .element(pfx, _, _, _, _) = child, pfx == "ns" { return child }
      return nil
    }
    XCTAssertEqual(nsElements.count, 1)
    guard case let .element(_, _, nsURI, _, _) = nsElements[0] else {
      XCTFail("Expected ns:elem"); return
    }
    XCTAssertEqual(nsURI, "uri1")
  }

  func test_AC_NS_008_scopeEndsWithAnElementThatHasContent() {
    let result = parser.parse("<r xmlns=\"uri1\"><a xmlns=\"uri2\" xmlns:p=\"uri3\">text</a><b/><p:c/></r>")
    guard case let .element(_, _, _, _, children) = extractRoot(result),
      case let .element(_, _, uri, _, _) = children[1]
    else { XCTFail("Expected r with a, b and p:c"); return }
    XCTAssertEqual(uri, "uri1")
    XCTAssertEqual(result.diagnostics.errors.map(\.code), [XmlDiagnosticCode.undeclaredNamespacePrefix.rawValue], "p:c")
  }

  // MARK: NS-09
  func test_AC_NS_009_noNamespaceURI() {
    let result = parser.parse("<root/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, nsURI, _, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertNil(nsURI, "Element with no namespace prefix and no default namespace should have nil URI")
  }

  // MARK: NS-10
  func test_AC_NS_010_undeclaredPrefix() {
    let result = parser.parse("<ns:root/>")
    XCTAssertTrue(result.hasErrors)
    let errors = Array(result.diagnostics).filter { $0.severity == .error }
    XCTAssertTrue(
      errors.contains { $0.message.lowercased().contains("undeclared namespace prefix") || $0.message.lowercased().contains("undeclared") },
      "Expected error about undeclared namespace prefix"
    )
  }

  // MARK: NS-11
  func test_AC_NS_011_xmlnsAsPrefix() {
    let result = parser.parse("<root xmlns:xmlns=\"http://example.com\"/>")
    let allDiags = Array(result.diagnostics)
    XCTAssertTrue(
      allDiags.contains { $0.severity == .error },
      "Expected error when using xmlns:xmlns"
    )
  }

  // MARK: NS-12
  func test_AC_NS_012_xmlPrefixImplicitBinding() {
    let result = parser.parse("<root xml:lang=\"en\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let xmlAttr = attrs.first { $0.localName == "lang" && $0.prefix == "xml" }
    XCTAssertNotNil(xmlAttr)
    XCTAssertEqual(xmlAttr?.namespaceURI, "http://www.w3.org/XML/1998/namespace")
  }

  // MARK: NS-13
  func test_AC_NS_013_sameLocalNameDifferentPrefixes() {
    let result = parser.parse("<root xmlns:a=\"uri1\" xmlns:b=\"uri2\" a:attr=\"1\" b:attr=\"2\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let nonNsAttrs = attrs.filter { $0.prefix != "xmlns" && $0.localName != "xmlns" }
    XCTAssertEqual(nonNsAttrs.count, 2, "Two attributes with same local name but different prefixes should be distinct")
    XCTAssertNotEqual(nonNsAttrs[0].namespaceURI, nonNsAttrs[1].namespaceURI)
  }

  // MARK: NS-14
  func test_AC_NS_014_duplicateNamespaceURIAttributes() {
    // Two prefixes mapping to the same URI, with same local attribute name = duplicate
    let result = parser.parse("<root xmlns:a=\"uri1\" xmlns:b=\"uri1\" a:attr=\"1\" b:attr=\"2\"/>")
    let allDiags = Array(result.diagnostics)
    XCTAssertTrue(
      allDiags.contains { $0.severity == .error && ($0.message.lowercased().contains("duplicate") || $0.message.lowercased().contains("attribute")) },
      "Expected duplicate attribute error when same namespace URI and local name"
    )
  }

  // MARK: NS-15
  func test_AC_NS_015_multipleNamespaceDeclarations() {
    let result = parser.parse("<root xmlns:a=\"uri1\" xmlns:b=\"uri2\"><a:x/><b:y/></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let elements = children.compactMap { child -> (String?, String, String?)? in
      if case let .element(pfx, name, uri, _, _) = child { return (pfx, name, uri) }
      return nil
    }
    XCTAssertEqual(elements.count, 2)
    XCTAssertEqual(elements[0].0, "a")
    XCTAssertEqual(elements[0].2, "uri1")
    XCTAssertEqual(elements[1].0, "b")
    XCTAssertEqual(elements[1].2, "uri2")
  }

  // MARK: NS-16
  func test_AC_NS_016_undeclareDefaultNamespace() {
    let result = parser.parse("<root xmlns=\"uri1\"><child xmlns=\"\"><leaf/></child></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, rootChildren) = extractRoot(result) else {
      XCTFail("Expected root"); return
    }
    guard case let .element(_, _, childNS, _, childChildren) = rootChildren.first else {
      XCTFail("Expected child"); return
    }
    // child should be in no namespace (undeclared)
    XCTAssertNil(childNS, "Empty xmlns should undeclare the default namespace")
    guard case let .element(_, _, leafNS, _, _) = childChildren.first else {
      XCTFail("Expected leaf"); return
    }
    XCTAssertNil(leafNS, "Descendants of undeclared namespace should also be in no namespace")
  }

  // MARK: NS-17
  func test_AC_NS_017_emptyPrefixedNamespace() {
    let result = parser.parse("<root xmlns:ns=\"\"/>")
    let allDiags = Array(result.diagnostics)
    XCTAssertTrue(
      allDiags.contains { $0.severity == .error },
      "Expected error for empty namespace URI on prefixed namespace"
    )
  }

  // MARK: NS-18
  func test_AC_NS_018_xmlValueIncludesResolvedNamespace() {
    let result = parser.parse("<root xmlns=\"http://example.com\"><child attr=\"val\"/></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, rootNS, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(rootNS, "http://example.com")
    guard case let .element(_, childName, childNS, _, _) = children.first else {
      XCTFail("Expected child"); return
    }
    XCTAssertEqual(childName, "child")
    XCTAssertEqual(childNS, "http://example.com")
  }

  // MARK: NS-19
  func test_AC_NS_019_astPreservesOriginalPrefixAndLocalName() {
    let result = parser.parse("<ns:root xmlns:ns=\"http://example.com\"/>")
    if let rootAST = extractRootAST(result) {
      if case let .element(prefix, localName, _) = rootAST.kind {
        XCTAssertEqual(prefix, "ns")
        XCTAssertEqual(localName, "root")
      } else {
        XCTFail("Expected element AST node")
      }
    } else {
      XCTFail("Expected root AST node")
    }
  }

  // MARK: NS-20
  func test_AC_NS_020_xmlPrefixRebindingProhibition() {
    let result = parser.parse("<root xmlns:xml=\"http://wrong.example.com/\"/>")
    let allDiags = Array(result.diagnostics)
    XCTAssertTrue(
      allDiags.contains { $0.severity == .error },
      "Expected error when rebinding xml prefix to wrong URI"
    )
  }

  // MARK: NS-21
  func test_AC_NS_021_xmlnsURIBindingProhibition() {
    let result = parser.parse("<root xmlns:foo=\"http://www.w3.org/2000/xmlns/\"/>")
    let allDiags = Array(result.diagnostics)
    XCTAssertTrue(
      allDiags.contains { $0.severity == .error },
      "Expected error when binding any prefix to the xmlns namespace URI"
    )
  }

  // MARK: NS-22
  func test_AC_NS_022_unprefixedAttributeNotInDefaultNamespace() {
    let result = parser.parse("<root xmlns=\"http://example.com\" attr=\"val\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let regularAttr = attrs.first { $0.localName == "attr" && $0.prefix == nil }
    XCTAssertNotNil(regularAttr)
    XCTAssertNil(
      regularAttr?.namespaceURI,
      "Unprefixed attributes should NOT be in the default namespace"
    )
  }
}
