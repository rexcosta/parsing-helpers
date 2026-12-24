import XCTest
import ParserCore

final class SourcePositionTests: XCTestCase {

    func test_POS001_structWithFields() {
        let pos = SourcePosition(offset: 10, line: 2, column: 5)
        XCTAssertEqual(pos.offset, 10)
        XCTAssertEqual(pos.line, 2)
        XCTAssertEqual(pos.column, 5)
    }

    func test_POS002_equatable() {
        let a = SourcePosition(offset: 0, line: 0, column: 0)
        let b = SourcePosition(offset: 0, line: 0, column: 0)
        XCTAssertEqual(a, b)
    }

    func test_POS002_hashable() {
        let a = SourcePosition(offset: 5, line: 1, column: 2)
        let b = SourcePosition(offset: 5, line: 1, column: 2)
        var set = Set<SourcePosition>()
        set.insert(a)
        set.insert(b)
        XCTAssertEqual(set.count, 1)
    }

    func test_POS003_comparableByOffset() {
        let a = SourcePosition(offset: 5, line: 0, column: 5)
        let b = SourcePosition(offset: 10, line: 0, column: 10)
        XCTAssertTrue(a < b)
        XCTAssertFalse(b < a)
    }

    func test_POS003_comparableIgnoresLineColumn() {
        let a = SourcePosition(offset: 5, line: 0, column: 5)
        let b = SourcePosition(offset: 5, line: 99, column: 99)
        XCTAssertFalse(a < b)
        XCTAssertFalse(b < a)
    }

    func test_POS004_zero() {
        let zero = SourcePosition.zero
        XCTAssertEqual(zero.offset, 0)
        XCTAssertEqual(zero.line, 0)
        XCTAssertEqual(zero.column, 0)
    }

    func test_POS005_description() {
        let pos = SourcePosition(offset: 0, line: 0, column: 0)
        XCTAssertEqual(pos.description, "1:1")
    }

    func test_POS005_descriptionNonZero() {
        let pos = SourcePosition(offset: 25, line: 2, column: 5)
        XCTAssertEqual(pos.description, "3:6")
    }

    func test_EDG001_canonicalStart() {
        let pos = SourcePosition(offset: 0, line: 0, column: 0)
        XCTAssertEqual(pos, SourcePosition.zero)
    }

    func test_codableRoundTrip() throws {
        let pos = SourcePosition(offset: 42, line: 3, column: 7)
        let data = try JSONEncoder().encode(pos)
        let decoded = try JSONDecoder().decode(SourcePosition.self, from: data)
        XCTAssertEqual(pos, decoded)
    }
}
