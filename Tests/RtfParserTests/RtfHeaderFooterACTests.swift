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
}
