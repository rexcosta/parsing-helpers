import XCTest
import ParserCore
@testable import RtfParser

/// RTF model types follow the package rule: Sendable, Equatable and Codable.
final class RtfCodableTests: XCTestCase {

    private let source = #"{\rtf1 Hello}"#

    func test_rtfToken_codableRoundTrip() throws {
        let tokens = RtfParser().tokenize(source)
        XCTAssertEqual(try JSONDecoder().decode([RtfToken].self, from: JSONEncoder().encode(tokens)), tokens)
    }

    func test_rtfParseResult_equatableAndCodable() throws {
        let result = RtfParser().parse(source)
        XCTAssertEqual(result, RtfParser().parse(source))
        XCTAssertEqual(try JSONDecoder().decode(RtfParseResult.self, from: JSONEncoder().encode(result)), result)
    }

    func test_rtfDiagnosticCode_codableRoundTrip() throws {
        let codes: [RtfDiagnosticCode] = [.unclosedGroup, .malformedHexByte]
        XCTAssertEqual(try JSONDecoder().decode([RtfDiagnosticCode].self, from: JSONEncoder().encode(codes)), codes)
    }
}
