import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfIntegrationTests: XCTestCase {

    private let parser = RtfParser()

    // MARK: - Full Document Round-Trip

    func test_fullDocumentRoundTrip() {
        let source = """
        {\\rtf1\\ansi\\deff0
        {\\fonttbl{\\f0\\froman Times New Roman;}{\\f1\\fswiss Helvetica;}}
        {\\colortbl;\\red255\\green0\\blue0;\\red0\\green0\\blue255;}
        {\\info{\\title Test Doc}{\\author Tester}}
        \\f0\\fs24 Normal text\\par
        \\b\\cf1 Bold red\\par
        \\b0\\f1\\cf2 Blue Helvetica\\par
        }
        """
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!

        // Font table
        XCTAssertEqual(doc.fontTable.entries.count, 2)
        XCTAssertEqual(doc.fontTable.entries[0].name, "Times New Roman")
        XCTAssertEqual(doc.fontTable.entries[1].name, "Helvetica")

        // Color table
        XCTAssertEqual(doc.colorTable.colors.count, 3)
        XCTAssertNil(doc.colorTable.colors[0]) // auto
        XCTAssertEqual(doc.colorTable.colors[1], RtfColor(red: 255, green: 0, blue: 0))
        XCTAssertEqual(doc.colorTable.colors[2], RtfColor(red: 0, green: 0, blue: 255))

        // Metadata
        XCTAssertEqual(doc.metadata?.title, "Test Doc")
        XCTAssertEqual(doc.metadata?.author, "Tester")

        // Default font
        XCTAssertEqual(doc.defaultFontIndex, 0)

        // Body paragraphs
        XCTAssertGreaterThanOrEqual(doc.body.count, 3)

        // First paragraph: Normal text with Times New Roman
        if case .paragraph(let p1) = doc.body[0] {
            let text = p1.runs.map(\.text).joined()
            XCTAssertTrue(text.contains("Normal text"), "Expected 'Normal text', got '\(text)'")
            XCTAssertEqual(p1.runs[0].format.fontName, "Times New Roman")
        } else {
            XCTFail("Expected paragraph at index 0")
        }

        // Second paragraph: Bold red
        if case .paragraph(let p2) = doc.body[1] {
            let text = p2.runs.map(\.text).joined()
            XCTAssertTrue(text.contains("Bold red"), "Expected 'Bold red', got '\(text)'")
            XCTAssertTrue(p2.runs.first(where: { $0.text.contains("Bold") })?.format.bold ?? false)
            XCTAssertEqual(p2.runs.first(where: { $0.text.contains("Bold") })?.format.foregroundColor,
                           RtfColor(red: 255, green: 0, blue: 0))
        } else {
            XCTFail("Expected paragraph at index 1")
        }

        // Third paragraph: Blue Helvetica
        if case .paragraph(let p3) = doc.body[2] {
            let text = p3.runs.map(\.text).joined()
            XCTAssertTrue(text.contains("Blue Helvetica"), "Expected 'Blue Helvetica', got '\(text)'")
            XCTAssertEqual(p3.runs.first(where: { $0.text.contains("Blue") })?.format.fontName, "Helvetica")
            XCTAssertEqual(p3.runs.first(where: { $0.text.contains("Blue") })?.format.foregroundColor,
                           RtfColor(red: 0, green: 0, blue: 255))
        } else {
            XCTFail("Expected paragraph at index 2")
        }
    }

    // MARK: - Formatting Toggles

    func test_boldItalicToggle() {
        let source = "{\\rtf1\\b Bold\\b0  not bold\\i  italic}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        guard case .paragraph(let para) = doc.body.first else {
            XCTFail("Expected paragraph")
            return
        }
        // Find the runs
        let boldRun = para.runs.first(where: { $0.text.contains("Bold") })
        let notBoldRun = para.runs.first(where: { $0.text.contains("not bold") })
        let italicRun = para.runs.first(where: { $0.text.contains("italic") })

        XCTAssertNotNil(boldRun)
        XCTAssertTrue(boldRun!.format.bold)
        XCTAssertFalse(boldRun!.format.italic)

        XCTAssertNotNil(notBoldRun)
        XCTAssertFalse(notBoldRun!.format.bold)

        XCTAssertNotNil(italicRun)
        XCTAssertTrue(italicRun!.format.italic)
    }

    func test_plainResetsFormatting() {
        let source = "{\\rtf1\\b\\i Bold italic\\plain  plain text}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        guard case .paragraph(let para) = doc.body.first else {
            XCTFail("Expected paragraph")
            return
        }
        let boldItalicRun = para.runs.first(where: { $0.text.contains("Bold italic") })
        let plainRun = para.runs.first(where: { $0.text.contains("plain text") })

        XCTAssertNotNil(boldItalicRun)
        XCTAssertTrue(boldItalicRun!.format.bold)
        XCTAssertTrue(boldItalicRun!.format.italic)

        XCTAssertNotNil(plainRun)
        XCTAssertFalse(plainRun!.format.bold)
        XCTAssertFalse(plainRun!.format.italic)
    }

    // MARK: - Paragraph Alignment

    func test_paragraphAlignment() {
        let source = "{\\rtf1\\qc Centered\\par}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        guard case .paragraph(let para) = doc.body.first else {
            XCTFail("Expected paragraph")
            return
        }
        XCTAssertEqual(para.format.alignment, .center)
    }

    // MARK: - Hex Bytes

    func test_hexByteInBody() {
        // \'41 is the hex byte for 'A'
        let source = "{\\rtf1 \\'41}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        guard case .paragraph(let para) = doc.body.first else {
            XCTFail("Expected paragraph")
            return
        }
        let allText = para.runs.map(\.text).joined()
        XCTAssertTrue(allText.contains("A"), "Expected 'A', got '\(allText)'")
    }

    // MARK: - Escaped Braces

    func test_escapedBraces() {
        let source = "{\\rtf1 \\{ and \\}}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        guard case .paragraph(let para) = doc.body.first else {
            XCTFail("Expected paragraph")
            return
        }
        let allText = para.runs.map(\.text).joined()
        XCTAssertTrue(allText.contains("{"), "Expected '{' in '\(allText)'")
        XCTAssertTrue(allText.contains("}"), "Expected '}' in '\(allText)'")
    }

    // MARK: - Error Recovery

    func test_recoverFromMalformedDocument() {
        // Missing closing brace — should still produce a document
        let source = "{\\rtf1 Hello World"
        let result = parser.parse(source)
        XCTAssertNotNil(result.value)
        // Should have unclosed group errors
        XCTAssertTrue(result.diagnostics.hasErrors)
        // But should still have parsed the text
        let doc = result.value!
        let allText = doc.body.flatMap { block -> [String] in
            if case .paragraph(let para) = block {
                return para.runs.map(\.text)
            }
            return []
        }.joined()
        XCTAssertTrue(allText.contains("Hello World"), "Got: '\(allText)'")
    }

    // MARK: - Empty Document

    func test_emptyDocumentStillValid() {
        let source = "{\\rtf1}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertTrue(doc.body.isEmpty)
        XCTAssertTrue(doc.fontTable.entries.isEmpty)
        XCTAssertTrue(doc.colorTable.colors.isEmpty)
        XCTAssertNil(doc.metadata)
    }

    // MARK: - Tokenize Independent of Parse

    func test_tokenizeIndependentOfParse() {
        let source = "{\\rtf1\\b Hello}"
        let tokens = parser.tokenize(source)
        XCTAssertFalse(tokens.isEmpty)
        // Tokenize should not affect parse
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        XCTAssertNotNil(result.value)
        // Tokens from tokenize and parse should be the same
        XCTAssertEqual(tokens.count, result.tokens.count)
        for i in 0..<tokens.count {
            XCTAssertEqual(tokens[i].kind, result.tokens[i].kind)
        }
    }

    // MARK: - Page Break

    func test_pageBreak() {
        let source = "{\\rtf1 Before\\page After}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        // Should have: paragraph("Before"), pageBreak, paragraph("After")
        XCTAssertGreaterThanOrEqual(doc.body.count, 3)
        var foundPageBreak = false
        for block in doc.body {
            if case .pageBreak = block {
                foundPageBreak = true
            }
        }
        XCTAssertTrue(foundPageBreak, "Expected a page break block")
    }

    // MARK: - Parser Statelessness

    func test_parserIsStateless() {
        // Parsing one document should not affect parsing another
        let source1 = "{\\rtf1\\b Bold}"
        let source2 = "{\\rtf1 Plain}"

        let result1 = parser.parse(source1)
        let result2 = parser.parse(source2)

        assertNoErrors(result1.diagnostics)
        assertNoErrors(result2.diagnostics)

        if case .paragraph(let para1) = result1.value!.body.first {
            XCTAssertTrue(para1.runs.first!.format.bold)
        }

        if case .paragraph(let para2) = result2.value!.body.first {
            XCTAssertFalse(para2.runs.first!.format.bold)
        }
    }

    // MARK: - Parser Sendable

    func test_parserIsSendable() {
        // RtfParser conforms to Sendable — verify it compiles in a concurrent context
        let p: any Sendable = parser
        XCTAssertNotNil(p)

        // Also verify it works from a different dispatch queue
        let expectation = XCTestExpectation(description: "Parse on background queue")
        let localParser = parser
        DispatchQueue.global().async {
            let result = localParser.parse("{\\rtf1 Test}")
            XCTAssertNotNil(result.value)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5.0)
    }

    // MARK: - Files

    func test_parseFileThrowsReadFailedForFolder() {
        let folder = FileManager.default.temporaryDirectory
        XCTAssertThrowsError(try parser.parseFile(at: folder)) { error in
            XCTAssertEqual(error as? SourceFileError, .readFailed(folder))
        }
    }
}
