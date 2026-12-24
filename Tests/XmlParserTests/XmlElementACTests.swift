import XCTest
import XmlParser
import ParserCore

final class XmlElementACTests: XCTestCase {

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
  // MARK: - P-01 through P-20: Parser Elements and Content
  // ============================================================================

  // MARK: P-01
  func test_AC_P_001_singleEmptySelfClosingElement() {
    let result = parser.parse("<root/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(prefix, localName, _, attrs, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertNil(prefix)
    XCTAssertEqual(localName, "root")
    XCTAssertTrue(attrs.isEmpty)
    XCTAssertTrue(children.isEmpty)
    // AST range should span entire tag: offsets [0, 7)
    if let rootAST = extractRootAST(result) {
      XCTAssertEqual(rootAST.range.start.offset, 0)
      XCTAssertEqual(rootAST.range.length, 7)
    }
  }

  // MARK: P-02
  func test_AC_P_002_openCloseTags() {
    let result = parser.parse("<root></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, localName, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(localName, "root")
    XCTAssertTrue(children.isEmpty)
  }

  // MARK: P-03
  func test_AC_P_003_singleAttribute() {
    let result = parser.parse("<root key=\"value\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(attrs.count, 1)
    XCTAssertEqual(attrs[0].localName, "key")
    XCTAssertEqual(attrs[0].value, "value")
  }

  // MARK: P-04
  func test_AC_P_004_multipleAttributes() {
    let result = parser.parse("<root a=\"1\" b=\"2\" c=\"3\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(attrs.count, 3)
    XCTAssertEqual(attrs[0].localName, "a")
    XCTAssertEqual(attrs[0].value, "1")
    XCTAssertEqual(attrs[1].localName, "b")
    XCTAssertEqual(attrs[1].value, "2")
    XCTAssertEqual(attrs[2].localName, "c")
    XCTAssertEqual(attrs[2].value, "3")
  }

  // MARK: P-05
  func test_AC_P_005_textContent() {
    let result = parser.parse("<root>Hello World</root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(children.count, 1)
    guard case let .text(text) = children[0] else {
      XCTFail("Expected text child"); return
    }
    XCTAssertEqual(text, "Hello World")
  }

  // MARK: P-06
  func test_AC_P_006_nestedElements() {
    let result = parser.parse("<a><b><c/></b></a>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, aName, _, _, aChildren) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(aName, "a")
    XCTAssertEqual(aChildren.count, 1)
    guard case let .element(_, bName, _, _, bChildren) = aChildren[0] else {
      XCTFail("Expected b element"); return
    }
    XCTAssertEqual(bName, "b")
    XCTAssertEqual(bChildren.count, 1)
    guard case let .element(_, cName, _, _, cChildren) = bChildren[0] else {
      XCTFail("Expected c element"); return
    }
    XCTAssertEqual(cName, "c")
    XCTAssertTrue(cChildren.isEmpty)
  }

  // MARK: P-07
  func test_AC_P_007_mixedContent() {
    let result = parser.parse("<p>Hello <b>World</b>!</p>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(children.count, 3)
    guard case let .text(text1) = children[0] else {
      XCTFail("Expected first text child"); return
    }
    XCTAssertEqual(text1, "Hello ")
    guard case let .element(_, bName, _, _, _) = children[1] else {
      XCTFail("Expected b element"); return
    }
    XCTAssertEqual(bName, "b")
    guard case let .text(text2) = children[2] else {
      XCTFail("Expected trailing text child"); return
    }
    XCTAssertEqual(text2, "!")
  }

  // MARK: P-08
  func test_AC_P_008_multipleChildElements() {
    let result = parser.parse("<root><a/><b/><c/></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    // Filter to just element children
    let elementChildren = children.filter {
      if case .element = $0 { return true } else { return false }
    }
    XCTAssertEqual(elementChildren.count, 3)
  }

  // MARK: P-09
  func test_AC_P_009_attributesAndChildren() {
    let result = parser.parse("<div class=\"main\"><p>text</p></div>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(attrs.count, 1)
    XCTAssertEqual(attrs[0].localName, "class")
    XCTAssertEqual(attrs[0].value, "main")
    let elementChildren = children.filter {
      if case .element = $0 { return true } else { return false }
    }
    XCTAssertEqual(elementChildren.count, 1)
  }

  // MARK: P-10
  func test_AC_P_010_whitespaceOnlyTextContent() {
    let result = parser.parse("<root>   </root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(children.count, 1)
    guard case let .text(text) = children[0] else {
      XCTFail("Expected text child"); return
    }
    XCTAssertEqual(text, "   ")
  }

  // MARK: P-11
  func test_AC_P_011_significantWhitespaceInMixedContent() {
    let result = parser.parse("<p>Hello <b>World</b> end</p>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    // Should have text " end" with the leading space preserved
    if case let .text(lastText) = children.last {
      XCTAssertTrue(lastText.hasPrefix(" "), "Whitespace before 'end' should be preserved")
    }
  }

  // MARK: P-12
  func test_AC_P_012_entityReferencesInAttributeValue() {
    let result = parser.parse("<a href=\"a&amp;b\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(attrs[0].value, "a&b")
  }

  // MARK: P-13
  func test_AC_P_013_cdataChild() {
    let result = parser.parse("<root><![CDATA[data]]></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let cdataChildren = children.filter {
      if case .cdata = $0 { return true } else { return false }
    }
    XCTAssertEqual(cdataChildren.count, 1)
    guard case let .cdata(val) = cdataChildren[0] else {
      XCTFail("Expected cdata"); return
    }
    XCTAssertEqual(val, "data")
  }

  // MARK: P-14
  func test_AC_P_014_commentChild() {
    let result = parser.parse("<root><!-- comment --></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let commentChildren = children.filter {
      if case .comment = $0 { return true } else { return false }
    }
    XCTAssertEqual(commentChildren.count, 1)
  }

  // MARK: P-15
  func test_AC_P_015_processingInstructionChild() {
    let result = parser.parse("<root><?pi data?></root>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, _, children) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    let piChildren = children.filter {
      if case .processingInstruction = $0 { return true } else { return false }
    }
    XCTAssertEqual(piChildren.count, 1)
  }

  // MARK: P-16
  func test_AC_P_016_astRangeForSelfClosingRoot() {
    let source = "<root/>"
    let result = parser.parse(source)
    if let rootAST = extractRootAST(result) {
      // Half-open range [0, 7)
      XCTAssertEqual(rootAST.range.start.offset, 0)
      XCTAssertEqual(rootAST.range.end.offset, 7)
      XCTAssertEqual(rootAST.range.length, 7)
    } else {
      XCTFail("Expected root AST node")
    }
  }

  // MARK: P-17
  func test_AC_P_017_astAttributeNode() {
    let result = parser.parse("<root key=\"value\"/>")
    if let rootAST = extractRootAST(result) {
      let attrNodes = rootAST.children.filter {
        if case .attribute = $0.kind { return true } else { return false }
      }
      XCTAssertEqual(attrNodes.count, 1)
      if case let .attribute(prefix, localName, rawValue) = attrNodes[0].kind {
        XCTAssertNil(prefix)
        XCTAssertEqual(localName, "key")
        XCTAssertEqual(rawValue, "value")
      } else {
        XCTFail("Expected attribute AST node")
      }
      // Verify the attribute has a valid range
      XCTAssertGreaterThan(attrNodes[0].range.length, 0)
    } else {
      XCTFail("Expected root AST node")
    }
  }

  // MARK: P-18
  func test_AC_P_018_deeplyNested50Levels() {
    var source = ""
    for i in 0..<50 {
      source += "<e\(i)>"
    }
    source += "<leaf/>"
    for i in (0..<50).reversed() {
      source += "</e\(i)>"
    }
    let result = parser.parse(source)
    XCTAssertFalse(result.hasErrors, "50 levels of nesting should parse without errors")
    XCTAssertNotNil(extractRoot(result))
  }

  // MARK: P-19
  func test_AC_P_019_charReferenceInAttribute() {
    let result = parser.parse("<elem attr=\"&#60;value&#62;\"/>")
    XCTAssertFalse(result.hasErrors)
    guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
      XCTFail("Expected element"); return
    }
    XCTAssertEqual(attrs[0].value, "<value>")
  }

  // MARK: P-20
  func test_AC_P_020_emptyElementEquivalence() {
    let result1 = parser.parse("<root></root>")
    let result2 = parser.parse("<root/>")
    let root1 = extractRoot(result1)
    let root2 = extractRoot(result2)
    XCTAssertNotNil(root1)
    XCTAssertNotNil(root2)
    // Both should be elements with zero children
    if case let .element(_, name1, _, _, children1) = root1 {
      if case let .element(_, name2, _, _, children2) = root2 {
        XCTAssertEqual(name1, name2)
        XCTAssertEqual(children1.count, 0)
        XCTAssertEqual(children2.count, 0)
        // XmlValue should be structurally equivalent
        XCTAssertEqual(root1, root2)
      } else {
        XCTFail("Expected element for self-closing")
      }
    } else {
      XCTFail("Expected element for open/close")
    }
  }
}
