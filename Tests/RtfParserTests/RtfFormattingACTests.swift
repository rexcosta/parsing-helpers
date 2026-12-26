import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfFormattingACTests: XCTestCase {
    private let parser = RtfParser()

    private func firstParagraph(_ source: String) -> RtfParagraph? {
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        guard let body = result.value?.body, let first = body.first, case .paragraph(let para) = first else { return nil }
        return para
    }

    // AC-FMT-005: \uld → .dotted (parser uses \uld not \uldot)
    func test_uld() {
        let para = firstParagraph("{\\rtf1\\uld Dotted}")
        XCTAssertEqual(para?.runs.first?.format.underline, .dotted)
    }

    // AC-FMT-006: \uldash → .dash
    func test_uldash() {
        let para = firstParagraph("{\\rtf1\\uldash Dashed}")
        XCTAssertEqual(para?.runs.first?.format.underline, .dash)
    }

    // AC-FMT-007: \uldb → .double
    func test_uldb() {
        let para = firstParagraph("{\\rtf1\\uldb Double}")
        XCTAssertEqual(para?.runs.first?.format.underline, .double)
    }

    // AC-FMT-008: \ulw → .word
    func test_ulw() {
        let para = firstParagraph("{\\rtf1\\ulw Words}")
        XCTAssertEqual(para?.runs.first?.format.underline, .word)
    }

    // AC-FMT-009: \ulwave → .wave
    func test_ulwave() {
        let para = firstParagraph("{\\rtf1\\ulwave Wavy}")
        XCTAssertEqual(para?.runs.first?.format.underline, .wave)
    }

    // AC-FMT-010: \ulnone removes underline
    func test_ulnone() {
        let para = firstParagraph("{\\rtf1\\ul\\ulnone NoUnderline}")
        XCTAssertEqual(para?.runs.first?.format.underline, RtfUnderlineStyle.none)
    }

    // AC-FMT-015: \super0 toggles superscript off
    func test_super0() {
        let para = firstParagraph("{\\rtf1\\super\\super0 Normal}")
        XCTAssertEqual(para?.runs.first?.format.superscript, false)
    }

    // AC-FMT-016: \sub0 toggles subscript off
    func test_sub0() {
        let para = firstParagraph("{\\rtf1\\sub\\sub0 Normal}")
        XCTAssertEqual(para?.runs.first?.format.subscript, false)
    }

    // AC-FMT-017: \scaps enables small caps
    func test_scaps() {
        let para = firstParagraph("{\\rtf1\\scaps SmallCaps}")
        XCTAssertEqual(para?.runs.first?.format.smallCaps, true)
    }

    // AC-FMT-018: \caps enables all caps
    func test_caps() {
        let para = firstParagraph("{\\rtf1\\caps AllCaps}")
        XCTAssertEqual(para?.runs.first?.format.allCaps, true)
    }

    // AC-PFM-005: \li720 → 36pt
    func test_leftIndent() {
        let para = firstParagraph("{\\rtf1\\li720 Indented}")
        XCTAssertEqual(para?.format.leftIndent, 36.0)
    }

    // AC-PFM-006: \ri360 → 18pt
    func test_rightIndent() {
        let para = firstParagraph("{\\rtf1\\ri360 Indented}")
        XCTAssertEqual(para?.format.rightIndent, 18.0)
    }

    // AC-PFM-007: \fi-360 → -18pt (hanging)
    func test_firstLineIndentNegative() {
        let para = firstParagraph("{\\rtf1\\fi-360 Hanging}")
        XCTAssertEqual(para?.format.firstLineIndent, -18.0)
    }

    // AC-PFM-008: \sa120 → 6pt
    func test_spaceAfter() {
        let para = firstParagraph("{\\rtf1\\sa120 Spaced}")
        XCTAssertEqual(para?.format.spaceAfter, 6.0)
    }

    // AC-PFM-009: \sb120 → 6pt
    func test_spaceBefore() {
        let para = firstParagraph("{\\rtf1\\sb120 Spaced}")
        XCTAssertEqual(para?.format.spaceBefore, 6.0)
    }

    // AC-PFM-011: formatting persists across \par until \pard
    func test_paragraphFormattingPersistsAcrossPar() {
        let result = parser.parse("{\\rtf1\\qc First\\par Second}")
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        if case .paragraph(let p1) = doc.body[0] {
            XCTAssertEqual(p1.format.alignment, .center)
        } else { XCTFail("Expected first paragraph") }
        if case .paragraph(let p2) = doc.body[1] {
            XCTAssertEqual(p2.format.alignment, .center)
        } else { XCTFail("Expected second paragraph") }
    }

    func test_pardResetsParagraphFormatting() {
        let result = parser.parse("{\\rtf1\\qc First\\par\\pard Second}")
        assertNoErrors(result.diagnostics)
        let doc = result.value!
        if case .paragraph(let p2) = doc.body[1] {
            XCTAssertEqual(p2.format.alignment, .left)
        } else { XCTFail("Expected second paragraph") }
    }

    // MARK: - Ends of Paragraphs

    private func paragraphs(_ content: String) -> [RtfParagraph] {
        let result = parser.parse("{\\rtf1" + content + "}")
        assertNoErrors(result.diagnostics)
        return result.value!.body.compactMap { if case .paragraph(let paragraph) = $0 { paragraph } else { nil } }
    }

    // AC-PAR-007: a backslash at the end of a line
    func test_backslashAtTheEndOfALine() {
        for newline in ["\n", "\r\n", "\r"] {
            let found = paragraphs("\\qc one\\" + newline + "\\" + newline + "\\pard two" + newline + " three\\" + newline)
            XCTAssertEqual(found.map { $0.runs.map(\.text).joined() }, ["one", "", "two three"])
            XCTAssertEqual(found.map(\.format.alignment), [.center, .center, .left])
        }
    }

    // AC-PAR-008: the end of a section
    func test_endOfASection() {
        let found = paragraphs("\\qc one\\sect\\sectd\\pard two\\par\\sect three")
        XCTAssertEqual(found.map { $0.runs.map(\.text).joined() }, ["one", "two", "three"])
        XCTAssertEqual(found.map(\.format.alignment), [.center, .left, .left])
    }
}
