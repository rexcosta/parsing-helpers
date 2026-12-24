import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfStylesheetACTests: XCTestCase {
    private let parser = RtfParser()

    // AC-STY-001
    func test_stylesheetParsed() {
        let result = parser.parse("{\\rtf1{\\stylesheet{\\s0 Normal;}}Hello}")
        assertNoErrors(result.diagnostics)
        XCTAssertFalse(result.value!.stylesheet.styles.isEmpty)
    }

    // AC-STY-002
    func test_styleEntryProperties() {
        let result = parser.parse("{\\rtf1{\\stylesheet{\\s0 Normal;}{\\s1\\sbasedon0 Heading;}}Hello}")
        assertNoErrors(result.diagnostics)
        let styles = result.value!.stylesheet.styles
        XCTAssertEqual(styles.count, 2)
        XCTAssertEqual(styles[0].index, 0)
        XCTAssertEqual(styles[0].name, "Normal")
        XCTAssertEqual(styles[1].index, 1)
        XCTAssertEqual(styles[1].name, "Heading")
    }

    // AC-STY-003
    func test_styleFormattingCaptured() {
        let result = parser.parse("{\\rtf1{\\stylesheet{\\s0\\b\\fs28\\qc Heading;}}Hello}")
        assertNoErrors(result.diagnostics)
        let style = result.value!.stylesheet.styles[0]
        XCTAssertTrue(style.characterFormat.bold)
        XCTAssertEqual(style.characterFormat.fontSize, 28.0)
        XCTAssertEqual(style.paragraphFormat.alignment, .center)
    }

    // AC-STY-004
    func test_semicolonStrippedFromName() {
        let result = parser.parse("{\\rtf1{\\stylesheet{\\s0 Normal;}}Hello}")
        assertNoErrors(result.diagnostics)
        let style = result.value!.stylesheet.styles[0]
        XCTAssertEqual(style.name, "Normal")
        XCTAssertFalse(style.name.contains(";"))
    }

    // AC-STY-005
    func test_sbasedonLinks() {
        let result = parser.parse("{\\rtf1{\\stylesheet{\\s0 Normal;}{\\s1\\sbasedon0 Heading;}}Hello}")
        assertNoErrors(result.diagnostics)
        let styles = result.value!.stylesheet.styles
        XCTAssertNil(styles[0].basedOn)
        XCTAssertEqual(styles[1].basedOn, 0)
    }
}
