import XCTest
import XmlParser
import ParserCore
import ParserTestUtilities

// MARK: - ER-01 through ER-22: Entity Resolution

final class XmlEntityACTests: XCTestCase {

    private let parser = XmlParser()

    private func extractRoot(_ result: XmlParseResult) -> XmlValue? {
        guard case let .document(_, _, _, root, _) = result.value else { return nil }
        return root
    }

    private func extractChildren(_ result: XmlParseResult) -> [XmlValue] {
        guard case let .element(_, _, _, _, children) = extractRoot(result) else { return [] }
        return children
    }

    private func extractTextContent(_ result: XmlParseResult) -> String? {
        let children = extractChildren(result)
        return children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }.joined()
    }

    // MARK: - ER-01: &amp; resolves to &
    func test_ER01_ampResolves() {
        let result = parser.parse("<root>&amp;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "&")
    }

    // MARK: - ER-02: &lt; resolves to <
    func test_ER02_ltResolves() {
        let result = parser.parse("<root>&lt;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "<")
    }

    // MARK: - ER-03: &gt; resolves to >
    func test_ER03_gtResolves() {
        let result = parser.parse("<root>&gt;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, ">")
    }

    // MARK: - ER-04: &apos; resolves to '
    func test_ER04_aposResolves() {
        let result = parser.parse("<root>&apos;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "'")
    }

    // MARK: - ER-05: &quot; resolves to "
    func test_ER05_quotResolves() {
        let result = parser.parse("<root>&quot;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "\"")
    }

    // MARK: - ER-06: Built-in entities in attribute values
    func test_ER06_builtInEntitiesInAttributes() {
        let result = parser.parse("<a href=\"a&amp;b\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "a&b")
    }

    // MARK: - ER-07: Decimal char reference &#169; resolves to copyright symbol
    func test_ER07_decimalCharReference() {
        let result = parser.parse("<root>&#169;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "\u{00A9}")
    }

    // MARK: - ER-08: Hex char reference &#xA9; resolves to copyright symbol
    func test_ER08_hexCharReference() {
        let result = parser.parse("<root>&#xA9;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "\u{00A9}")
    }

    // MARK: - ER-09: Hex upper and lower case both resolve to same character
    func test_ER09_hexCaseInsensitive() {
        let resultUpper = parser.parse("<root>&#xA9;</root>")
        let resultLower = parser.parse("<root>&#xa9;</root>")
        XCTAssertFalse(resultUpper.hasErrors)
        XCTAssertFalse(resultLower.hasErrors)
        let textUpper = extractTextContent(resultUpper)
        let textLower = extractTextContent(resultLower)
        XCTAssertEqual(textUpper, textLower)
        XCTAssertEqual(textUpper, "\u{00A9}")
    }

    // MARK: - ER-10: Multi-byte Unicode char reference (emoji)
    func test_ER10_multiByteUnicodeCharRef() {
        let result = parser.parse("<root>&#x1F600;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "\u{1F600}")
    }

    // MARK: - ER-11: Character references in attribute values
    func test_ER11_charRefsInAttributes() {
        let result = parser.parse("<elem attr=\"&#60;value&#62;\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "<value>")
    }

    // MARK: - ER-12: Multiple entity references in single text node
    func test_ER12_multipleEntityRefsInText() {
        let result = parser.parse("<root>&lt;div class=&quot;x&quot;&gt;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "<div class=\"x\">")
    }

    // MARK: - ER-13: User-defined entity from DTD resolves in text
    func test_ER13_userDefinedEntityResolves() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY myEntity \"replacement\"> ]><root>&myEntity;</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "replacement")
    }

    func test_ER13_entityInAttributeValueAndInAnotherEntity() {
        let result = parser.parse(
            "<!DOCTYPE r [<!ENTITY co \"ACME\"><!ENTITY full \"&co; &amp; Co\">]><r a=\"&lt;&full;&gt; &co;\">&full;</r>"
        )
        XCTAssertTrue(result.diagnostics.isEmpty)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else { XCTFail("Expected element"); return }
        XCTAssertEqual(attrs[0].value, "<ACME & Co> ACME")
        XCTAssertEqual(extractTextContent(result), "ACME & Co")
    }

    func test_ER13_namespaceNameFromAnEntity() {
        let result = parser.parse("<!DOCTYPE r [<!ENTITY owl \"urn:owl#\">]><r xmlns:o=\"&owl;\" about=\"&owl;Thing\"><o:a/></r>")
        XCTAssertTrue(result.diagnostics.isEmpty)
        guard case let .element(_, _, _, attrs, children) = extractRoot(result),
          case let .element(_, _, uri, _, _) = children.first
        else { XCTFail("Expected r with o:a"); return }
        XCTAssertEqual(uri, "urn:owl#")
        XCTAssertEqual(attrs.last?.value, "urn:owl#Thing")
    }

    func test_ER13_textAroundTheReference() {
        let result = parser.parse("<!DOCTYPE r [<!ENTITY co \"ACME\">]><r a=\"é&co;日本&co;&amp;\"/>")
        XCTAssertTrue(result.diagnostics.isEmpty)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else { XCTFail("Expected element"); return }
        XCTAssertEqual(attrs[0].value, "éACME日本ACME&")
    }

    func test_ER13_parameterEntityIsNoGeneralEntity() {
        let result = parser.parse("<!DOCTYPE r [<!ENTITY % p \"x\">]><r a=\"&p;\">&p;</r>")
        XCTAssertEqual(extractTextContent(result), "&p;")
        XCTAssertEqual(result.diagnostics.map(\.code), [
            XmlDiagnosticCode.undeclaredEntityReference.rawValue, XmlDiagnosticCode.undeclaredEntity.rawValue,
        ])
    }

    func test_ER13_entityNameOutsideASCII() {
        let result = parser.parse("<!DOCTYPE r [<!ENTITY été \"summer\">]><r a=\"&été;\">&été; &là;</r>")
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else { XCTFail("Expected element"); return }
        XCTAssertEqual(attrs[0].value, "summer")
        XCTAssertEqual(extractTextContent(result), "summer &là;")
    }

    func test_ER13_firstDeclarationCounts() {
        let result = parser.parse("<!DOCTYPE r [<!ENTITY a \"1\"><!ENTITY a \"2\">]><r>&a;</r>")
        XCTAssertEqual(extractTextContent(result), "1")
    }

    // MARK: - ER-14: User-defined entity with built-in refs resolves recursively
    func test_ER14_entityWithBuiltInRefsResolvesRecursively() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY special \"a&amp;b\"> ]><root>&special;</root>")
        let text = extractTextContent(result)
        // The entity replacement text "a&amp;b" should resolve &amp; to &, yielding "a&b"
        XCTAssertEqual(text, "a&b")
    }

    func test_ER14_referencesInAnEntityAreResolvedOnce() {
        let result = parser.parse(
            "<!DOCTYPE r [<!ENTITY a \"AT&amp;T;\"><!ENTITY b \"&amp;lt;\"><!ENTITY c \"&#38;#60;\">]><r>&a; &b; &c;</r>"
        )
        XCTAssertTrue(result.diagnostics.isEmpty)
        XCTAssertEqual(extractTextContent(result), "AT&T; &lt; <")
    }

    func test_ER14_textAroundBadReferences() {
        let result = parser.parse(
            "<!DOCTYPE r [<!ENTITY co \"ACME\"><!ENTITY a \"1&a;2&no;3&#38;#1;4 & &co;\">]><r>&a;</r>"
        )
        XCTAssertEqual(extractTextContent(result), "1&a;2&no;3&#1;4 & ACME")
        XCTAssertEqual(result.diagnostics.map(\.code), [
            XmlDiagnosticCode.unescapedAmpersand, .undeclaredEntityReference, .recursiveEntityReference, .undeclaredEntity, .invalidCharacterReference,
        ].map(\.rawValue))
    }

    // MARK: - ER-15: Undeclared entity reference produces error
    func test_ER15_undeclaredEntityProducesError() {
        let result = parser.parse("<root>&unknown;</root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.undeclaredEntityReference.rawValue ||
                $0.code == XmlDiagnosticCode.undeclaredEntity.rawValue ||
                $0.message.lowercased().contains("undeclared")
            )
        })
    }

    func test_ER15_undeclaredEntityInAttributeValue() {
        let result = parser.parse("<!DOCTYPE r [<!ENTITY a \"1\">]><r x=\"&a;&unknown;\"/>")
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else { XCTFail("Expected element"); return }
        XCTAssertEqual(attrs[0].value, "1&unknown;")
        XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.undeclaredEntityReference.rawValue])
        XCTAssertEqual(result.diagnostics.all.first?.range.start.column, 39)
    }

    // MARK: - ER-16: Parameter entity reference is not expanded, warning emitted
    func test_ER16_parameterEntityNotExpanded() {
        let result = parser.parse("<!DOCTYPE root [ %params; ]><root/>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.code == XmlDiagnosticCode.parameterEntityNotSupported.rawValue ||
            $0.message.lowercased().contains("parameter entity")
        })
    }

    // MARK: - ER-17: Character references for whitespace chars
    func test_ER17_whitespaceCharReferences() {
        let resultTab = parser.parse("<root>&#9;</root>")
        let resultLF = parser.parse("<root>&#10;</root>")
        let resultCR = parser.parse("<root>&#13;</root>")
        XCTAssertFalse(resultTab.hasErrors)
        XCTAssertFalse(resultLF.hasErrors)
        XCTAssertFalse(resultCR.hasErrors)
        XCTAssertEqual(extractTextContent(resultTab), "\t")
        XCTAssertEqual(extractTextContent(resultLF), "\n")
        XCTAssertEqual(extractTextContent(resultCR), "\r")
    }

    // MARK: - ER-18: Character reference to invalid XML character produces error
    func test_ER18_invalidXmlCharReferenceProducesError() {
        let result = parser.parse("<root>&#1;</root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.invalidCharacterReference.rawValue ||
                $0.code == XmlDiagnosticCode.invalidXmlCharacter.rawValue ||
                $0.message.lowercased().contains("invalid")
            )
        })
    }

    // MARK: - ER-19: XmlValue text contains fully resolved text
    func test_ER19_xmlValueTextIsResolved() {
        let result = parser.parse("<root>Hello &amp; World</root>")
        XCTAssertFalse(result.hasErrors)
        let text = extractTextContent(result)
        XCTAssertEqual(text, "Hello & World")
    }

    // MARK: - ER-20: AST preserves entity reference nodes
    func test_ER20_astPreservesEntityNodes() {
        let result = parser.parse("<root>&amp;</root>")
        XCTAssertFalse(result.hasErrors)
        XCTAssertNotNil(result.ast)
        // Check that entity reference tokens exist
        let entityTokens = result.tokens.filter { $0.kind == .entityReference }
        XCTAssertFalse(entityTokens.isEmpty)
    }

    // MARK: - ER-21: External entity produces warning
    func test_ER21_externalEntityWarning() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY external SYSTEM \"ext.xml\"> ]><root>&external;</root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.code == XmlDiagnosticCode.externalEntityNotSupported.rawValue ||
            $0.message.lowercased().contains("external entity")
        })
    }

    func test_ER21_externalEntityInAttributeValue() {
        let result = parser.parse("<!DOCTYPE r [<!ENTITY e SYSTEM \"e.xml\">]><r x=\"&e;\"/>")
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else { XCTFail("Expected element"); return }
        XCTAssertEqual(attrs[0].value, "&e;")
        XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.externalEntityNotSupported.rawValue])
    }

    // MARK: - ER-22: Recursive entity reference produces error
    func test_ER22_recursiveEntityProducesError() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY loop \"&loop;\"> ]><root>&loop;</root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.recursiveEntityReference.rawValue ||
                $0.message.lowercased().contains("recursive")
            )
        })
    }

    // MARK: - ER-22: A chain of entities may have any length, the text they add is limited
    func test_ER22_deeplyNestedEntities() {
        let levels = 5_000
        let declarations = (1...levels).map { "<!ENTITY e\($0) \"&e\($0 - 1);\">" }.joined()
        let source = "<!DOCTYPE a [<!ENTITY e0 \"x\">\(declarations)]><a>&e\(levels);</a>"
        let result = onSmallStack { XmlParser().parse(source) }
        XCTAssertTrue(result.diagnostics.isEmpty)
        XCTAssertEqual(extractTextContent(result), "x")
    }

    func test_ER22_entityBomb() {
        let declarations = (1...40).map { "<!ENTITY e\($0) \"&e\($0 - 1);&e\($0 - 1);\">" }.joined()
        let result = parser.parse("<!DOCTYPE r [<!ENTITY e0 \"lol\">\(declarations)]><r>&e2; &e40; &e2;</r>")
        XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.entityTextLimitExceeded.rawValue])
        XCTAssertEqual(extractTextContent(result), "lollollollol &e40; &e2;")
    }

    func test_ER22_everyUseCounts() {
        let megabyte = String(repeating: "x", count: 1_000_000)
        let uses = String(repeating: "&m;", count: 12)
        let result = parser.parse("<!DOCTYPE r [<!ENTITY m \"\(megabyte)\">]><r>\(uses)</r>")
        XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.entityTextLimitExceeded.rawValue])
        XCTAssertEqual(extractTextContent(result)?.utf8.count, 10_000_000 + 2 * 3)
    }

    func test_ER22_limitGrowsWithTheDocument() {
        // 1.5 MB of document may get 15 MB from its entities; these 300,000 short uses add 10.8 MB
        let value = String(repeating: "x", count: 36)
        let uses = String(repeating: "&e;..", count: 300_000)
        let result = parser.parse("<!DOCTYPE r [<!ENTITY e \"\(value)\">]><r>\(uses)</r>")
        XCTAssertTrue(result.diagnostics.isEmpty)
        XCTAssertEqual(extractTextContent(result)?.utf8.count, 300_000 * (36 + 2))
    }

    func test_ER22_limitIsTenTimesTheDocument() {
        // 1,200,082 bytes of document may get 12,000,820 bytes: twelve uses of 1 MB, not the thirteenth
        let megabyte = String(repeating: "x", count: 1_000_000)
        let padding = String(repeating: "p", count: 200_000)
        let uses = String(repeating: "&m;", count: 13)
        let result = parser.parse("<!DOCTYPE r [<!ENTITY m \"\(megabyte)\">]><!--\(padding)--><r>\(uses)</r>")
        XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.entityTextLimitExceeded.rawValue])
        XCTAssertEqual(extractTextContent(result)?.utf8.count, 12_000_000 + 3)
    }
}
