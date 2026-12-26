import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfHeaderFooterACTests: XCTestCase {
    private let parser = RtfParser()

    private func headerText(_ headers: [RtfHeaderFooter], kind: RtfHeaderFooterKind) -> String? {
        headers.first { $0.kind == kind }?.paragraphs.flatMap(\.runs).map(\.text).joined()
    }

    private func footerText(_ footers: [RtfHeaderFooter], kind: RtfHeaderFooterKind) -> String? {
        footers.first { $0.kind == kind }?.paragraphs.flatMap(\.runs).map(\.text).joined()
    }

    func test_headerFirst() {
        let result = parser.parse("{\\rtf1{\\headerf First Page Header}Body}")
        assertNoErrors(result.diagnostics)
        XCTAssertEqual(headerText(result.value!.headers, kind: .headerFirst), "First Page Header")
    }

    func test_headerLeft() {
        let result = parser.parse("{\\rtf1{\\headerl Left Header}Body}")
        assertNoErrors(result.diagnostics)
        XCTAssertEqual(headerText(result.value!.headers, kind: .headerLeft), "Left Header")
    }

    func test_headerRight() {
        let result = parser.parse("{\\rtf1{\\headerr Right Header}Body}")
        assertNoErrors(result.diagnostics)
        XCTAssertEqual(headerText(result.value!.headers, kind: .headerRight), "Right Header")
    }

    func test_footerFirst() {
        let result = parser.parse("{\\rtf1{\\footerf First Footer}Body}")
        assertNoErrors(result.diagnostics)
        XCTAssertEqual(footerText(result.value!.footers, kind: .footerFirst), "First Footer")
    }

    func test_footerLeft() {
        let result = parser.parse("{\\rtf1{\\footerl Left Footer}Body}")
        assertNoErrors(result.diagnostics)
        XCTAssertEqual(footerText(result.value!.footers, kind: .footerLeft), "Left Footer")
    }

    func test_footerRight() {
        let result = parser.parse("{\\rtf1{\\footerr Right Footer}Body}")
        assertNoErrors(result.diagnostics)
        XCTAssertEqual(footerText(result.value!.footers, kind: .footerRight), "Right Footer")
    }

    func test_footnoteProducesBlock() {
        let result = parser.parse("{\\rtf1 Text{\\footnote This is a footnote}more text}")
        assertNoErrors(result.diagnostics)
        let footnotes = result.value!.body.compactMap { block -> RtfParagraph? in
            if case .footnote(let para) = block { return para }; return nil
        }
        XCTAssertEqual(footnotes.count, 1)
        let text = footnotes[0].runs.map(\.text).joined()
        XCTAssertTrue(text.contains("This is a footnote"))
    }

    // MARK: - Nested Groups

    private let fonts = "{\\fonttbl{\\f0\\fswiss Arial;}{\\f1\\froman Times;}}{\\colortbl;\\red255\\green0\\blue0;}"

    /// A header, a footer and a footnote with the same content.
    private func parseEverywhere(_ content: String, file: StaticString = #filePath, line: UInt = #line) -> (header: [RtfParagraph], footer: [RtfParagraph], footnote: RtfParagraph?) {
        let result = parser.parse("{\\rtf1" + fonts + "a{\\header \(content)}b{\\footer \(content)}c{\\footnote \(content)}d}")
        assertNoErrors(result.diagnostics, file: file, line: line)
        let document = result.value!
        var footnote: RtfParagraph?
        if case .footnote(let paragraph) = document.body.first { footnote = paragraph }
        // They do not cut the paragraph that they stand in
        guard case .paragraph(let body) = document.body.last else { XCTFail("Expected paragraph", file: file, line: line); return ([], [], nil) }
        XCTAssertEqual(body.runs.map(\.text), ["a", "b", "c", "d"], file: file, line: line)
        XCTAssertEqual(body.runs.map(\.format), Array(repeating: .default, count: 4), file: file, line: line)
        XCTAssertEqual(document.body.count, 2, file: file, line: line)
        return (document.headers.first?.paragraphs ?? [], document.footers.first?.paragraphs ?? [], footnote)
    }

    private func texts(_ paragraphs: [RtfParagraph]) -> [String] {
        paragraphs.map { $0.runs.map(\.text).joined() }
    }

    // AC-HDF-010: text in nested groups, with its format
    func test_textInNestedGroups() {
        let (header, footer, footnote) = parseEverywhere("one {\\b two {\\i three}} four")
        for paragraph in [header.first, footer.first, footnote] {
            XCTAssertEqual(paragraph?.runs.map(\.text), ["one ", "two ", "three", " four"])
            XCTAssertEqual(paragraph?.runs.map(\.format.bold), [false, true, true, false])
            XCTAssertEqual(paragraph?.runs.map(\.format.italic), [false, false, true, false])
        }
        XCTAssertEqual([header.count, footer.count], [1, 1])
    }

    // AC-HDF-010: as Word writes a header with a page number
    func test_headerWithField() {
        let content = "\\pard\\plain \\s15\\qc \\f1\\fs20 {\\lang1033 Page }{\\field{\\*\\fldinst {PAGE }}{\\fldrslt {\\lang1024 1}}}{\\lang1033 \\par }"
        let (header, footer, footnote) = parseEverywhere(content)
        XCTAssertEqual(texts(header), ["Page 1"])
        XCTAssertEqual(texts(footer), ["Page 1"])
        XCTAssertEqual(footnote.map { texts([$0]) }, ["Page 1"])
    }

    // AC-HDF-011: the same formats as in the body
    func test_formatsInHeaders() {
        let (header, footer, footnote) = parseEverywhere("\\qc\\sb240\\f1\\cf1\\ul\\fs40 x")
        for paragraph in [header.first, footer.first, footnote] {
            XCTAssertEqual(paragraph?.format.alignment, .center)
            XCTAssertEqual(paragraph?.format.spaceBefore, 12)
            XCTAssertEqual(paragraph?.runs.first?.format.fontName, "Times")
            XCTAssertEqual(paragraph?.runs.first?.format.foregroundColor, RtfColor(red: 255, green: 0, blue: 0))
            XCTAssertEqual(paragraph?.runs.first?.format.underline, .single)
            XCTAssertEqual(paragraph?.runs.first?.format.fontSize, 40)
        }
    }

    // AC-HDF-011: it begins with the default format, and the text behind it goes on with its own
    func test_formatAroundAHeader() {
        let result = parser.parse("{\\rtf1 \\b\\qr a{\\header x}{\\footnote y}b}")
        XCTAssertEqual(result.value!.headers.first?.paragraphs.first?.runs.first?.format, .default)
        XCTAssertEqual(result.value!.headers.first?.paragraphs.first?.format, .default)
        guard case .footnote(let footnote) = result.value!.body.first, case .paragraph(let body) = result.value!.body.last else { return XCTFail("Expected footnote and paragraph") }
        XCTAssertEqual(footnote.runs.first?.format, .default)
        XCTAssertEqual(body.runs.map(\.format.bold), [true, true])
        XCTAssertEqual(body.format.alignment, .right)
    }

    // AC-HDF-012: paragraphs. A footnote has only one, so there they are lines
    func test_paragraphsInHeaders() {
        let (header, footer, footnote) = parseEverywhere("{one\\par}\\par{two}\\par ")
        XCTAssertEqual(texts(header), ["one", "", "two"])
        XCTAssertEqual(texts(footer), ["one", "", "two"])
        XCTAssertEqual(footnote.map { texts([$0]) }, ["one\n\ntwo"])
    }

    // AC-HDF-013: the text in a table is there, a paragraph for each cell
    func test_tablesInHeaders() {
        let row = "\\trowd\\cellx3000\\cellx6000\\cellx9000\\pard\\intbl {Left}\\cell \\cell {Right}\\cell\\row"
        let (header, footer, footnote) = parseEverywhere(row + "\\pard {below}")
        XCTAssertEqual(texts(header), ["Left", "Right", "below"])
        XCTAssertEqual(texts(footer), ["Left", "Right", "below"])
        XCTAssertEqual(footnote.map { texts([$0]) }, ["Left\nRight\nbelow"])
    }

    // AC-HDF-014: a picture, and what the parser leaves out
    func test_otherGroupsInHeaders() {
        let (header, _, footnote) = parseEverywhere("a{\\*\\other x}{\\pict\\pngblip 8950}b")
        XCTAssertEqual(texts(header), ["a", "b"])
        XCTAssertEqual(header.first?.embeddedContent.map(\.hexPayload), ["8950"])
        XCTAssertEqual(footnote?.embeddedContent.map(\.hexPayload), ["8950"])
    }

    func test_footnoteInATable() {
        let result = parser.parse("{\\rtf1\\trowd\\cellx3000 a{\\footnote {x}}b\\cell\\row}")
        assertNoErrors(result.diagnostics)
        guard case .footnote(let footnote) = result.value!.body.first, case .table(let table) = result.value!.body.last else { return XCTFail("Expected footnote and table") }
        XCTAssertEqual(texts([footnote]), ["x"])
        XCTAssertEqual(texts(table.rows[0].cells[0].paragraphs), ["ab"])
    }

    // AC-HDF-015: a header without its end keeps its text
    func test_headerWithoutEnd() {
        let result = parser.parse("{\\rtf1 body{\\header {\\b one}\\par two{\\footnote three")
        XCTAssertEqual(texts(result.value!.headers.first?.paragraphs ?? []), ["one", "three", "two"])
        guard case .paragraph(let body) = result.value!.body.first else { return XCTFail("Expected paragraph") }
        XCTAssertEqual(texts([body]), ["body"])
        XCTAssertEqual(result.diagnostics.errors.map(\.code), Array(repeating: RtfDiagnosticCode.unclosedGroup.rawValue, count: 3))
    }

    func test_deepGroupsInAHeader() {
        let depth = 100_000
        let result = onSmallStack { [parser] in parser.parse("{\\rtf1{\\header a" + String(repeating: "{", count: depth) + "x" + String(repeating: "}", count: depth) + "b}c}") }
        XCTAssertEqual(texts(result.value!.headers.first?.paragraphs ?? []), ["ab"])
        assertDiagnostic(result.diagnostics, severity: .error, code: RtfDiagnosticCode.maxDepthExceeded.rawValue, messageContaining: "depth")
    }
}
