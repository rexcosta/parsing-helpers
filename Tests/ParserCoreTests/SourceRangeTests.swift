import XCTest
import ParserCore

final class SourceRangeTests: XCTestCase {

    func test_RNG001_structWithFields() {
        let start = SourcePosition(offset: 0, line: 0, column: 0)
        let end = SourcePosition(offset: 5, line: 0, column: 5)
        let range = SourceRange(start: start, end: end)
        XCTAssertEqual(range.start, start)
        XCTAssertEqual(range.end, end)
    }

    func test_RNG004_length() {
        let range = SourceRange(
            start: SourcePosition(offset: 3, line: 0, column: 3),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        XCTAssertEqual(range.length, 7)
    }

    func test_RNG005_isEmpty() {
        let range = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        XCTAssertTrue(range.isEmpty)
    }

    func test_RNG005_isNotEmpty() {
        let range = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 1, line: 0, column: 1)
        )
        XCTAssertFalse(range.isEmpty)
    }

    func test_RNG006_containsInside() {
        let range = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        let pos = SourcePosition(offset: 7, line: 0, column: 7)
        XCTAssertTrue(range.contains(pos))
    }

    func test_RNG006_containsStart() {
        let range = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        XCTAssertTrue(range.contains(range.start))
    }

    func test_RNG006_excludesEnd() {
        let range = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        XCTAssertFalse(range.contains(range.end))
    }

    func test_RNG007_overlaps() {
        let a = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        let b = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 15, line: 0, column: 15)
        )
        XCTAssertTrue(a.overlaps(b))
        XCTAssertTrue(b.overlaps(a))
    }

    func test_RNG007_noOverlap() {
        let a = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        let b = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        XCTAssertFalse(a.overlaps(b))
    }

    func test_RNG008_union() {
        let a = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        let b = SourceRange(
            start: SourcePosition(offset: 3, line: 0, column: 3),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        let u = a.union(b)
        XCTAssertEqual(u.start.offset, 0)
        XCTAssertEqual(u.end.offset, 10)
    }

    func test_EDG008_unionNonOverlapping() {
        let a = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 3, line: 0, column: 3)
        )
        let b = SourceRange(
            start: SourcePosition(offset: 7, line: 0, column: 7),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        let u = a.union(b)
        XCTAssertEqual(u.start.offset, 0)
        XCTAssertEqual(u.end.offset, 10)
    }

    func test_RNG009_substringReproducesSource() {
        let source = "hello world"
        let range = SourceRange(
            start: SourcePosition(offset: 6, line: 0, column: 6),
            end: SourcePosition(offset: 11, line: 0, column: 11)
        )
        XCTAssertEqual(range.substring(from: source), "world")
    }

    func test_EDG006_substringMultiByteUTF8() {
        let source = "hello 😀 world"
        let helloBytes = Array("hello ".utf8)
        let emojiBytes = Array("😀".utf8)
        let startOffset = helloBytes.count
        let endOffset = startOffset + emojiBytes.count
        let range = SourceRange(
            start: SourcePosition(offset: startOffset, line: 0, column: startOffset),
            end: SourcePosition(offset: endOffset, line: 0, column: endOffset)
        )
        XCTAssertEqual(range.substring(from: source), "😀")
    }

    func test_RNG010_empty() {
        let empty = SourceRange.empty
        XCTAssertEqual(empty.start, SourcePosition.zero)
        XCTAssertEqual(empty.end, SourcePosition.zero)
        XCTAssertTrue(empty.isEmpty)
    }

    func test_RNG012_intersection() {
        let a = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        let b = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 15, line: 0, column: 15)
        )
        let inter = a.intersection(b)
        XCTAssertNotNil(inter)
        XCTAssertEqual(inter?.start.offset, 5)
        XCTAssertEqual(inter?.end.offset, 10)
    }

    func test_RNG012_intersectionNonOverlapping() {
        let a = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        let b = SourceRange(
            start: SourcePosition(offset: 5, line: 0, column: 5),
            end: SourcePosition(offset: 10, line: 0, column: 10)
        )
        XCTAssertNil(a.intersection(b))
    }

    func test_EDG002_emptyRangeIsValid() {
        let range = SourceRange(
            start: SourcePosition(offset: 5, line: 1, column: 0),
            end: SourcePosition(offset: 5, line: 1, column: 0)
        )
        XCTAssertTrue(range.isEmpty)
        XCTAssertEqual(range.length, 0)
    }

    func test_codableRoundTrip() throws {
        let range = SourceRange(
            start: SourcePosition(offset: 5, line: 1, column: 2),
            end: SourcePosition(offset: 15, line: 2, column: 3)
        )
        let data = try JSONEncoder().encode(range)
        let decoded = try JSONDecoder().decode(SourceRange.self, from: data)
        XCTAssertEqual(range, decoded)
    }

    func test_hashable() {
        let a = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        let b = SourceRange(
            start: SourcePosition(offset: 0, line: 0, column: 0),
            end: SourcePosition(offset: 5, line: 0, column: 5)
        )
        var set = Set<SourceRange>()
        set.insert(a)
        set.insert(b)
        XCTAssertEqual(set.count, 1)
    }
}
