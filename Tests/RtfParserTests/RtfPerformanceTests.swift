import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfPerformanceTests: XCTestCase {
    private let parser = RtfParser()

    /// The criteria name the times of a release build. A debug build may take five times as long.
    #if DEBUG
    private let slowness = 5
    #else
    private let slowness = 1
    #endif

    /// A document with this many paragraphs. 7,680 of them are a little more than 1 MB.
    private func document(_ count: Int) -> String {
        let paragraph = "\\pard\\qj\\f0\\fs24 Some words, {\\b bold} and {\\i\\cf1 red}, caf\\'e9, \\u8364? and \\{braces\\}. The rest is a longer text\nof two lines.\\par\n"
        return "{\\rtf1\\ansi{\\fonttbl{\\f0 Arial;}}{\\colortbl;\\red255\\green0\\blue0;}\n" + String(repeating: paragraph, count: count) + "}"
    }

    /// The shortest of five times, because each of them can be longer on a busy Mac.
    private func shortestTime(_ body: () -> Void) -> Duration {
        (0..<5).map { _ in computingTime(body) }.min()!
    }

    // AC-PRF-001: lexing 1 MB takes less than 500 ms
    func test_lexingTime() {
        let source = document(7_680)
        XCTAssertGreaterThan(source.utf8.count, 1_000_000)
        XCTAssertLessThan(shortestTime { _ = parser.tokenize(source) }, .milliseconds(500 * slowness))
    }

    // AC-PRF-002: parsing 1 MB takes less than 1000 ms
    func test_parsingTime() {
        let source = document(7_680)
        var result = parser.parse("")
        XCTAssertLessThan(shortestTime { result = parser.parse(source) }, .milliseconds(1_000 * slowness))
        assertNoErrors(result.diagnostics)
        XCTAssertEqual(result.value?.body.count, 7_680)
    }

    // AC-PRF-003: groups are counted and need no stack
    func test_deepGroupsFitTheStack() {
        let codes = [512, 100_000].map { count in
            onSmallStack {
                RtfParser().parse(String(repeating: "{", count: count) + "a" + String(repeating: "}", count: count)).diagnostics.map(\.code)
            }
        }
        XCTAssertEqual(codes, [[], [RtfDiagnosticCode.maxDepthExceeded.rawValue]])
    }

    // AC-PRF-004: parsers that run at the same time do not change the results of each other
    func test_parsersRunSideBySide() async {
        let sources = (1...16).map { document($0) + String(repeating: "}", count: $0) }
        let results = await withTaskGroup(of: (Int, RtfParseResult).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask { (index, RtfParser().parse(source)) }
            }
            return await group.reduce(into: [Int: RtfParseResult]()) { $0[$1.0] = $1.1 }
        }
        for (index, source) in sources.enumerated() {
            XCTAssertEqual(results[index], parser.parse(source), "document \(index)")
        }
    }

    // AC-PRF-005: twice the text takes no more than 2.5 times as long
    func test_lexingTimeGrowsWithTheLength() {
        // Seven steps at once, because the time of a single one varies too much: 128 times the text, no more than 610 times the time.
        let short = document(60), long = document(7_680)
        let shortTime = shortestTime { _ = parser.tokenize(short) }, longTime = shortestTime { _ = parser.tokenize(long) }
        XCTAssertLessThan(longTime, shortTime * pow(2.5, 7))
    }
}
