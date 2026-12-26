import XCTest
import ParserCore
import ParserTestUtilities

final class SourceLineIndexTests: XCTestCase {

    func test_UTL002_singleLine() {
        let index = SourceLineIndex("hello")
        XCTAssertEqual(index.lineCount, 1)
    }

    func test_UTL002_multipleLines() {
        let index = SourceLineIndex("line1\nline2\nline3")
        XCTAssertEqual(index.lineCount, 3)
    }

    func test_UTL004_LF() {
        let index = SourceLineIndex("a\nb")
        XCTAssertEqual(index.lineCount, 2)
    }

    func test_UTL004_CRLF() {
        let index = SourceLineIndex("a\r\nb")
        XCTAssertEqual(index.lineCount, 2)
    }

    func test_UTL004_CR() {
        let index = SourceLineIndex("a\rb")
        XCTAssertEqual(index.lineCount, 2)
    }

    func test_UTL005_CRLFCountsAsOne() {
        let index = SourceLineIndex("a\r\nb\r\nc")
        XCTAssertEqual(index.lineCount, 3)
    }

    func test_UTL003_positionAtStartOfInput() {
        let index = SourceLineIndex("hello\nworld")
        let pos = index.position(at: 0)
        XCTAssertEqual(pos.offset, 0)
        XCTAssertEqual(pos.line, 0)
        XCTAssertEqual(pos.column, 0)
    }

    func test_UTL003_positionAtMiddleOfFirstLine() {
        let index = SourceLineIndex("hello\nworld")
        let pos = index.position(at: 3)
        XCTAssertEqual(pos.offset, 3)
        XCTAssertEqual(pos.line, 0)
        XCTAssertEqual(pos.column, 3)
    }

    func test_UTL003_positionAtStartOfSecondLine() {
        let index = SourceLineIndex("hello\nworld")
        let pos = index.position(at: 6)
        XCTAssertEqual(pos.offset, 6)
        XCTAssertEqual(pos.line, 1)
        XCTAssertEqual(pos.column, 0)
    }

    func test_UTL003_positionWithCRLF() {
        let index = SourceLineIndex("ab\r\ncd")
        let pos = index.position(at: 4)
        XCTAssertEqual(pos.offset, 4)
        XCTAssertEqual(pos.line, 1)
        XCTAssertEqual(pos.column, 0)
    }

    func test_UTL007_lineRange() {
        let index = SourceLineIndex("hello\nworld\n!")
        let range0 = index.lineRange(for: 0)
        XCTAssertEqual(range0, 0..<5)
        let range1 = index.lineRange(for: 1)
        XCTAssertEqual(range1, 6..<11)
        let range2 = index.lineRange(for: 2)
        XCTAssertEqual(range2, 12..<13)
    }

    func test_EDG003_emptyString() {
        let index = SourceLineIndex("")
        XCTAssertEqual(index.lineCount, 1)
    }

    func test_EDG004_trailingNewline() {
        let index = SourceLineIndex("a\n")
        XCTAssertEqual(index.lineCount, 1)
    }

    func test_EDG005_offsetBeyondEnd() {
        let source = "hello"
        let index = SourceLineIndex(source)
        let pos = index.position(at: 100)
        XCTAssertEqual(pos.line, 0)
        XCTAssertEqual(pos.column, source.utf8.count)
    }

    func test_mixedLineEndings() {
        let source = "a\nb\r\nc\rd"
        let index = SourceLineIndex(source)
        XCTAssertEqual(index.lineCount, 4)
    }

    func test_PERF007_textStoredAsUTF16() {
        XCTAssertEqual(faultsOfReadingUTF16(repeating: "é\na\r\n\r") { SourceLineIndex($0) }, [])
    }

    func test_codableRoundTrip() throws {
        for text in ["hello\nworld", "", "a", "\n", "a\n", "\r\n\r\r\nb\n\n", "é\r"] {
            let index = SourceLineIndex(text)
            let data = try JSONEncoder().encode(index)
            let decoded = try JSONDecoder().decode(SourceLineIndex.self, from: data)
            XCTAssertEqual(index, decoded, text.debugDescription)
        }
    }

    /// With each of them, `position(at:)` or `lineRange(for:)` would stop the process, or give a place that is not in the text.
    func test_UTL009_decodingRefusesWhatIsNoText() {
        let contents: [(name: String, lineStarts: [Int], terminatorLengths: [Int], sourceLength: Int)] = [
            ("no line", [], [0], 3),
            ("nothing at all", [], [], 0),
            ("fewer terminators than lines", [0, 2], [1], 3),
            ("a first line behind the start", [1], [0], 3),
            ("a first line before the start", [-1, 2], [1, 0], 3),
            ("the lowest number", [.min, .max], [0, 0], .max),
            ("lines that go down", [0, 5, 2], [1, 1, 0], 9),
            ("a terminator longer than its line", [0, 2], [3, 0], 3),
            ("a terminator below 0", [0, 2], [-1, 0], 3),
            ("a last line behind the end", [0, 2], [1, 0], 1),
            ("a length below 0", [0], [0], -1),
        ]
        for (name, lineStarts, terminatorLengths, sourceLength) in contents {
            let json = "{\"lineStarts\":\(lineStarts),\"terminatorLengths\":\(terminatorLengths),\"sourceLength\":\(sourceLength)}"
            XCTAssertThrowsError(try JSONDecoder().decode(SourceLineIndex.self, from: Data(json.utf8)), name) {
                XCTAssertTrue($0 is DecodingError, name)
            }
        }
    }
}
