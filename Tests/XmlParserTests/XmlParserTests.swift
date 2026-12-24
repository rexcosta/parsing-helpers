import XCTest
import XmlParser
import ParserCore

final class XmlParserTests: XCTestCase {

    private let parser = XmlParser()

    // MARK: - Helper

    private func extractRoot(_ result: XmlParseResult) -> XmlValue? {
        guard case let .document(_, _, _, root, _) = result.value else { return nil }
        return root
    }

    // MARK: - P-01: Single empty element (self-closing)
    func test_singleEmptyElement() {
        let result = parser.parse("<root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(prefix, localName, _, attrs, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertNil(prefix)
        XCTAssertEqual(localName, "root")
        XCTAssertTrue(attrs.isEmpty)
        XCTAssertTrue(children.isEmpty)
    }

    // MARK: - P-02: Open/close tags
    func test_openCloseTags() {
        let result = parser.parse("<root></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, localName, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(localName, "root")
        XCTAssertTrue(children.isEmpty)
    }

    // MARK: - P-03: Single attribute
    func test_singleAttribute() {
        let result = parser.parse("<root key=\"value\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs.count, 1)
        XCTAssertEqual(attrs[0].localName, "key")
        XCTAssertEqual(attrs[0].value, "value")
    }

    // MARK: - P-04: Multiple attributes
    func test_multipleAttributes() {
        let result = parser.parse("<root a=\"1\" b=\"2\" c=\"3\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs.count, 3)
        XCTAssertEqual(attrs[0].localName, "a")
        XCTAssertEqual(attrs[0].value, "1")
        XCTAssertEqual(attrs[1].localName, "b")
        XCTAssertEqual(attrs[2].localName, "c")
    }

    // MARK: - P-05: Text content
    func test_textContent() {
        let result = parser.parse("<root>Hello World</root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 1)
        guard case let .text(text) = children[0] else {
            XCTFail("Expected text"); return
        }
        XCTAssertEqual(text, "Hello World")
    }

    // MARK: - P-06: Nested elements
    func test_nestedElements() {
        let result = parser.parse("<a><b><c/></b></a>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, aName, _, _, aChildren) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(aName, "a")
        XCTAssertEqual(aChildren.count, 1)
        guard case let .element(_, bName, _, _, bChildren) = aChildren[0] else {
            XCTFail("Expected element b"); return
        }
        XCTAssertEqual(bName, "b")
        XCTAssertEqual(bChildren.count, 1)
        guard case let .element(_, cName, _, _, _) = bChildren[0] else {
            XCTFail("Expected element c"); return
        }
        XCTAssertEqual(cName, "c")
    }

    // MARK: - P-07: Mixed content
    func test_mixedContent() {
        let result = parser.parse("<p>Hello <b>World</b>!</p>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 3)
        guard case .text("Hello ") = children[0] else {
            XCTFail("Expected text 'Hello '"); return
        }
        guard case let .element(_, bName, _, _, _) = children[1] else {
            XCTFail("Expected element b"); return
        }
        XCTAssertEqual(bName, "b")
        guard case .text("!") = children[2] else {
            XCTFail("Expected text '!'"); return
        }
    }

    // MARK: - P-08: Multiple child elements
    func test_multipleChildren() {
        let result = parser.parse("<root><a/><b/><c/></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 3)
    }

    // MARK: - P-09: Attributes and children
    func test_attributesAndChildren() {
        let result = parser.parse("<div class=\"main\"><p>text</p></div>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs.count, 1)
        XCTAssertEqual(attrs[0].value, "main")
        XCTAssertEqual(children.count, 1)
    }

    // MARK: - P-10: Whitespace-only text
    func test_whitespaceOnlyText() {
        let result = parser.parse("<root>   </root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 1)
        guard case let .text(text) = children[0] else {
            XCTFail("Expected text"); return
        }
        XCTAssertEqual(text, "   ")
    }

    // MARK: - P-12: Entity reference in attribute value
    func test_entityRefInAttrValue() {
        let result = parser.parse("<a href=\"a&amp;b\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "a&b")
    }

    // MARK: - P-13: Element with CDATA child
    func test_cdataChild() {
        let result = parser.parse("<root><![CDATA[data]]></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 1)
        guard case let .cdata(content) = children[0] else {
            XCTFail("Expected cdata"); return
        }
        XCTAssertEqual(content, "data")
    }

    // MARK: - P-14: Element with comment child
    func test_commentChild() {
        let result = parser.parse("<root><!-- comment --></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 1)
        guard case .comment = children[0] else {
            XCTFail("Expected comment"); return
        }
    }

    // MARK: - P-15: Element with PI child
    func test_piChild() {
        let result = parser.parse("<root><?pi data?></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 1)
        guard case let .processingInstruction(target, data) = children[0] else {
            XCTFail("Expected PI"); return
        }
        XCTAssertEqual(target, "pi")
        XCTAssertEqual(data, "data")
    }

    // MARK: - P-16: AST range for self-closing element
    func test_astRangeForSelfClosingElement() {
        let result = parser.parse("<root/>")
        XCTAssertNotNil(result.ast)
        // The document AST root contains the element as a child
        guard let docAST = result.ast else { XCTFail("No AST"); return }
        let elementAST = docAST.children.first(where: {
            if case .element = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(elementAST)
        XCTAssertEqual(elementAST?.range.start.offset, 0)
        XCTAssertEqual(elementAST?.range.end.offset, 7) // <root/> = 7 bytes
    }

    // MARK: - P-18: Deep nesting (50 levels)
    func test_deepNesting50() {
        let open = String(repeating: "<a>", count: 50)
        let close = String(repeating: "</a>", count: 50)
        let source = open + close
        let result = parser.parse(source)
        XCTAssertFalse(result.hasErrors)
        XCTAssertNotNil(extractRoot(result))
    }

    // MARK: - P-19: Char reference in attribute value
    func test_charRefInAttrValue() {
        let result = parser.parse("<e attr=\"&#60;\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "<")
    }

    // MARK: - P-20: Empty open/close vs self-closing equivalence
    func test_openCloseVsSelfClosing() {
        let result1 = parser.parse("<root></root>")
        let result2 = parser.parse("<root/>")
        let root1 = extractRoot(result1)
        let root2 = extractRoot(result2)
        XCTAssertEqual(root1, root2)
    }

    // MARK: - XD-01: Minimal XML declaration
    func test_minimalXmlDecl() {
        let result = parser.parse("<?xml version=\"1.0\"?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(decl, _, _, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertNotNil(decl)
        XCTAssertEqual(decl?.version, "1.0")
        XCTAssertNil(decl?.encoding)
        XCTAssertNil(decl?.standalone)
    }

    // MARK: - XD-02: XML declaration with encoding
    func test_xmlDeclWithEncoding() {
        let result = parser.parse("<?xml version=\"1.0\" encoding=\"UTF-8\"?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(decl, _, _, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertEqual(decl?.encoding, "UTF-8")
    }

    // MARK: - XD-03: XML declaration with standalone
    func test_xmlDeclWithStandalone() {
        let result = parser.parse("<?xml version=\"1.0\" standalone=\"yes\"?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(decl, _, _, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertEqual(decl?.standalone, "yes")
    }

    // MARK: - XD-04: Full XML declaration
    func test_fullXmlDecl() {
        let result = parser.parse("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(decl, _, _, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertEqual(decl?.version, "1.0")
        XCTAssertEqual(decl?.encoding, "UTF-8")
        XCTAssertEqual(decl?.standalone, "no")
    }

    // MARK: - XD-06: Single-quoted version
    func test_xmlDeclSingleQuotes() {
        let result = parser.parse("<?xml version='1.0'?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(decl, _, _, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertEqual(decl?.version, "1.0")
    }

    // MARK: - XD-10: Unsupported version
    func test_xmlDeclUnsupportedVersion() {
        let result = parser.parse("<?xml version=\"2.0\"?><root/>")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - XD-11: Invalid standalone value
    func test_xmlDeclInvalidStandalone() {
        let result = parser.parse("<?xml version=\"1.0\" standalone=\"maybe\"?><root/>")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - XD-12: Document without XML declaration
    func test_noXmlDeclaration() {
        let result = parser.parse("<root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(decl, _, _, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertNil(decl)
    }

    // MARK: - NS-01: Default namespace
    func test_defaultNamespace() {
        let result = parser.parse("<root xmlns=\"http://example.com\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, nsURI, _, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(nsURI, "http://example.com")
    }

    // MARK: - NS-02: Prefixed namespace declaration
    func test_prefixedNamespaceDecl() {
        let result = parser.parse("<root xmlns:ns=\"http://example.com\"><ns:child/></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .element(prefix, localName, nsURI, _, _) = children[0] else {
            XCTFail("Expected child element"); return
        }
        XCTAssertEqual(prefix, "ns")
        XCTAssertEqual(localName, "child")
        XCTAssertEqual(nsURI, "http://example.com")
    }

    // MARK: - NS-04: Prefixed attribute namespace
    func test_prefixedAttributeNamespace() {
        let result = parser.parse("<root xmlns:ns=\"http://example.com\" ns:attr=\"val\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        let nsAttr = attrs.first(where: { $0.localName == "attr" })
        XCTAssertNotNil(nsAttr)
        XCTAssertEqual(nsAttr?.namespaceURI, "http://example.com")
    }

    // MARK: - NS-06: Child overrides default namespace
    func test_childOverridesDefaultNamespace() {
        let result = parser.parse("<root xmlns=\"uri1\"><child xmlns=\"uri2\"/></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, rootNS, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(rootNS, "uri1")
        guard case let .element(_, _, childNS, _, _) = children[0] else {
            XCTFail("Expected child"); return
        }
        XCTAssertEqual(childNS, "uri2")
    }

    // MARK: - NS-09: No namespace
    func test_noNamespace() {
        let result = parser.parse("<root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, nsURI, _, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertNil(nsURI)
    }

    // MARK: - NS-10: Undeclared prefix
    func test_undeclaredPrefix() {
        let result = parser.parse("<ns:root/>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("Undeclared namespace prefix") }))
    }

    // MARK: - NS-12: xml prefix implicit
    func test_xmlPrefixImplicit() {
        let result = parser.parse("<root xml:lang=\"en\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        let langAttr = attrs.first(where: { $0.localName == "lang" })
        XCTAssertEqual(langAttr?.namespaceURI, "http://www.w3.org/XML/1998/namespace")
    }

    // MARK: - NS-16: Empty xmlns undeclares default namespace
    func test_emptyXmlnsUndeclares() {
        let result = parser.parse("<root xmlns=\"uri1\"><child xmlns=\"\"><inner/></child></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .element(_, _, childNS, _, childChildren) = children[0] else {
            XCTFail("Expected child"); return
        }
        XCTAssertNil(childNS) // undeclared
        guard case let .element(_, _, innerNS, _, _) = childChildren[0] else {
            XCTFail("Expected inner"); return
        }
        XCTAssertNil(innerNS) // no default ns
    }

    // MARK: - NS-17: Empty prefixed namespace
    func test_emptyPrefixedNamespace() {
        let result = parser.parse("<root xmlns:ns=\"\"/>")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - NS-22: Unprefixed attribute not in default namespace
    func test_unprefixedAttrNotInDefaultNS() {
        let result = parser.parse("<root xmlns=\"http://example.com\" attr=\"val\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        let attr = attrs.first(where: { $0.localName == "attr" })
        XCTAssertNil(attr?.namespaceURI)
    }

    // MARK: - CC-01: CDATA preserves markup chars
    func test_cdataPreservesContent() {
        let result = parser.parse("<root><![CDATA[raw <content> & stuff]]></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .cdata(content) = children[0] else {
            XCTFail("Expected cdata"); return
        }
        XCTAssertEqual(content, "raw <content> & stuff")
    }

    // MARK: - CC-02: Empty CDATA
    func test_emptyCDATA() {
        let result = parser.parse("<root><![CDATA[]]></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .cdata(content) = children[0] else {
            XCTFail("Expected cdata"); return
        }
        XCTAssertEqual(content, "")
    }

    // MARK: - CC-06: Comment body
    func test_commentBody() {
        let result = parser.parse("<root><!-- text --></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .comment(body) = children[0] else {
            XCTFail("Expected comment"); return
        }
        XCTAssertEqual(body, " text ")
    }

    // MARK: - CC-07: Empty comment
    func test_emptyCommentParser() {
        let result = parser.parse("<root><!----></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .comment(body) = children[0] else {
            XCTFail("Expected comment"); return
        }
        XCTAssertEqual(body, "")
    }

    // MARK: - CC-11: PI with data
    func test_piWithData() {
        let result = parser.parse("<root><?mypi some data here?></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .processingInstruction(target, data) = children[0] else {
            XCTFail("Expected PI"); return
        }
        XCTAssertEqual(target, "mypi")
        XCTAssertEqual(data, "some data here")
    }

    // MARK: - CC-12: PI with no data
    func test_piNoDataParser() {
        let result = parser.parse("<root><?mypi?></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .processingInstruction(target, data) = children[0] else {
            XCTFail("Expected PI"); return
        }
        XCTAssertEqual(target, "mypi")
        XCTAssertTrue(data == nil || data?.isEmpty == true)
    }

    // MARK: - DTD-01: Minimal DOCTYPE
    func test_minimalDoctype() {
        let result = parser.parse("<!DOCTYPE root><root/>")
        XCTAssertFalse(result.hasErrors)
        XCTAssertNotNil(result.ast)
    }

    // MARK: - DTD-02: DOCTYPE with SYSTEM
    func test_doctypeSystem() {
        let result = parser.parse("<!DOCTYPE root SYSTEM \"root.dtd\"><root/>")
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - DTD-03: DOCTYPE with PUBLIC
    func test_doctypePublic() {
        let result = parser.parse("<!DOCTYPE root PUBLIC \"-//Example//DTD//EN\" \"root.dtd\"><root/>")
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - ER-01..05: Built-in entity resolution in text
    func test_builtinEntitiesInText() {
        let result = parser.parse("<r>&amp;&lt;&gt;&apos;&quot;</r>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        // Entity references produce separate text children
        let texts = children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }
        let combined = texts.joined()
        XCTAssertEqual(combined, "&<>'\"")
    }

    // MARK: - ER-06: Entity in attribute value
    func test_entityInAttrValue() {
        let result = parser.parse("<a href=\"a&amp;b\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "a&b")
    }

    // MARK: - ER-07: Decimal char ref (copyright)
    func test_decimalCharRefCopyright() {
        let result = parser.parse("<r>&#169;</r>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        let texts = children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }
        XCTAssertEqual(texts.joined(), "\u{00A9}")
    }

    // MARK: - ER-08: Hex char ref (copyright)
    func test_hexCharRefCopyright() {
        let result = parser.parse("<r>&#xA9;</r>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        let texts = children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }
        XCTAssertEqual(texts.joined(), "\u{00A9}")
    }

    // MARK: - ER-11: Char refs in attribute values
    func test_charRefsInAttrValue() {
        let result = parser.parse("<elem attr=\"&#60;value&#62;\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "<value>")
    }

    // MARK: - ER-15: Undeclared entity reference
    func test_undeclaredEntityRef() {
        let result = parser.parse("<r>&unknown;</r>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("Undeclared entity") }))
    }

    // MARK: - ER-17: Whitespace char refs
    func test_whitespaceCharRefsParser() {
        let result = parser.parse("<r>&#9;&#10;&#13;</r>")
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - PE-01: Empty input
    func test_emptyInput() {
        let result = parser.parse("")
        XCTAssertNil(extractRoot(result))
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - PE-02: Whitespace-only input
    func test_whitespaceOnlyInput() {
        let result = parser.parse("   \n\t  ")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - PE-03: Deep nesting (200 levels)
    func test_deepNesting200() {
        let open = String(repeating: "<a>", count: 200)
        let close = String(repeating: "</a>", count: 200)
        let source = open + close
        let result = parser.parse(source)
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - PE-04: Excessive nesting (depth limit)
    func test_depthLimitExceeded() {
        let open = String(repeating: "<a>", count: 513)
        let close = String(repeating: "</a>", count: 513)
        let source = open + close
        let result = parser.parse(source)
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("nesting depth") }))
    }

    // MARK: - PE-05: 100 attributes
    func test_manyAttributes() {
        var attrs = ""
        for i in 0..<100 {
            attrs += " attr\(i)=\"val\(i)\""
        }
        let result = parser.parse("<root\(attrs)/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attributes, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attributes.count, 100)
    }

    // MARK: - PE-09: Empty self-closing element range
    func test_selfClosingRange() {
        let result = parser.parse("<x/>")
        guard let docAST = result.ast else { XCTFail("No AST"); return }
        let elementAST = docAST.children.first(where: {
            if case .element = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(elementAST)
        XCTAssertEqual(elementAST?.range.length, 4) // <x/> = 4 bytes
    }

    // MARK: - PE-11: XML declaration + root
    func test_xmlDeclPlusRoot() {
        let result = parser.parse("<?xml version=\"1.0\"?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(decl, _, _, root, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertNotNil(decl)
        XCTAssertNotNil(root)
    }

    // MARK: - PE-12: Comments and PIs before root
    func test_prologContent() {
        let result = parser.parse("<!-- comment --><?pi?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, prolog, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertEqual(prolog.count, 2)
    }

    // MARK: - PE-13: Comments and PIs after root
    func test_epilogContent() {
        let result = parser.parse("<root/><!-- comment --><?pi?>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, _, _, epilog) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertEqual(epilog.count, 2)
    }

    // MARK: - PE-14: Empty attribute value
    func test_emptyAttrValue() {
        let result = parser.parse("<elem attr=\"\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "")
    }

    // MARK: - PE-15: Tokens populated
    func test_tokensPopulated() {
        let result = parser.parse("<root/>")
        XCTAssertFalse(result.tokens.isEmpty)
        XCTAssertTrue(result.tokens.last?.isEOF ?? false)
    }

    // MARK: - PE-21: Depth limit 512 OK, 513 error
    func test_depthLimit512ok() {
        let open = String(repeating: "<a>", count: 512)
        let close = String(repeating: "</a>", count: 512)
        let result = parser.parse(open + close)
        XCTAssertFalse(result.hasErrors)
    }

    func test_depthLimit513error() {
        let open = String(repeating: "<a>", count: 513)
        let close = String(repeating: "</a>", count: 513)
        let result = parser.parse(open + close)
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("512") }))
    }

    // MARK: - PR-01: Mismatched tags
    func test_mismatchedTags() {
        let result = parser.parse("<a></b>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("Mismatched") }))
    }

    // MARK: - PR-02: Unclosed tags
    func test_unclosedTags() {
        let result = parser.parse("<root><child>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertNotNil(result.ast) // partial AST
    }

    // MARK: - PR-04: Duplicate attribute
    func test_duplicateAttribute() {
        let result = parser.parse("<elem a=\"1\" a=\"2\"/>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("Duplicate attribute") }))
    }

    // MARK: - PR-07: Multiple root elements
    func test_multipleRoots() {
        let result = parser.parse("<a/><b/>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("Multiple root") }))
    }

    // MARK: - PR-08: Trailing content
    func test_trailingContent() {
        let result = parser.parse("<root/>extra text")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("content after root") || $0.message.contains("Trailing") }))
    }

    // MARK: - PR-11: Unescaped ampersand
    func test_unescapedAmpersand() {
        let result = parser.parse("<root>a & b</root>")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - PR-14: Multiple errors in single document
    func test_multipleErrorsInDocument() {
        let result = parser.parse("<a a=\"1\" a=\"2\">&unknown;</b>")
        XCTAssertTrue(result.diagnostics.errors.count >= 2)
    }

    // MARK: - PR-15: Unclosed root with children
    func test_unclosedRootWithChildren() {
        let result = parser.parse("<root><a/><b/>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertNotNil(result.ast)
        // Should have partial value
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(children.count, 2)
    }

    // MARK: - PR-16: Close tag with attributes
    func test_closeTagWithAttributes() {
        let result = parser.parse("<root></root attr=\"val\">")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.errors.contains(where: { $0.message.contains("not allowed on closing") }))
    }

    // MARK: - NS-08: Namespace scoping restoration
    func test_namespaceScopingRestoration() {
        let source = "<root xmlns:ns=\"uri1\"><child xmlns:ns=\"uri2\"/><ns:elem/></root>"
        let result = parser.parse(source)
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        // children[1] = ns:elem should resolve to uri1
        guard case let .element(_, _, nsURI, _, _) = children[1] else {
            XCTFail("Expected ns:elem"); return
        }
        XCTAssertEqual(nsURI, "uri1")
    }

    // MARK: - NS-15: Multiple namespace declarations
    func test_multipleNamespaceDecls() {
        let result = parser.parse("<root xmlns:a=\"uri1\" xmlns:b=\"uri2\"><a:x/><b:y/></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        guard case let .element(_, _, nsA, _, _) = children[0] else {
            XCTFail("Expected a:x"); return
        }
        XCTAssertEqual(nsA, "uri1")
        guard case let .element(_, _, nsB, _, _) = children[1] else {
            XCTFail("Expected b:y"); return
        }
        XCTAssertEqual(nsB, "uri2")
    }
}
