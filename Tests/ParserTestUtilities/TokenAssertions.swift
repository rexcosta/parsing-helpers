import XCTest
import ParserCore

public func assertTokenLiterals<T: TokenProtocol>(
    _ tokens: [T],
    expected: [String],
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let literals = tokens.map(\.literal)
    XCTAssertEqual(literals, expected, "Token literals mismatch", file: file, line: line)
}

public func assertLastTokenIsEOF<T: TokenProtocol>(
    _ tokens: [T],
    file: StaticString = #filePath,
    line: UInt = #line
) {
    guard let last = tokens.last else {
        XCTFail("Token array is empty", file: file, line: line)
        return
    }
    XCTAssertTrue(last.isEOF, "Last token should be EOF", file: file, line: line)
}
