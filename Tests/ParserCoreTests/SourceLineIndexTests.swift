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
        let index = SourceLineIndex("hello\nworld")
        let data = try JSONEncoder().encode(index)
        let decoded = try JSONDecoder().decode(SourceLineIndex.self, from: data)
        XCTAssertEqual(index, decoded)
    }
}
