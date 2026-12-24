import XCTest
import XmlParser
import ParserCore
import Foundation

final class XmlIntegrationTests: XCTestCase {

    private let parser = XmlParser()

    // MARK: - Helper

    private func extractRoot(_ result: XmlParseResult) -> XmlValue? {
        guard case let .document(_, _, _, root, _) = result.value else { return nil }
        return root
    }

    // MARK: - IN-11: tokenize returns correct token kinds
    func test_tokenizeAPI() {
        let tokens = parser.tokenize("<root/>")
        XCTAssertFalse(tokens.isEmpty)
        XCTAssertEqual(tokens.last?.kind, .eof)
        let kinds = tokens.map(\.kind)
        XCTAssertTrue(kinds.contains(.leftAngleBracket))
        XCTAssertTrue(kinds.contains(.name))
        XCTAssertTrue(kinds.contains(.slashRightAngleBracket))
    }

    // MARK: - IN-12: parse returns complete result for valid input
    func test_parseReturnsCompleteResult() {
        let result = parser.parse("<root>text</root>")
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.tokens.isEmpty)
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - IN-13: parse returns partial result for malformed input
    func test_parseReturnsMalformedPartialResult() {
        let result = parser.parse("<a></b>")
        XCTAssertNotNil(result.value)
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - IN-14: hasErrors property
    func test_hasErrorsProperty() {
        let valid = parser.parse("<root/>")
        XCTAssertFalse(valid.hasErrors)

        let invalid = parser.parse("")
        XCTAssertTrue(invalid.hasErrors)
    }

    // MARK: - IN-10: parseFile with non-existent path
    func test_parseFileNotFound() {
        let url = URL(fileURLWithPath: "/nonexistent/path/test.xml")
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            if case SourceFileError.fileNotFound = error {
                // expected
            } else {
                XCTFail("Expected fileNotFound error")
            }
        }
    }

    // MARK: - E2E-01: Valid document round-trip
    func test_validDocumentRoundTrip() {
        let source = "<?xml version=\"1.0\"?><root><child attr=\"val\">text</child></root>"
        let result = parser.parse(source)
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - E2E-02: AST root range covers entire input
    func test_astRootRangeCoversInput() {
        let source = "<root/>"
        let result = parser.parse(source)
        guard let ast = result.ast else { XCTFail("No AST"); return }
        XCTAssertEqual(ast.range.start.offset, 0)
        XCTAssertEqual(ast.range.end.offset, source.utf8.count)
    }

    // MARK: - E2E-03: Non-EOF tokens span entire input
    func test_tokensCoverEntireInput() {
        let source = "<root attr=\"val\">text</root>"
        let tokens = parser.tokenize(source)
        let nonEof = tokens.filter { !$0.isEOF }
        guard let first = nonEof.first, let last = nonEof.last else {
            XCTFail("No tokens"); return
        }
        XCTAssertEqual(first.range.start.offset, 0)
        XCTAssertEqual(last.range.end.offset, source.utf8.count)
    }

    // MARK: - E2E-04: XmlValue and AST consistency
    func test_valueAndASTConsistency() {
        let result = parser.parse("<root><a/><b>text</b></root>")
        XCTAssertFalse(result.hasErrors)

        guard case let .element(_, rootName, _, _, children) = extractRoot(result) else {
            XCTFail("Expected root element"); return
        }
        XCTAssertEqual(rootName, "root")
        XCTAssertEqual(children.count, 2) // <a/> and <b>text</b>

        // AST should also have element nodes
        guard let docAST = result.ast else { XCTFail("No AST"); return }
        let rootAST = docAST.children.first(where: {
            if case .element(_, "root", _) = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(rootAST)
    }

    // MARK: - E2E-05: Complex document
    func test_complexDocument() {
        let source = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE root SYSTEM "test.dtd">
        <!-- prolog comment -->
        <?mypi prolog data?>
        <root xmlns="http://example.com" xmlns:ns="http://ns.example.com">
            <ns:child attr="value" ns:lang="en">
                Text content &amp; more
                <![CDATA[raw <data>]]>
                <!-- inner comment -->
                <?inner pi data?>
                <nested>&#169;</nested>
            </ns:child>
        </root>
        <!-- epilog comment -->
        """
        let result = parser.parse(source)
        XCTAssertFalse(result.hasErrors, "Errors: \(result.diagnostics.errors)")
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)

        guard case let .document(decl, _, prolog, root, epilog) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertNotNil(decl)
        XCTAssertEqual(decl?.version, "1.0")
        XCTAssertEqual(decl?.encoding, "UTF-8")
        XCTAssertNotNil(root)
        XCTAssertFalse(prolog.isEmpty)
        XCTAssertFalse(epilog.isEmpty)

        // Check root element namespace
        guard case let .element(_, rootName, rootNS, _, rootChildren) = root else {
            XCTFail("Expected root element"); return
        }
        XCTAssertEqual(rootName, "root")
        XCTAssertEqual(rootNS, "http://example.com")

        // Find ns:child
        let nsChild = rootChildren.first(where: {
            if case let .element(p, ln, _, _, _) = $0 { return p == "ns" && ln == "child" }
            return false
        })
        XCTAssertNotNil(nsChild)
        guard case let .element(_, _, nsChildURI, nsChildAttrs, nsChildChildren) = nsChild else {
            XCTFail("Expected ns:child"); return
        }
        XCTAssertEqual(nsChildURI, "http://ns.example.com")

        // Check child has various content types
        let hasText = nsChildChildren.contains(where: { if case .text = $0 { return true }; return false })
        let hasCData = nsChildChildren.contains(where: { if case .cdata = $0 { return true }; return false })
        let hasComment = nsChildChildren.contains(where: { if case .comment = $0 { return true }; return false })
        let hasPI = nsChildChildren.contains(where: { if case .processingInstruction = $0 { return true }; return false })
        let hasNested = nsChildChildren.contains(where: { if case .element = $0 { return true }; return false })
        XCTAssertTrue(hasText)
        XCTAssertTrue(hasCData)
        XCTAssertTrue(hasComment)
        XCTAssertTrue(hasPI)
        XCTAssertTrue(hasNested)

        // Check attribute resolution
        let langAttr = nsChildAttrs.first(where: { $0.localName == "lang" })
        XCTAssertNotNil(langAttr)
        XCTAssertEqual(langAttr?.prefix, "ns")
        XCTAssertEqual(langAttr?.namespaceURI, "http://ns.example.com")
    }

    // MARK: - E2E-06: Malformed input with partial recovery
    func test_malformedPartialRecovery() {
        let result = parser.parse("<root><a/><b/>")
        XCTAssertTrue(result.hasErrors)
        // Should still have partial value
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected partial element"); return
        }
        XCTAssertEqual(children.count, 2)
    }

    // MARK: - E2E-07: Token literal matches source substring
    func test_tokenLiteralMatchesSource() {
        let source = "<root attr=\"val\">text</root>"
        let tokens = parser.tokenize(source)
        for token in tokens where !token.isEOF {
            let extracted = token.range.substring(from: source)
            XCTAssertEqual(extracted, token.literal,
                          "Token \(token.kind) at offset \(token.range.start.offset): extracted '\(extracted)' != literal '\(token.literal)'")
        }
    }

    // MARK: - E2E-10: Diagnostics have valid info
    func test_diagnosticsHaveValidInfo() {
        let result = parser.parse("<a></b>")
        XCTAssertTrue(result.hasErrors)
        for diag in result.diagnostics.errors {
            XCTAssertFalse(diag.message.isEmpty)
            XCTAssertTrue(diag.severity == .error)
            XCTAssertTrue(diag.range.start.line >= 0)
            XCTAssertTrue(diag.range.start.column >= 0)
        }
    }

    // MARK: - E2E-11: All XML features document
    func test_allXmlFeatures() {
        let source = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <!DOCTYPE root SYSTEM "test.dtd">
        <root xmlns="http://default.example.com" xmlns:ns="http://ns.example.com" attr="val">
            <ns:elem ns:a="1">text &amp; more &lt;stuff&gt;</ns:elem>
            <![CDATA[cdata content]]>
            <!-- a comment -->
            <?process instruction?>
            <charRefs>&#65;&#x42;</charRefs>
        </root>
        """
        let result = parser.parse(source)
        XCTAssertFalse(result.hasErrors, "Errors: \(result.diagnostics.errors)")
        XCTAssertNotNil(result.value)

        guard case let .document(decl, _, _, root, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertEqual(decl?.version, "1.0")
        XCTAssertEqual(decl?.encoding, "UTF-8")
        XCTAssertEqual(decl?.standalone, "yes")
        XCTAssertNotNil(root)
    }

    // MARK: - E2E-12: parse vs parseFile consistency
    func test_parseVsParseFileConsistency() throws {
        let source = "<root><child/></root>"
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("xml_test_\(UUID().uuidString).xml")
        try source.write(to: tmpURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let parseResult = parser.parse(source)
        let fileResult = try parser.parseFile(at: tmpURL)

        XCTAssertEqual(parseResult.value, fileResult.value)
        XCTAssertEqual(parseResult.hasErrors, fileResult.hasErrors)
    }

    // MARK: - ER-12: Multiple entity refs in single text
    func test_multipleEntityRefsInText() {
        let result = parser.parse("<r>&lt;div class=&quot;x&quot;&gt;</r>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        // Collect all text children
        let combined = children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }.joined()
        XCTAssertEqual(combined, "<div class=\"x\">")
    }

    // MARK: - ER-10: Multi-byte char ref (emoji)
    func test_multiByteCharRef() {
        let result = parser.parse("<r>&#x1F600;</r>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        let texts = children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }
        XCTAssertEqual(texts.joined(), "\u{1F600}")
    }

    // MARK: - PE-18: All five built-in entities in text and attrs
    func test_allFiveBuiltinEntities() {
        let result = parser.parse("<r attr=\"&amp;&lt;&gt;&apos;&quot;\">&amp;&lt;&gt;&apos;&quot;</r>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "&<>'\"")
        let combined = children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }.joined()
        XCTAssertEqual(combined, "&<>'\"")
    }

    // MARK: - PE-20: Self-closing with multiple namespace attrs
    func test_selfClosingMultipleNamespaces() {
        let result = parser.parse("<root xmlns=\"a\" xmlns:b=\"c\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, nsURI, _, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(nsURI, "a")
    }

    // MARK: - CC-08/09: Document-level comments
    func test_documentLevelComments() {
        let result = parser.parse("<!-- before --><root/><!-- after -->")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, prolog, _, epilog) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertTrue(prolog.contains(where: { if case .comment = $0 { return true }; return false }))
        XCTAssertTrue(epilog.contains(where: { if case .comment = $0 { return true }; return false }))
    }

    // MARK: - CC-13: Document-level PIs
    func test_documentLevelPIs() {
        let result = parser.parse("<?before data?><root/><?after data?>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, prolog, _, epilog) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertTrue(prolog.contains(where: { if case .processingInstruction = $0 { return true }; return false }))
        XCTAssertTrue(epilog.contains(where: { if case .processingInstruction = $0 { return true }; return false }))
    }

    // MARK: - CC-04: Adjacent CDATA sections
    func test_adjacentCDATASections() {
        let result = parser.parse("<root><![CDATA[a]]><![CDATA[b]]></root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        let cdataChildren = children.filter { if case .cdata = $0 { return true }; return false }
        XCTAssertEqual(cdataChildren.count, 2)
    }

    // MARK: - CC-16: Mixed content order preservation
    func test_mixedContentOrder() {
        let result = parser.parse("<root>text1<![CDATA[cdata]]><!-- comment --><?pi data?><child/>text2</root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertTrue(children.count >= 5)
        // Check order: text, cdata, comment, pi, element, text
        if case .text = children[0] {} else { XCTFail("Expected text first") }
        if case .cdata = children[1] {} else { XCTFail("Expected cdata second") }
        if case .comment = children[2] {} else { XCTFail("Expected comment third") }
        if case .processingInstruction = children[3] {} else { XCTFail("Expected PI fourth") }
        if case .element = children[4] {} else { XCTFail("Expected element fifth") }
    }

    // MARK: - PR-06: No root element
    func test_noRootElement() {
        let result = parser.parse("<!-- just a comment -->")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - NS-07: Prefix rebinding
    func test_prefixRebinding() {
        let source = "<root xmlns:ns=\"uri1\"><child xmlns:ns=\"uri2\"><ns:elem/></child></root>"
        let result = parser.parse(source)
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, _, rootChildren) = extractRoot(result) else {
            XCTFail("Expected root"); return
        }
        guard case let .element(_, _, _, _, childChildren) = rootChildren[0] else {
            XCTFail("Expected child"); return
        }
        guard case let .element(_, _, nsURI, _, _) = childChildren[0] else {
            XCTFail("Expected ns:elem"); return
        }
        XCTAssertEqual(nsURI, "uri2")
    }

    // MARK: - NS-20: xml prefix rebinding prohibition
    func test_xmlPrefixRebindingProhibited() {
        let result = parser.parse("<root xmlns:xml=\"http://wrong.example.com/\"/>")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - NS-21: xmlns URI binding prohibition
    func test_xmlnsURIBindingProhibited() {
        let result = parser.parse("<root xmlns:foo=\"http://www.w3.org/2000/xmlns/\"/>")
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - Unicode element names
    func test_unicodeElementNames() {
        let result = parser.parse("<datos/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, name, _, _, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(name, "datos")
    }

    // MARK: - Attribute single quotes via parser
    func test_attrSingleQuotes() {
        let result = parser.parse("<e key='value'/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "value")
    }

    // MARK: - XD-05: XML declaration in AST
    func test_xmlDeclInAST() {
        let result = parser.parse("<?xml version=\"1.0\"?><root/>")
        guard let ast = result.ast else { XCTFail("No AST"); return }
        let declAST = ast.children.first(where: { $0.kind == .xmlDeclaration })
        XCTAssertNotNil(declAST)
    }

    // MARK: - Error position accuracy (PR-13)
    func test_errorPositionAccuracy() {
        let source = "<root>\n\n\n\n<a></b>\n</root>"
        let result = parser.parse(source)
        XCTAssertTrue(result.hasErrors)
        let mismatch = result.diagnostics.errors.first(where: { $0.message.contains("Mismatched") })
        XCTAssertNotNil(mismatch)
        // The mismatch should be on line 4 (0-indexed)
        XCTAssertEqual(mismatch?.range.start.line, 4)
    }
}
