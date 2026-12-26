import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfRecoveryACTests: XCTestCase {
    private let parser = RtfParser()

    private func text(_ document: RtfDocument?) -> String {
        (document?.body ?? []).map { block in
            if case .paragraph(let para) = block { return para.runs.map(\.text).joined() }; return ""
        }.joined(separator: "\n")
    }

    private func errorCodes(_ result: RtfParseResult) -> [String?] {
        result.diagnostics.errors.map(\.code)
    }

    // AC-REC-004: all recovery scenarios still produce a document
    func test_brokenDocumentsStillGiveADocument() {
        let sources = [
            "}", "{", "\\", "\\'", "{\\rtf1 a}}", "{\\rtf1 a}}}b", "{\\rtf1 {a", "{\\rtf1\\'GZ}", "{\\rtf1\\'4", "{\\rtf1 a\\",
            "{\\rtf1{\\fonttbl", "{\\rtf1{\\fonttbl{\\f0", "{\\rtf1{\\colortbl", "{\\rtf1{\\stylesheet{\\s1", "{\\rtf1{\\info{\\title",
            "{\\rtf1{\\pict", "{\\rtf1{\\object", "{\\rtf1{\\header", "{\\rtf1{\\footnote", "{\\rtf1{\\*\\unknown", "{\\rtf1\\trowd\\cell",
            String(repeating: "{", count: 600),
        ]
        for source in sources {
            let result = parser.parse(source)
            XCTAssertNotNil(result.value, source)
            XCTAssertFalse(result.diagnostics.errors.isEmpty, source)
        }
    }

    // AC-REC-005: the parser does not stop at the first error
    func test_allErrorsAreCollected() {
        let result = parser.parse("{\\rtf1 One\\'GZ{two}}}three\\'}{four{five")
        XCTAssertEqual(errorCodes(result).sorted { $0! < $1! }, [
            RtfDiagnosticCode.malformedHexByte, .malformedHexByte, .unclosedGroup, .unclosedGroup, .unmatchedClosingBrace, .unmatchedClosingBrace,
        ].map(\.rawValue))
        for word in ["One", "two", "three", "four", "five"] {
            XCTAssertTrue(text(result.value).contains(word), word)
        }
    }

    // AC-REC-006: a document that is cut off gives what was read so far, and says what is missing
    func test_truncatedDocumentGivesPartialResults() {
        let unclosed = RtfDiagnosticCode.unclosedGroup.rawValue
        let result = parser.parse("{\\rtf1 Hello{")
        XCTAssertEqual(text(result.value), "Hello")
        XCTAssertEqual(errorCodes(result), [unclosed, unclosed])

        for (end, code) in [("\\", RtfDiagnosticCode.truncatedDocument), ("\\'", .malformedHexByte), ("\\'4", .malformedHexByte)] {
            let result = parser.parse("{\\rtf1 One\\par Hello" + end)
            XCTAssertTrue(text(result.value).hasPrefix("One\nHello"), end)
            XCTAssertEqual(errorCodes(result), [code.rawValue, unclosed], end)
        }
    }

    // AC-REC-006: wherever a document ends, its beginning is there
    func test_everyBeginningOfADocumentCanBeRead() {
        let source = "{\\rtf1\\ansi{\\fonttbl{\\f0 Arial;}}{\\colortbl;\\red255\\green0\\blue0;}{\\info{\\title T}}\\f0\\cf1 One\\'e9\\par{\\b two}\\page three}"
        XCTAssertEqual(text(parser.parse(source).value), "One\u{E9}\ntwo\n\nthree")
        for length in 1..<source.count {
            let result = parser.parse(String(source.prefix(length)))
            XCTAssertNotNil(result.value, "the first \(length) characters")
            XCTAssertFalse(result.diagnostics.errors.isEmpty, "the first \(length) characters")
        }
    }

    // AC-REC-007: malformed font table entries do not prevent parsing of the content behind them
    func test_contentAfterMalformedFontTable() {
        for entries in ["{Arial;}", "{\\f Arial;}", "{}", "{;}", " Arial;", "\\f0 Arial;", "{\\'GZ\\f0 Arial;}", "{\\fcharset\\f\\f\\f}"] {
            let result = parser.parse("{\\rtf1{\\fonttbl\(entries){\\f7 Times;}}\\f7 One\\par Two}")
            XCTAssertEqual(text(result.value), "One\nTwo", entries)
            guard case .paragraph(let para)? = result.value?.body.first else { XCTFail("no paragraph: \(entries)"); continue }
            XCTAssertEqual(para.runs.first?.format.fontName, "Times", entries)
        }
    }

    // AC-REC-008: malformed color table entries do not prevent parsing of the content behind them
    func test_contentAfterMalformedColorTable() {
        for entry in ["\\red999\\green-1;", "\\red;", "red;", "\\purple5;", "\\'GZ;", "\\red\\red\\red;"] {
            let result = parser.parse("{\\rtf1{\\colortbl;\(entry)\\red1\\green2\\blue3;}\\cf2 One\\par Two}")
            XCTAssertEqual(text(result.value), "One\nTwo", entry)
            guard case .paragraph(let para)? = result.value?.body.first else { XCTFail("no paragraph: \(entry)"); continue }
            XCTAssertEqual(para.runs.first?.format.foregroundColor, RtfColor(red: 1, green: 2, blue: 3), entry)
        }
    }
}
