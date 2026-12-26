import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfParserTests: XCTestCase {

    private let parser = RtfParser()

    // MARK: - API Surface

    func test_parseReturnsResult() {
        let result = parser.parse("{\\rtf1}")
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.tokens.isEmpty)
    }

    func test_tokenizeReturnsTokens() {
        let tokens = parser.tokenize("{\\rtf1}")
        XCTAssertFalse(tokens.isEmpty)
        XCTAssertTrue(tokens.last!.isEOF)
    }

    func test_emptyInputProducesEmptyDocument() {
        let result = parser.parse("")
        XCTAssertNotNil(result.value)
        XCTAssertTrue(result.value!.body.isEmpty)
    }

    // MARK: - Basic Document

    func test_minimalRtfDocument() {
        let result = parser.parse("{\\rtf1}")
        assertNoErrors(result.diagnostics)
        XCTAssertNotNil(result.value)
    }

    func test_plainTextDocument() {
        let result = parser.parse("{\\rtf1 Hello World}")
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertEqual(doc.body.count, 1)
        if case .paragraph(let para) = doc.body[0] {
            XCTAssertEqual(para.runs.count, 1)
            XCTAssertEqual(para.runs[0].text, "Hello World")
        } else {
            XCTFail("Expected paragraph block")
        }
    }

    func test_parBreaksCreateParagraphs() {
        let result = parser.parse("{\\rtf1 Hello\\par World}")
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertEqual(doc.body.count, 2)
        if case .paragraph(let p1) = doc.body[0] {
            XCTAssertEqual(p1.runs[0].text, "Hello")
        } else {
            XCTFail("Expected first paragraph")
        }
        if case .paragraph(let p2) = doc.body[1] {
            XCTAssertEqual(p2.runs[0].text, "World")
        } else {
            XCTFail("Expected second paragraph")
        }
    }

    // MARK: - Group State

    func test_groupPreservesFormattingState() {
        let result = parser.parse("{\\rtf1 Normal{\\b Bold}Normal}")
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        if case .paragraph(let para) = doc.body[0] {
            XCTAssertGreaterThanOrEqual(para.runs.count, 3)
            XCTAssertFalse(para.runs[0].format.bold)
            XCTAssertTrue(para.runs[1].format.bold)
            XCTAssertFalse(para.runs[2].format.bold)
        } else {
            XCTFail("Expected paragraph")
        }
    }

    // MARK: - Error Recovery

    func test_unmatchedClosingBrace() {
        let result = parser.parse("{\\rtf1 Hello}}")
        XCTAssertTrue(result.diagnostics.hasErrors)
        assertDiagnostic(result.diagnostics, severity: .error, code: RtfDiagnosticCode.unmatchedClosingBrace.rawValue, messageContaining: "nmatched")
        XCTAssertNotNil(result.value)
    }

    func test_unclosedGroup() {
        let result = parser.parse("{\\rtf1 Hello{")
        XCTAssertTrue(result.diagnostics.hasErrors)
        assertDiagnostic(result.diagnostics, severity: .error, code: RtfDiagnosticCode.unclosedGroup.rawValue, messageContaining: "nclosed")
        XCTAssertNotNil(result.value)
    }

    func test_maxDepthExceeded() {
        var source = "{\\rtf1"
        for _ in 0..<513 { source += "{" }
        for _ in 0..<513 { source += "}" }
        source += "}"
        let result = parser.parse(source)
        assertDiagnostic(result.diagnostics, severity: .error, code: RtfDiagnosticCode.maxDepthExceeded.rawValue, messageContaining: "depth")
    }

    // MARK: - AST Structure

    func test_astDocumentNode() {
        let result = parser.parse("{\\rtf1 Hello}")
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast!.kind, .document)
        XCTAssertFalse(result.ast!.children.isEmpty)
    }

    /// A node for each token of the body, also for the text for old readers behind `\u233`. Tables and headers have only one.
    func test_astNodesOfTheBody() {
        let source = "{\\rtf1 a\\'e9\\b\\|\\bin0 {\\info{\\title T}}{\\header h\\i }\\u233\\'e9\\bullet}"
        let nodes = parser.parse(source).ast?.children ?? []
        XCTAssertEqual(nodes.map(\.kind), [
            .controlWord("rtf", 1), .text, .hexByte, .controlWord("b", nil), .controlSymbol("|"), .binaryData, .controlWord("info", nil), .controlWord("header", nil),
            .controlWord("u", 233), .hexByte, .controlWord("bullet", nil),
        ])
        XCTAssertEqual(nodes.map { String($0.range.substring(from: source)) }, [
            "\\rtf1 ", "a", "\\'e9", "\\b", "\\|", "\\bin0 ", "\\info", "\\header ", "\\u233", "\\'e9", "\\bullet",
        ])
    }

    // MARK: - Task 9: Font Table Parsing

    func test_fontTableParsing() {
        let source = "{\\rtf1{\\fonttbl{\\f0\\froman Times New Roman;}{\\f1\\fswiss Helvetica;}}Hello}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertEqual(doc.fontTable.entries.count, 2)
        XCTAssertEqual(doc.fontTable.entries[0].index, 0)
        XCTAssertEqual(doc.fontTable.entries[0].name, "Times New Roman")
        XCTAssertEqual(doc.fontTable.entries[0].family, "roman")
        XCTAssertEqual(doc.fontTable.entries[1].index, 1)
        XCTAssertEqual(doc.fontTable.entries[1].name, "Helvetica")
        XCTAssertEqual(doc.fontTable.entries[1].family, "swiss")
    }

    func test_fontResolutionOnTextRuns() {
        let source = "{\\rtf1{\\fonttbl{\\f0 Arial;}{\\f1 Courier;}}\\f0 Hello\\f1 World}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        if case .paragraph(let para) = doc.body[0] {
            XCTAssertGreaterThanOrEqual(para.runs.count, 2)
            XCTAssertEqual(para.runs[0].format.fontName, "Arial")
            XCTAssertEqual(para.runs[0].formatIndices.fontIndex, 0)
            XCTAssertEqual(para.runs[1].format.fontName, "Courier")
            XCTAssertEqual(para.runs[1].formatIndices.fontIndex, 1)
        } else {
            XCTFail("Expected paragraph block")
        }
    }

    func test_colorTableParsing() {
        let source = "{\\rtf1{\\colortbl;\\red255\\green0\\blue0;\\red0\\green255\\blue0;}Hello}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertEqual(doc.colorTable.colors.count, 3)
        XCTAssertNil(doc.colorTable.colors[0]) // auto color
        XCTAssertEqual(doc.colorTable.colors[1], RtfColor(red: 255, green: 0, blue: 0))
        XCTAssertEqual(doc.colorTable.colors[2], RtfColor(red: 0, green: 255, blue: 0))
    }

    func test_colorResolutionOnTextRuns() {
        let source = "{\\rtf1{\\colortbl;\\red255\\green0\\blue0;}\\cf1 Red}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        if case .paragraph(let para) = doc.body[0] {
            XCTAssertEqual(para.runs[0].format.foregroundColor, RtfColor(red: 255, green: 0, blue: 0))
            XCTAssertEqual(para.runs[0].formatIndices.foregroundColorIndex, 1)
        } else {
            XCTFail("Expected paragraph block")
        }
    }

    func test_defaultFont() {
        let source = "{\\rtf1\\deff0{\\fonttbl{\\f0 Arial;}}Hello}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertEqual(doc.defaultFontIndex, 0)
    }

    func test_metadataParsing() {
        let source = "{\\rtf1{\\info{\\title My Document}{\\author Jane Doe}}Hello}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertNotNil(doc.metadata)
        XCTAssertEqual(doc.metadata?.title, "My Document")
        XCTAssertEqual(doc.metadata?.author, "Jane Doe")
    }

    // MARK: - Task 10: Embedded Content, Headers, Footers

    func test_pictureExtraction() {
        let source = "{\\rtf1{\\pict\\pngblip\\picw100\\pich200 89504e470d0a}}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        // The picture should be in a paragraph's embedded content
        var foundPicture = false
        for block in doc.body {
            if case .paragraph(let para) = block {
                for embedded in para.embeddedContent {
                    if embedded.kind == .picture {
                        XCTAssertEqual(embedded.pictureType, .png)
                        XCTAssertEqual(embedded.width, 100)
                        XCTAssertEqual(embedded.height, 200)
                        XCTAssertEqual(embedded.hexPayload, "89504e470d0a")
                        foundPicture = true
                    }
                }
            }
        }
        XCTAssertTrue(foundPicture, "Expected to find an embedded picture")
    }

    func test_jpegPicture() {
        let source = "{\\rtf1{\\pict\\jpegblip\\picw50\\pich75 ffd8ffe0}}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        var foundJpeg = false
        for block in doc.body {
            if case .paragraph(let para) = block {
                for embedded in para.embeddedContent {
                    if embedded.kind == .picture && embedded.pictureType == .jpeg {
                        foundJpeg = true
                        XCTAssertEqual(embedded.width, 50)
                        XCTAssertEqual(embedded.height, 75)
                    }
                }
            }
        }
        XCTAssertTrue(foundJpeg, "Expected JPEG picture")
    }

    func test_headerParsing() {
        let source = "{\\rtf1{\\header Page Header}Body text}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertEqual(doc.headers.count, 1)
        XCTAssertEqual(doc.headers[0].kind, .header)
        XCTAssertFalse(doc.headers[0].paragraphs.isEmpty)
        let headerText = doc.headers[0].paragraphs.flatMap(\.runs).map(\.text).joined()
        XCTAssertEqual(headerText, "Page Header")
    }

    func test_footerParsing() {
        let source = "{\\rtf1{\\footer Page Footer}Body text}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        XCTAssertEqual(doc.footers.count, 1)
        XCTAssertEqual(doc.footers[0].kind, .footer)
        XCTAssertFalse(doc.footers[0].paragraphs.isEmpty)
        let footerText = doc.footers[0].paragraphs.flatMap(\.runs).map(\.text).joined()
        XCTAssertEqual(footerText, "Page Footer")
    }

    // MARK: - Task 11: Table Structure

    func test_simpleTable() {
        let source = "{\\rtf1\\trowd\\cellx3000\\cellx6000 Cell1\\cell Cell2\\cell\\row}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        var foundTable = false
        for block in doc.body {
            if case .table(let table) = block {
                foundTable = true
                XCTAssertEqual(table.rows.count, 1)
                XCTAssertEqual(table.rows[0].cells.count, 2)
                let cell1Text = table.rows[0].cells[0].paragraphs.flatMap(\.runs).map(\.text).joined()
                let cell2Text = table.rows[0].cells[1].paragraphs.flatMap(\.runs).map(\.text).joined()
                XCTAssertTrue(cell1Text.contains("Cell1"), "Cell1 text: '\(cell1Text)'")
                XCTAssertTrue(cell2Text.contains("Cell2"), "Cell2 text: '\(cell2Text)'")
                // Check cell widths (cellx values are cumulative twips: 3000-0=3000, 6000-3000=3000)
                // Converted to points by dividing by 20: 3000/20 = 150pt
                XCTAssertEqual(table.rows[0].cells[0].width, 150)
                XCTAssertEqual(table.rows[0].cells[1].width, 150)
            }
        }
        XCTAssertTrue(foundTable, "Expected a table block")
    }

    func test_multiRowTable() {
        let source = "{\\rtf1\\trowd\\cellx5000 R1C1\\cell\\row\\trowd\\cellx5000 R2C1\\cell\\row}"
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        var foundTable = false
        for block in doc.body {
            if case .table(let table) = block {
                foundTable = true
                XCTAssertEqual(table.rows.count, 2)
                let r1text = table.rows[0].cells.flatMap(\.paragraphs).flatMap(\.runs).map(\.text).joined()
                let r2text = table.rows[1].cells.flatMap(\.paragraphs).flatMap(\.runs).map(\.text).joined()
                XCTAssertTrue(r1text.contains("R1C1"), "Row 1 text: '\(r1text)'")
                XCTAssertTrue(r2text.contains("R2C1"), "Row 2 text: '\(r2text)'")
            }
        }
        XCTAssertTrue(foundTable, "Expected a table block")
    }

    // MARK: - Unknown Control Word Diagnostics

    func test_knownControlWordNoDiagnostic() {
        let result = parser.parse("{\\rtf1\\b Hello}")
        let unknowns = result.diagnostics.filter { $0.code == RtfDiagnosticCode.unknownControlWord.rawValue }
        XCTAssertTrue(unknowns.isEmpty, "Known control word \\b should not produce unknownControlWord diagnostic")
    }

    func test_unknownControlWordEmitsDiagnostic() {
        let result = parser.parse("{\\rtf1\\zzfake Hello}")
        assertDiagnostic(result.diagnostics, severity: .warning, code: RtfDiagnosticCode.unknownControlWord.rawValue, messageContaining: "zzfake")
    }

    func test_multipleUnknownControlWords() {
        let result = parser.parse("{\\rtf1\\fakea Hello\\fakeb World}")
        let unknowns = result.diagnostics.filter { $0.code == RtfDiagnosticCode.unknownControlWord.rawValue }
        XCTAssertEqual(unknowns.count, 2)
    }

    func test_knownControlWordWithParamNoDiagnostic() {
        let result = parser.parse("{\\rtf1\\fs24 Hello}")
        let unknowns = result.diagnostics.filter { $0.code == RtfDiagnosticCode.unknownControlWord.rawValue }
        XCTAssertTrue(unknowns.isEmpty)
    }

    // MARK: - Unresolved Index Diagnostics

    func test_unresolvedFontIndexEmitsDiagnostic() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f99 Hello}")
        assertDiagnostic(result.diagnostics, severity: .warning, code: RtfDiagnosticCode.unresolvedFontIndex.rawValue, messageContaining: "99")
    }

    func test_validFontIndexNoDiagnostic() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f0 Hello}")
        let unresolved = result.diagnostics.filter { $0.code == RtfDiagnosticCode.unresolvedFontIndex.rawValue }
        XCTAssertTrue(unresolved.isEmpty)
    }

    func test_unresolvedForegroundColorIndexEmitsDiagnostic() {
        let result = parser.parse("{\\rtf1{\\colortbl;\\red255\\green0\\blue0;}\\cf99 Hello}")
        assertDiagnostic(result.diagnostics, severity: .warning, code: RtfDiagnosticCode.unresolvedColorIndex.rawValue, messageContaining: "99")
    }

    func test_unresolvedBackgroundColorIndexEmitsDiagnostic() {
        let result = parser.parse("{\\rtf1{\\colortbl;\\red0\\green0\\blue0;}\\cb99 Hello}")
        assertDiagnostic(result.diagnostics, severity: .warning, code: RtfDiagnosticCode.unresolvedColorIndex.rawValue, messageContaining: "99")
    }

    func test_validColorIndexNoDiagnostic() {
        let result = parser.parse("{\\rtf1{\\colortbl;\\red255\\green0\\blue0;}\\cf1 Hello}")
        let unresolved = result.diagnostics.filter { $0.code == RtfDiagnosticCode.unresolvedColorIndex.rawValue }
        XCTAssertTrue(unresolved.isEmpty)
    }
}
