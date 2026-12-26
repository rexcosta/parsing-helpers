import XCTest
import XmlParser
import ParserCore
import ParserTestUtilities

// MARK: - PE-01 through PE-22: Parser Edge Cases

final class XmlEdgeCaseACTests: XCTestCase {

    private let parser = XmlParser()

    private func extractRoot(_ result: XmlParseResult) -> XmlValue? {
        guard case let .document(_, _, _, root, _) = result.value else { return nil }
        return root
    }

    private func extractChildren(_ result: XmlParseResult) -> [XmlValue] {
        guard case let .element(_, _, _, _, children) = extractRoot(result) else { return [] }
        return children
    }

    // MARK: - PE-01: Empty input produces nil value with error diagnostic
    func test_PE01_emptyInput() {
        let result = parser.parse("")
        XCTAssertNil(result.value)
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.message.lowercased().contains("empty") ||
                $0.message.lowercased().contains("end of input") ||
                $0.code == XmlDiagnosticCode.emptyDocument.rawValue
            )
        })
    }

    // MARK: - PE-02: Whitespace-only input produces nil/error
    func test_PE02_whitespaceOnlyInput() {
        let result = parser.parse("   \n\t  ")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.message.lowercased().contains("empty") ||
                $0.message.lowercased().contains("root") ||
                $0.code == XmlDiagnosticCode.emptyDocument.rawValue
            )
        })
    }

    // MARK: - PE-03: Deeply nested elements (200 levels) parse successfully
    func test_PE03_deepNesting200() {
        let depth = 200
        let open = (0..<depth).map { "<e\($0)>" }.joined()
        let close = (0..<depth).reversed().map { "</e\($0)>" }.joined()
        let result = parser.parse(open + close)
        XCTAssertFalse(result.hasErrors)
        XCTAssertNotNil(extractRoot(result))
    }

    // MARK: - PE-04: Excessive nesting (1000+ levels) triggers depth limit error
    func test_PE04_excessiveNesting() {
        let depth = 1000
        let open = (0..<depth).map { "<e\($0)>" }.joined()
        let close = (0..<depth).reversed().map { "</e\($0)>" }.joined()
        let result = parser.parse(open + close)
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.depthLimitExceeded.rawValue ||
                $0.message.lowercased().contains("depth") ||
                $0.message.lowercased().contains("nesting")
            )
        })
    }

    // MARK: - PE-05: Element with 100 attributes parses all
    func test_PE05_manyAttributes() {
        let attrs = (0..<100).map { "a\($0)=\"v\($0)\"" }.joined(separator: " ")
        let result = parser.parse("<root \(attrs)/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attributes, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attributes.count, 100)
    }

    // MARK: - PE-06: Unicode element names (CJK, accented)
    func test_PE06_unicodeElementNames() {
        let result = parser.parse("<donn\u{00E9}es/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, localName, _, _, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(localName, "donn\u{00E9}es")
    }

    // MARK: - PE-07: Unicode attribute values and text content
    func test_PE07_unicodeContent() {
        let result = parser.parse("<root attr=\"\u{4E16}\u{754C}\">Hello \u{1F600} caf\u{00E9}</root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "\u{4E16}\u{754C}")
        guard case let .text(text) = children[0] else {
            XCTFail("Expected text"); return
        }
        XCTAssertTrue(text.contains("\u{1F600}"))
        XCTAssertTrue(text.contains("caf\u{00E9}"))
    }

    // MARK: - PE-08: Multiple namespace declarations on single element
    func test_PE08_multipleNamespaceDeclarations() {
        let result = parser.parse("<root xmlns:a=\"uri1\" xmlns:b=\"uri2\"><a:x/><b:y/></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 2)
        guard case let .element(_, localName1, ns1, _, _) = children[0] else {
            XCTFail("Expected first child element"); return
        }
        guard case let .element(_, localName2, ns2, _, _) = children[1] else {
            XCTFail("Expected second child element"); return
        }
        XCTAssertEqual(localName1, "x")
        XCTAssertEqual(ns1, "uri1")
        XCTAssertEqual(localName2, "y")
        XCTAssertEqual(ns2, "uri2")
    }

    // MARK: - PE-09: Self-closing <x/> has AST range of exactly 4 characters
    func test_PE09_selfClosingRange() {
        let input = "<x/>"
        let result = parser.parse(input)
        XCTAssertFalse(result.hasErrors)
        XCTAssertNotNil(result.ast)
        // The root element AST node should span 4 characters
        // Check via the AST range
        if let ast = result.ast {
            // The document AST wraps the element. Find the element AST child.
            let elementASTs = ast.children.filter {
                if case .element = $0.kind { return true } else { return false }
            }
            if let elemAST = elementASTs.first {
                let length = elemAST.range.end.offset - elemAST.range.start.offset
                XCTAssertEqual(length, 4)
            }
        }
    }

    // MARK: - PE-10: Whitespace positions track correctly
    func test_PE10_whitespacePositions() {
        let input = "<root   attr = \"val\"  >"
        let result = parser.parse(input + "</root>")
        // Just verify that it parses and the attr value is correct
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "val")
        // Also verify whitespace tokens exist
        let wsTokens = result.tokens.filter { $0.kind == .whitespace }
        XCTAssertFalse(wsTokens.isEmpty)
    }

    // MARK: - PE-11: XML declaration + root element
    func test_PE11_xmlDeclAndRoot() {
        let result = parser.parse("<?xml version=\"1.0\"?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(xmlDecl, _, _, root, _) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertNotNil(xmlDecl)
        XCTAssertEqual(xmlDecl?.version, "1.0")
        XCTAssertNotNil(root)
    }

    // MARK: - PE-12: Comments and PIs before root element in prolog
    func test_PE12_prologContent() {
        let result = parser.parse("<!-- comment --><?pi?><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, prolog, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        let hasComment = prolog.contains {
            if case .comment = $0 { return true } else { return false }
        }
        let hasPI = prolog.contains {
            if case .processingInstruction = $0 { return true } else { return false }
        }
        XCTAssertTrue(hasComment)
        XCTAssertTrue(hasPI)
    }

    // MARK: - PE-13: Comments and PIs after root element in epilog
    func test_PE13_epilogContent() {
        let result = parser.parse("<root/><!-- comment --><?pi?>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, _, _, epilog) = result.value else {
            XCTFail("Expected document"); return
        }
        let hasComment = epilog.contains {
            if case .comment = $0 { return true } else { return false }
        }
        let hasPI = epilog.contains {
            if case .processingInstruction = $0 { return true } else { return false }
        }
        XCTAssertTrue(hasComment)
        XCTAssertTrue(hasPI)
    }

    // MARK: - PE-14: Empty attribute value
    func test_PE14_emptyAttributeValue() {
        let result = parser.parse("<elem attr=\"\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "")
    }

    // MARK: - PE-15: XmlParseResult.tokens is populated
    func test_PE15_tokensPopulated() {
        let result = parser.parse("<root/>")
        XCTAssertFalse(result.tokens.isEmpty)
    }

    // MARK: - PE-16: Large document (10,000+ nodes) parses without issue
    func test_PE16_largeDocument() {
        let children = (0..<10000).map { "<item\($0)/>" }.joined()
        let input = "<root>\(children)</root>"
        let result = parser.parse(input)
        XCTAssertFalse(result.hasErrors)
        let kids = extractChildren(result)
        XCTAssertEqual(kids.count, 10000)
    }

    func test_PE16_manyElementsWithContent() {
        let input = "<root>" + String(repeating: "<item>text</item>", count: 20_000) + "</root>"
        let count = onSmallStack { () -> Int in
            guard case let .document(_, _, _, .element(_, _, _, _, children)?, _)? = XmlParser().parse(input).value
            else { return 0 }
            return children.count
        }
        XCTAssertEqual(count, 20_000)
    }

    // MARK: - PE-17: Very long element name is accepted
    func test_PE17_veryLongElementName() {
        let longName = String(repeating: "a", count: 5000)
        let result = parser.parse("<\(longName)/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, localName, _, _, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(localName, longName)
    }

    // MARK: - PE-18: All five built-in entities in text and attributes
    func test_PE18_allBuiltInEntities() {
        let result = parser.parse("<root attr=\"&amp;&lt;&gt;&apos;&quot;\">&amp;&lt;&gt;&apos;&quot;</root>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, _, attrs, children) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(attrs[0].value, "&<>'\"")
        let text = children.compactMap { child -> String? in
            if case let .text(t) = child { return t }
            return nil
        }.joined()
        XCTAssertEqual(text, "&<>'\"")
    }

    // MARK: - PE-19: Whitespace between child elements is preserved as text nodes
    func test_PE19_whitespacePreserved() {
        let result = parser.parse("<root>\n  <a/>\n  <b/>\n</root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        // Should have text nodes for whitespace between elements
        let textNodes = children.filter {
            if case .text = $0 { return true } else { return false }
        }
        XCTAssertFalse(textNodes.isEmpty)
    }

    // MARK: - PE-20: Self-closing tag with multiple namespace attributes
    func test_PE20_selfClosingWithNamespaces() {
        let result = parser.parse("<root xmlns=\"a\" xmlns:b=\"c\"/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .element(_, _, nsURI, _, _) = extractRoot(result) else {
            XCTFail("Expected element"); return
        }
        XCTAssertEqual(nsURI, "a")
    }

    // MARK: - PE-21: Depth limit 512 OK, 513 errors
    func test_PE21_depthLimit512() {
        // 512 levels should succeed
        let open512 = (0..<512).map { "<e\($0)>" }.joined()
        let close512 = (0..<512).reversed().map { "</e\($0)>" }.joined()
        let result512 = parser.parse(open512 + close512)
        XCTAssertFalse(result512.diagnostics.contains {
            $0.code == XmlDiagnosticCode.depthLimitExceeded.rawValue
        })

        // 513 levels should produce a depth limit error
        let open513 = (0..<513).map { "<e\($0)>" }.joined()
        let close513 = (0..<513).reversed().map { "</e\($0)>" }.joined()
        let result513 = parser.parse(open513 + close513)
        XCTAssertTrue(result513.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.depthLimitExceeded.rawValue ||
                $0.message.lowercased().contains("depth")
            )
        })
    }

    // MARK: - PE-21: An element past the limit is left out as a whole, with one message
    func test_PE21_goesOnBehindTheDeepPart() {
        for inner in ["1", "<b c='/>'/><!-- </a> --><![CDATA[</a>]]><?p </a>?>&lt;<d ></d >", "<b/><c/>"] {
            let open = String(repeating: "<a>", count: 600), close = String(repeating: "</a>", count: 600)
            let text = "<r><x/>\(open)\(inner)\(close)<b/>c</r>", result = parser.parse(text)
            XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.depthLimitExceeded.rawValue], inner)
            XCTAssertEqual(result.diagnostics.all.first?.range.start.offset, "<r><x/>".count + 511 * "<a>".count, inner)
            guard case let .element(_, root, _, _, children) = extractRoot(result) else { return XCTFail("No element") }
            XCTAssertEqual([root] + children.map(name), ["r", "x", "a", "b", "c"], inner)
            XCTAssertEqual(result.ast?.range.end.offset, text.utf8.count, inner)
        }
        // Behind the root element, only the text that is really there
        let result = parser.parse(String(repeating: "<a>", count: 600) + "1" + String(repeating: "</a>", count: 600) + "main")
        XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.depthLimitExceeded.rawValue, XmlDiagnosticCode.trailingContent.rawValue])
        // Without its closing tags, the deep part goes up to the end of the text
        let open = parser.parse(String(repeating: "<a>", count: 600))
        XCTAssertEqual(open.diagnostics.all.first?.code, XmlDiagnosticCode.depthLimitExceeded.rawValue)
        XCTAssertEqual(open.diagnostics.all.dropFirst().map(\.message), Array(repeating: "Unclosed element '<a>'", count: 512))
    }

    private func name(_ value: XmlValue) -> String {
        switch value {
        case let .element(_, name, _, _, _): name
        case let .text(text): text
        default: "?"
        }
    }

    // MARK: - PE-04, PF-08: The depth of a text does not count, neither for the stack nor for the number of messages
    func test_PF08_veryDeepNesting() {
        let levels = 100_000
        let text = String(repeating: "<a>", count: levels) + String(repeating: "</a>", count: levels)
        let codes = onSmallStack { XmlParser().parse(text).diagnostics.map(\.code) }
        XCTAssertEqual(codes, [XmlDiagnosticCode.depthLimitExceeded.rawValue])
    }

    // MARK: - PE-22: ]]> in text content produces error
    func test_PE22_cdataEndInTextProducesError() {
        let result = parser.parse("<root>]]></root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.cdataEndInText.rawValue ||
                $0.message.contains("]]>")
            )
        })
    }
}
