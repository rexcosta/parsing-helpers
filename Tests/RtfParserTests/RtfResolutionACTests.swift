import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfResolutionACTests: XCTestCase {
    private let parser = RtfParser()

    // AC-TRN-001
    func test_textRunHasBothFormatAndIndices() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f0 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            let run = para.runs[0]
            XCTAssertNotNil(run.format.fontName)
            XCTAssertNotNil(run.formatIndices.fontIndex)
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-002
    func test_fontIndexIsRawInteger() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}{\\f5 Courier;}}\\f5 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].formatIndices.fontIndex, 5)
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-003
    func test_fontNameResolved() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}{\\f5 Courier;}}\\f5 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].format.fontName, "Courier")
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-004
    func test_colorResolutionPostParse() {
        let result = parser.parse("{\\rtf1{\\colortbl;\\red255\\green0\\blue0;}\\cf1 Red}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].formatIndices.foregroundColorIndex, 1)
            XCTAssertEqual(para.runs[0].format.foregroundColor, RtfColor(red: 255, green: 0, blue: 0))
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-005
    func test_unresolvedIndexLeavesFormatNil() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f99 Hello}")
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertNil(para.runs[0].format.fontName)
            XCTAssertEqual(para.runs[0].formatIndices.fontIndex, 99)
        } else { XCTFail("Expected paragraph") }
        assertDiagnostic(result.diagnostics, severity: .warning, code: RtfDiagnosticCode.unresolvedFontIndex.rawValue, messageContaining: "99")
    }

    // AC-TRN-006
    func test_indicesPreservedAfterResolution() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f0 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].format.fontName, "Arial")
            XCTAssertEqual(para.runs[0].formatIndices.fontIndex, 0)
        } else { XCTFail("Expected paragraph") }
    }

    // AC-CLR-011: the automatic color is no missing color
    func test_automaticColor() {
        for table in ["{\\colortbl;\\red255\\green0\\blue0;}", "{\\colortbl\\red255\\green0\\blue0;;}", ""] {
            let empty = table.hasSuffix(";;}") ? 1 : 0
            let result = parser.parse("{\\rtf1\(table)\\cf\(empty)\\cb\(empty) a\\highlight\(empty) b}")
            XCTAssertTrue(result.diagnostics.isEmpty, "\(result.diagnostics)")
            guard case .paragraph(let paragraph) = result.value!.body.first else { return XCTFail("Expected paragraph") }
            XCTAssertEqual(paragraph.runs.map(\.format), [.default, .default])
            XCTAssertEqual(paragraph.runs.map(\.formatIndices.foregroundColorIndex), [empty, empty])
        }
    }
}
