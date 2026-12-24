import XCTest
import ParserCore
import ParserTestUtilities

final class StackLimitTests: XCTestCase {

    /// Recurses until the limit is reached, and returns how many calls that took.
    private static func levels(_ limit: StackLimit) -> Int {
        limit.isReached ? 0 : 1 + levels(limit)
    }

    func test_isNotReachedWhereTheParseStarts() {
        XCTAssertFalse(StackLimit().isReached)
    }

    func test_reservedStackCountsAsUsed() {
        XCTAssertFalse(StackLimit().isReached(reserving: 300 * 1024))
        XCTAssertTrue(StackLimit().isReached(reserving: 400 * 1024))
    }

    func test_givesTheSameDepthOnEveryThread() {
        let small = onSmallStack { Self.levels(StackLimit()) }
        XCTAssertGreaterThan(small, 100)
        XCTAssertEqual(Double(Self.levels(StackLimit())), Double(small), accuracy: 2)
    }

    func test_aBudgetLargerThanTheStackEndsBeforeTheStackDoes() {
        let small = onSmallStack { Self.levels(StackLimit(budget: 4 * 1024 * 1024)) }
        XCTAssertGreaterThan(small, 100)
        XCTAssertGreaterThan(Self.levels(StackLimit(budget: 4 * 1024 * 1024)), 5 * small)
    }
}
