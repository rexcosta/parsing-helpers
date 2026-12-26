import XCTest
@testable import LayoutEngine

final class LineStraightenerTests: XCTestCase {
    private typealias Item = LineStraightener.Item
    private typealias End = LineStraightener.End

    private let everywhere = -Double.infinity ... .infinity

    /// Two rows of items. The line with a number goes from this item of the upper row to the same one of the lower row.
    /// - Parameter distance: the least distance between two items in a row.
    private func straighten(
        _ upper: [Double], _ lower: [Double], distance: Double = 10, ranges: [Int: ClosedRange<Double>] = [:], ends: [Int: ClosedRange<Double>] = [:]
    ) -> (upper: [Double], lower: [Double]) {
        let count = upper.count
        let items = (upper + lower).enumerated().map { Item(place: $1, range: ranges[$0] ?? everywhere) }
        let distances = Array(repeating: distance, count: count - 1)
        var lines = LineStraightener(
            items, rows: [(Array(0..<count), distances), (Array(count..<2 * count), distances)],
            lines: (0..<count).map { [(End(item: $0, range: ends[$0] ?? everywhere), End(item: $0 + count, range: ends[$0 + count] ?? everywhere))] }
        )
        lines.straighten()
        let places = lines.items.map(\.place)
        return (Array(places[..<count]), Array(places[count...]))
    }

    func test_upperEndGoesToTheLowerOne() {
        let lines = straighten([0], [30])
        XCTAssertEqual(lines.upper, [30])
        XCTAssertEqual(lines.lower, [30])
    }

    func test_lanesGoToTheBoxes() {
        // An end at a box has a range, a lane has none.
        XCTAssertEqual(straighten([0], [8], ends: [0: -20...20]).lower, [0])
        XCTAssertEqual(straighten([0], [8], ends: [1: -20...20]).upper, [8])
        XCTAssertEqual(straighten([0], [8], ranges: [1: 8...8], ends: [0: -20...20]).upper, [8], "this one cannot move")
    }

    func test_lowerEndMovesIfTheUpperOneCannot() {
        let lines = straighten([0], [30], ranges: [0: 0...0], ends: [0: 0...0])
        XCTAssertEqual(lines.upper, [0])
        XCTAssertEqual(lines.lower, [0])
    }

    func test_bothEndsMoveIfTheirRangesMeetInBetween() {
        let lines = straighten([0], [30], ends: [0: -10...20, 1: 10...40])
        XCTAssertEqual(lines.upper, lines.lower)
        XCTAssertTrue((10...20).contains(lines.upper[0]))
        // Four points from the ends of the range, if there is so much room
        XCTAssertEqual(lines.upper, [16])
        XCTAssertEqual(straighten([0], [30], ends: [0: -10...20, 1: 19...40]).upper, [20])
        XCTAssertEqual(straighten([0], [30], ends: [0: -10...10, 1: 20...40]).upper, [0], "no common place")
    }

    func test_neighboursMakeWay() {
        // The first line goes to 30, and moves the second one to 40 and the third one to 50.
        let right = straighten([0, 35, 45], [30, 35, 45], ends: [3: 30...30])
        XCTAssertEqual(right.upper, [30, 40, 50])
        XCTAssertEqual(right.lower, [30, 40, 50])
        let left = straighten([0, 10, 50], [0, 10, 20], ends: [5: 20...20])
        XCTAssertEqual(left.upper, [0, 10, 20])
        // The first two are only 5 apart from the start. They stay as close.
        XCTAssertEqual(straighten([0, 5, 50], [0, 5, 12], ends: [5: 12...12]).upper, [-3, 2, 12])
    }

    func test_nothingMovesIfOneItemHasNoRoom() {
        let lines = straighten([0, 35, 45], [30, 35, 45], ranges: [5: 40...49], ends: [0: 0...30, 3: 30...30])
        XCTAssertEqual(lines.upper, [0, 35, 45])
        XCTAssertEqual(lines.lower, [30, 35, 45])
    }

    /// Two lines cross. The first one goes to 30 only if the second one makes way, and this one would have to end behind it.
    func test_linesThatCrossKeepTheirOrder() {
        for side in [1.0, -1] {
            let places = [0, 10, 10, 30].map { $0 * side }, rows = side > 0 ? [([0, 1], [10.0]), ([2, 3], [10.0])] : [([1, 0], [10.0]), ([3, 2], [10.0])]
            var lines = LineStraightener(
                places.map { Item(place: $0, range: everywhere) }, rows: rows,
                lines: [[(End(item: 0, range: everywhere), End(item: 3, range: places[3]...places[3]))], [(End(item: 1, range: everywhere), End(item: 2, range: everywhere))]]
            )
            lines.straighten()
            XCTAssertEqual(lines.items.map(\.place), places)
        }
    }

    func test_shortStepsComeFirst() {
        // There is room for only one of them.
        let lines = straighten([0, 30], [15, 32], ranges: [0: 0...100, 1: 0...32, 2: 15...15, 3: 32...32], ends: [2: 15...15, 3: 32...32])
        XCTAssertEqual(lines.upper[1], 32)
        let close = straighten([0, 20], [15, 22], ranges: [1: 20...22, 2: 15...15, 3: 22...22], ends: [2: 15...15, 3: 22...22])
        XCTAssertEqual(close.upper, [0, 22])
    }

    func test_wholeLines() {
        // One line through four rows. The last item cannot move.
        var lines = LineStraightener(
            [0, 10, 20, 30].map { Item(place: $0, range: $0 == 30 ? 30...30 : everywhere) }, rows: [],
            lines: [[(0, 1), (1, 2), (2, 3)].map { (End(item: $0, range: everywhere), End(item: $1, range: everywhere)) }]
        )
        lines.straighten()
        XCTAssertEqual(lines.items.map(\.place), [30, 30, 30, 30])
    }

    func test_wholeLinesComeBeforeTheirParts() {
        // Two lines come from 0 and 60 through lanes at 20 and 40, and end at the same place. The lanes need 20 between them.
        // Only the second line can be straight from end to end.
        var lines = LineStraightener(
            [0, 60, 20, 40, 30].map { Item(place: $0, range: $0 == 30 ? 30...30 : everywhere) }, rows: [([2, 3], [20])],
            lines: [
                [(End(item: 0, range: 0...0), End(item: 2, range: everywhere)), (End(item: 2, range: everywhere), End(item: 4, range: everywhere))],
                [(End(item: 1, range: 20...60), End(item: 3, range: everywhere)), (End(item: 3, range: everywhere), End(item: 4, range: everywhere))]
            ]
        )
        lines.straighten()
        XCTAssertEqual(lines.items.map(\.place), [0, 30, 0, 30, 30])
    }

    func test_straightLinesTakeTheirOtherEndsAlong() {
        // The first line is straight through three rows. The second one pushes it away in the first row.
        var lines = LineStraightener(
            [0, 20, 0, 5, 0].map { Item(place: $0, range: everywhere) }, rows: [([0, 1], [10])],
            lines: [
                [(End(item: 0, range: everywhere), End(item: 2, range: everywhere)), (End(item: 2, range: everywhere), End(item: 4, range: everywhere))],
                [(End(item: 1, range: everywhere), End(item: 3, range: 5...5))]
            ]
        )
        lines.straighten()
        XCTAssertEqual(lines.items.map(\.place), [-5, 5, -5, 5, -5])
    }

    func test_endsBesideThePlaceOfTheirItem() {
        // Two lines side by side in one lane. Both are straight after the move.
        var lines = LineStraightener(
            [Item(place: 0, range: everywhere), Item(place: 20, range: 20...20), Item(place: 30, range: 30...30)], rows: [([1, 2], [10])],
            lines: [
                [(End(item: 0, offset: -5, range: everywhere), End(item: 1, range: 20...20))],
                [(End(item: 0, offset: 5, range: everywhere), End(item: 2, range: 30...30))]
            ]
        )
        lines.straighten()
        XCTAssertEqual(lines.items.map(\.place), [25, 20, 30])
    }

    func test_endsWithNarrowRanges() {
        // Halves of such ranges do not always add up to the whole.
        for number in 0..<2_000 {
            let low = Double(number) * 0.1, range = low...(low + 0.7)
            let lines = straighten([low], [low + 0.7], ends: [0: range, 1: range])
            XCTAssertEqual(lines.upper[0], lines.lower[0], accuracy: 1e-6)
            XCTAssertTrue(range.contains(lines.upper[0]))
        }
    }

    func test_manyLines() {
        // Every line wants to go to the right, and has to move all others.
        let count = 20_000, places = (0..<count).map { Double($0) * 10 }
        // The time that this thread computes. The time on the clock grows when the Mac is busy.
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let lines = straighten(places, places.map { $0 + 5 }, ranges: [count - 1: places[count - 1]...places[count - 1]])
        XCTAssertLessThan(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9, 10)
        XCTAssertEqual(lines.upper.count, count)
        XCTAssertTrue(zip(lines.upper, lines.upper.dropFirst()).allSatisfy { $1 - $0 > 9.99 })
    }
}
