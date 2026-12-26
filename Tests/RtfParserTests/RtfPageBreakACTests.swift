import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfPageBreakACTests: XCTestCase {
    private let parser = RtfParser()

    /// The blocks of the document: the text of each paragraph, and "|" for a page break.
    private func blocks(_ source: String) -> [String] {
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        return (result.value?.body ?? []).map { block in
            switch block {
            case .paragraph(let para): return para.runs.map(\.text).joined()
            case .pageBreak: return "|"
            default: return "\(block)"
            }
        }
    }

    // AC-PBK-002: text before \page is flushed as a paragraph before the page break
    func test_textBeforePageBreakIsAParagraph() {
        XCTAssertEqual(blocks("{\\rtf1 Before\\page}"), ["Before", "|"])
        XCTAssertEqual(blocks("{\\rtf1 One\\par Two {\\b three}\\page}"), ["One", "Two three", "|"])
        XCTAssertEqual(blocks("{\\rtf1 One {\\b two\\page}}"), ["One two", "|"])
    }

    // AC-PBK-002: without text there is nothing to flush
    func test_noEmptyParagraphBeforePageBreak() {
        XCTAssertEqual(blocks("{\\rtf1\\page}"), ["|"])
        XCTAssertEqual(blocks("{\\rtf1 One\\par\\page\\page}"), ["One", "|", "|"])
    }

    // AC-PBK-003: text after \page starts a new paragraph
    func test_textAfterPageBreakIsANewParagraph() {
        XCTAssertEqual(blocks("{\\rtf1 Before\\page After}"), ["Before", "|", "After"])
        XCTAssertEqual(blocks("{\\rtf1\\page One {\\i two}\\par Three}"), ["|", "One two", "Three"])
        XCTAssertEqual(blocks("{\\rtf1 {\\b One\\page two} three}"), ["One", "|", "two three"])
    }

    // AC-PBK-002, AC-PBK-003: each of the two paragraphs has the format of its own place
    func test_paragraphsAroundPageBreakKeepTheirFormat() {
        let result = parser.parse("{\\rtf1\\qc Before\\page\\qr After}")
        assertNoErrors(result.diagnostics)
        let alignments = (result.value?.body ?? []).compactMap { block -> RtfAlignment? in
            if case .paragraph(let para) = block { return para.format.alignment }; return nil
        }
        XCTAssertEqual(alignments, [.center, .right])
    }
}
