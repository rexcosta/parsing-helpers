import XCTest
import RtfParser
import ParserCore

final class RtfParserSmokeTests: XCTestCase {
    func test_moduleImports() {
        XCTAssertTrue(true)
    }

    func test_defaultCharacterFormat() {
        let fmt = RtfCharacterFormat.default
        XCTAssertFalse(fmt.bold)
        XCTAssertFalse(fmt.italic)
        XCTAssertEqual(fmt.underline, .none)
        XCTAssertFalse(fmt.strikethrough)
        XCTAssertEqual(fmt.fontSize, 24.0)
        XCTAssertNil(fmt.fontName)
        XCTAssertNil(fmt.foregroundColor)
        XCTAssertNil(fmt.backgroundColor)
    }

    func test_defaultParagraphFormat() {
        let fmt = RtfParagraphFormat.default
        XCTAssertEqual(fmt.alignment, .left)
        XCTAssertEqual(fmt.firstLineIndent, 0)
        XCTAssertEqual(fmt.leftIndent, 0)
        XCTAssertEqual(fmt.rightIndent, 0)
    }

    func test_colorEquality() {
        let a = RtfColor(red: 255, green: 0, blue: 0)
        let b = RtfColor(red: 255, green: 0, blue: 0)
        XCTAssertEqual(a, b)
    }

    func test_emptyDocument() {
        let doc = RtfDocument(
            fontTable: RtfFontTable(entries: []),
            colorTable: RtfColorTable(colors: []),
            stylesheet: RtfStylesheet(styles: []),
            body: []
        )
        XCTAssertNil(doc.metadata)
        XCTAssertTrue(doc.body.isEmpty)
        XCTAssertTrue(doc.fontTable.entries.isEmpty)
    }

    func test_textRunConstruction() {
        let run = RtfTextRun(text: "Hello", format: .default, formatIndices: .default)
        XCTAssertEqual(run.text, "Hello")
        XCTAssertFalse(run.format.bold)
    }

    func test_astNodeConstruction() {
        let range = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        let node = RtfASTNode(kind: .document, range: range, children: [])
        XCTAssertEqual(node.kind, .document)
        XCTAssertTrue(node.children.isEmpty)
    }

    func test_parseResultConstruction() {
        let result = RtfParseResult(value: nil, ast: nil, tokens: [], diagnostics: DiagnosticCollection())
        XCTAssertNil(result.value)
        XCTAssertNil(result.ast)
        XCTAssertTrue(result.tokens.isEmpty)
        XCTAssertFalse(result.diagnostics.hasErrors)
    }
}
