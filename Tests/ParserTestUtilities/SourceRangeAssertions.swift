import XCTest
import ParserCore

public func assertRange(
    _ range: SourceRange,
    startOffset: Int,
    endOffset: Int,
    startLine: Int,
    startColumn: Int,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertEqual(range.start.offset, startOffset, "start.offset mismatch", file: file, line: line)
    XCTAssertEqual(range.end.offset, endOffset, "end.offset mismatch", file: file, line: line)
    XCTAssertEqual(range.start.line, startLine, "start.line mismatch", file: file, line: line)
    XCTAssertEqual(range.start.column, startColumn, "start.column mismatch", file: file, line: line)
}

public func assertRangeSubstring(
    _ range: SourceRange,
    in source: String,
    equals expected: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let actual = range.substring(from: source)
    XCTAssertEqual(actual, expected, "Substring mismatch", file: file, line: line)
}
