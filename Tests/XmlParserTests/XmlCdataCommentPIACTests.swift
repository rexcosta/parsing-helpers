import XCTest
import XmlParser
import ParserCore

// MARK: - CC-01 through CC-16: CDATA, Comments, Processing Instructions

final class XmlCdataCommentPIACTests: XCTestCase {

    private let parser = XmlParser()

    private func extractRoot(_ result: XmlParseResult) -> XmlValue? {
        guard case let .document(_, _, _, root, _) = result.value else { return nil }
        return root
    }

    private func extractChildren(_ result: XmlParseResult) -> [XmlValue] {
        guard case let .element(_, _, _, _, children) = extractRoot(result) else { return [] }
        return children
    }

    // MARK: - CC-01: CDATA section preserves raw content without entity/markup interpretation
    func test_CC01_cdataSectionPreservesRawContent() {
        let result = parser.parse("<root><![CDATA[raw <content> & stuff]]></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 1)
        guard case let .cdata(value) = children[0] else {
            XCTFail("Expected .cdata child"); return
        }
        XCTAssertEqual(value, "raw <content> & stuff")
    }

    // MARK: - CC-02: Empty CDATA section
    func test_CC02_emptyCdataSection() {
        let result = parser.parse("<root><![CDATA[]]></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 1)
        guard case let .cdata(value) = children[0] else {
            XCTFail("Expected .cdata child"); return
        }
        XCTAssertEqual(value, "")
    }

    // MARK: - CC-03: CDATA containing ]] without > preserves content literally
    func test_CC03_cdataContainingDoubleBrackets() {
        let result = parser.parse("<root><![CDATA[a]]b]]></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 1)
        guard case let .cdata(value) = children[0] else {
            XCTFail("Expected .cdata child"); return
        }
        XCTAssertEqual(value, "a]]b")
    }

    // MARK: - CC-04: Adjacent CDATA sections produce two separate .cdata nodes
    func test_CC04_adjacentCdataSections() {
        let result = parser.parse("<root><![CDATA[a]]><![CDATA[b]]></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 2)
        guard case let .cdata(val1) = children[0] else {
            XCTFail("Expected first .cdata"); return
        }
        guard case let .cdata(val2) = children[1] else {
            XCTFail("Expected second .cdata"); return
        }
        XCTAssertEqual(val1, "a")
        XCTAssertEqual(val2, "b")
    }

    // MARK: - CC-05: AST range for CDATA spans from <![CDATA[ to ]]>
    func test_CC05_cdataASTRange() {
        let input = "<root><![CDATA[data]]></root>"
        let result = parser.parse(input)
        XCTAssertFalse(result.hasErrors)
        XCTAssertNotNil(result.ast)
        // The CDATA is inside the root element. Check that the AST contains it.
        // We verify by checking that a token for the CDATA section exists with proper range.
        let cdataTokens = result.tokens.filter { $0.kind == .cdataSection }
        XCTAssertEqual(cdataTokens.count, 1)
        let token = cdataTokens[0]
        let startOffset = token.range.start.offset
        let endOffset = token.range.end.offset
        // <![CDATA[data]]> is 16 chars starting at offset 6
        XCTAssertEqual(startOffset, 6)
        XCTAssertEqual(endOffset, 22)
    }

    // MARK: - CC-06: Comment parses to .comment with correct value
    func test_CC06_commentParsesCorrectly() {
        let result = parser.parse("<root><!-- text --></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 1)
        guard case let .comment(value) = children[0] else {
            XCTFail("Expected .comment child"); return
        }
        XCTAssertEqual(value, " text ")
    }

    // MARK: - CC-07: Empty comment
    func test_CC07_emptyComment() {
        let result = parser.parse("<root><!----></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 1)
        guard case let .comment(value) = children[0] else {
            XCTFail("Expected .comment child"); return
        }
        XCTAssertEqual(value, "")
    }

    // MARK: - CC-08: Comment at document level (before or after root) is in AST
    func test_CC08_commentAtDocumentLevel() {
        let result = parser.parse("<!-- before --><root/><!-- after -->")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, prolog, _, epilog) = result.value else {
            XCTFail("Expected document"); return
        }
        XCTAssertTrue(prolog.contains { if case .comment = $0 { return true } else { return false } })
        XCTAssertTrue(epilog.contains { if case .comment = $0 { return true } else { return false } })
    }

    // MARK: - CC-09: Multiple comments at document level preserved in order
    func test_CC09_multipleDocumentLevelComments() {
        let result = parser.parse("<!-- first --><!-- second --><root/>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, prolog, _, _) = result.value else {
            XCTFail("Expected document"); return
        }
        let comments = prolog.compactMap { value -> String? in
            guard case let .comment(text) = value else { return nil }
            return text
        }
        XCTAssertEqual(comments.count, 2)
        XCTAssertEqual(comments[0], " first ")
        XCTAssertEqual(comments[1], " second ")
    }

    // MARK: - CC-10: AST range for comment spans from <!-- to -->
    func test_CC10_commentASTRange() {
        let input = "<root><!-- text --></root>"
        let result = parser.parse(input)
        XCTAssertFalse(result.hasErrors)
        let commentTokens = result.tokens.filter { $0.kind == .comment }
        XCTAssertEqual(commentTokens.count, 1)
        let token = commentTokens[0]
        let startOffset = token.range.start.offset
        let endOffset = token.range.end.offset
        // <!-- text --> starts at offset 6, length 13
        XCTAssertEqual(startOffset, 6)
        XCTAssertEqual(endOffset, 19)
    }

    // MARK: - CC-11: Processing instruction with target and data
    func test_CC11_processingInstructionWithData() {
        let result = parser.parse("<root><?mypi some data here?></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 1)
        guard case let .processingInstruction(target, data) = children[0] else {
            XCTFail("Expected .processingInstruction child"); return
        }
        XCTAssertEqual(target, "mypi")
        XCTAssertEqual(data, "some data here")
    }

    // MARK: - CC-12: Processing instruction with no data
    func test_CC12_processingInstructionNoData() {
        let result = parser.parse("<root><?mypi?></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertEqual(children.count, 1)
        guard case let .processingInstruction(target, data) = children[0] else {
            XCTFail("Expected .processingInstruction child"); return
        }
        XCTAssertEqual(target, "mypi")
        XCTAssertTrue(data == nil || data == "")
    }

    // MARK: - CC-13: Processing instruction at document level
    func test_CC13_processingInstructionAtDocumentLevel() {
        let result = parser.parse("<?pi1 data1?><root/><?pi2 data2?>")
        XCTAssertFalse(result.hasErrors)
        guard case let .document(_, _, prolog, _, epilog) = result.value else {
            XCTFail("Expected document"); return
        }
        let prologPIs = prolog.compactMap { value -> String? in
            guard case let .processingInstruction(target, _) = value else { return nil }
            return target
        }
        let epilogPIs = epilog.compactMap { value -> String? in
            guard case let .processingInstruction(target, _) = value else { return nil }
            return target
        }
        XCTAssertTrue(prologPIs.contains("pi1"))
        XCTAssertTrue(epilogPIs.contains("pi2"))
    }

    // MARK: - CC-14: Reserved PI target "xml" produces error
    func test_CC14_reservedPITargetXml() {
        let result = parser.parse("<root><?XML data?></root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.code == XmlDiagnosticCode.reservedPITarget.rawValue
        })
    }

    // MARK: - CC-15: AST range for PI spans from <? to ?>
    func test_CC15_processingInstructionASTRange() {
        let input = "<root><?mypi data?></root>"
        let result = parser.parse(input)
        XCTAssertFalse(result.hasErrors)
        let piTokens = result.tokens.filter { $0.kind == .processingInstruction }
        XCTAssertEqual(piTokens.count, 1)
        let token = piTokens[0]
        let startOffset = token.range.start.offset
        let endOffset = token.range.end.offset
        // <?mypi data?> starts at offset 6, length 13
        XCTAssertEqual(startOffset, 6)
        XCTAssertEqual(endOffset, 19)
    }

    // MARK: - CC-16: Mixed content preserves CDATA, comments, PIs in document order
    func test_CC16_mixedContentPreservesOrder() {
        let result = parser.parse("<root>text<![CDATA[cdata]]><!-- comment --><?pi?><child/></root>")
        XCTAssertFalse(result.hasErrors)
        let children = extractChildren(result)
        XCTAssertGreaterThanOrEqual(children.count, 5)
        // Check ordering: text, cdata, comment, pi, element
        guard case .text = children[0] else { XCTFail("Expected text first"); return }
        guard case .cdata = children[1] else { XCTFail("Expected cdata second"); return }
        guard case .comment = children[2] else { XCTFail("Expected comment third"); return }
        guard case .processingInstruction = children[3] else { XCTFail("Expected PI fourth"); return }
        guard case .element = children[4] else { XCTFail("Expected element fifth"); return }
    }
}
